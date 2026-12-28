#!/usr/bin/env bash
# First installation. Leave the existing public listener untouched until activate.sh.
set -euo pipefail
umask 022
cd "$(dirname "$0")/.."
release=$(pwd -P)
root=/opt/tianan-mobile
old=/opt/tianan-harmony-public
data=/var/lib/tianan-mobile
test "$(id -u)" = 0
test "$release" = "$root/releases/$1"
test -f /etc/tianan-mobile/tls/server.pem
test -x /usr/bin/python3.11
test -x /usr/sbin/nginx
test ! -e "$root/current"
test ! -e "$data"
test ! -e /etc/systemd/system/tianan-mobile.service
test ! -e /etc/systemd/system/tianan-edge.service
systemctl is-active --quiet tianan-harmony-public.service
systemctl is-enabled --quiet tianan-harmony-public.service
test -z "$(ss -H -ltn 'sport = :18767')"
sha256sum --quiet -c SHA256SUMS
echo "e874b1e985894719f26123aeca5ba4af5c7789339dba1b35b4602eb014995aec  $old/banks.json" | sha256sum -c -
cmp "$old/catalog-codes.json" "$release/catalog-codes.json"
python3.11 -B -X utf8 deploy/check_service.py --rehearse "$old/banks.json"
install -d -m 0755 "$root/initial"
install -m 0644 "$old/banks.json" "$root/initial/banks.json"
install -d -m 0700 "$root/backup"
tar -C / -czf "$root/backup/public-$1.tar.gz" opt/tianan-harmony-public etc/systemd/system/tianan-harmony-public.service
gzip -t "$root/backup/public-$1.tar.gz"
tar -xOf "$root/backup/public-$1.tar.gz" opt/tianan-harmony-public/banks.json | cmp - "$old/banks.json"
ln -s "$release" "$root/current"
install -m 0644 deploy/tianan-mobile.service deploy/tianan-edge.service /etc/systemd/system/
systemctl daemon-reload
systemd-analyze verify /etc/systemd/system/tianan-mobile.service /etc/systemd/system/tianan-edge.service
systemctl start tianan-mobile.service
for step in {1..20}; do
  if curl --noproxy '*' -sf --max-time 2 http://127.0.0.1:18767/healthz >/dev/null; then break; fi
  sleep .3
done
curl --noproxy '*' -sf --max-time 3 http://127.0.0.1:18767/healthz
echo
python3.11 -B -X utf8 - <<'PY'
from contextlib import closing
from pathlib import Path
import mobile,seed
with closing(mobile.connection(Path('/var/lib/tianan-mobile/admin.sqlite3'))) as db:
    print('Service database:',seed.verify(db,seed.read('/opt/tianan-mobile/initial/banks.json')))
PY
systemctl is-active tianan-harmony-public.service tianan-mobile.service
echo 'Ready for HTTPS activation'
