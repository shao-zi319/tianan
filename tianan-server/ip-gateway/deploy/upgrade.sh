#!/usr/bin/env bash
# Upgrade an installed authenticated service only. Keep the live database and TLS configuration.
set -Eeuo pipefail
umask 077
root=/opt/tianan-mobile
db=/var/lib/tianan-mobile/admin.sqlite3
cd "$(dirname "$0")/.."
release=$(pwd -P)
previous=$(readlink -f "$root/current")
test "$(id -u)" = 0
test -L "$root/current"
test "$release" != "$previous"
[[ "$release" == "$root"/releases/* ]]
test -s "$db"
systemctl is-active --quiet tianan-mobile.service
systemctl is-active --quiet tianan-edge.service
sha256sum --quiet -c SHA256SUMS
# Validate access under the service identity before stopping either unit.
runuser -u tianan-mobile -- sh -c 'cd "$1" && sha256sum --quiet -c SHA256SUMS' sh "$release"
# Permit exactly the added upload location when upgrading an older edge.
cmp -s deploy/nginx.conf "$previous/deploy/nginx.conf" ||
    cmp <(sed '/# BEGIN stem upload/,/# END stem upload/d' deploy/nginx.conf) "$previous/deploy/nginx.conf"
python3.11 -B -X utf8 deploy/check_service.py --rehearse "$root/initial/banks.json"
stamp=$(date +%Y%m%d-%H%M%S)
backup="$root/backup/pre-global-$stamp.sqlite3"
ready=0
switch_release() {
    ln -s "$1" "$root/.next-$$"
    mv -Tf "$root/.next-$$" "$root/current"
    systemctl restart tianan-mobile.service
}
restore() {
    trap - ERR HUP INT TERM
    echo 'Upgrade failed. Returning to previous authenticated service.' >&2
    if test "$ready" = 1; then
        systemctl stop tianan-mobile.service
        python3.11 -B - "$backup" "$db" <<'PY'
import sqlite3, sys
with sqlite3.connect('file:' + sys.argv[1] + '?mode=ro', uri=True) as source, sqlite3.connect(sys.argv[2]) as dest:
    source.backup(dest)
PY
    fi
    switch_release "$previous"
    systemctl start tianan-edge.service
    exit 1
}
trap restore ERR HUP INT TERM
systemctl stop tianan-edge.service
systemctl stop tianan-mobile.service
python3.11 -B registry.py --db "$db" backup "$backup"
ready=1
switch_release "$release"
for step in {1..30}; do
    if curl --noproxy '*' -sf --max-time 2 http://127.0.0.1:18767/healthz >/dev/null; then break; fi
    sleep .4
done
curl --noproxy '*' -sf --max-time 2 http://127.0.0.1:18767/healthz >/dev/null
python3.11 -B - "$db" <<'PY'
import sqlite3, sys
db = sqlite3.connect('file:' + sys.argv[1] + '?mode=ro', uri=True)
assert db.execute('pragma integrity_check').fetchone()[0]=='ok'
assert not db.execute('pragma foreign_key_check').fetchone()
assert not db.execute("SELECT 1 FROM node WHERE code LIKE 'S%-C%'").fetchone()
for table in ('placement','study_mark', 'discussion', 'discussion_like', 'discussion_reply', 'recent_practice','media_asset','media_pending','revision_media'):
    db.execute('SELECT 1 FROM ' + table + ' LIMIT 1')
db.execute('SELECT uid,bank,school,course,title,started FROM recent_practice LIMIT 0')
PY
systemctl start tianan-edge.service
# After reopening traffic, retain any new writes. The media tables are additive.
trap - ERR HUP INT TERM
if ! python3.11 -B deploy/check_service.py --issuer /etc/tianan-mobile/tls/issuer.pem --loopback; then
    echo "HTTPS check failed, restoring previous code and retaining live data" >&2
    switch_release "$previous"
    exit 1
fi
echo "Upgraded to $release. Previous release: $previous"
