#!/usr/bin/env bash
set -euo pipefail
cd /opt/tianan-mobile/current
test "$(id -u)" = 0
systemctl is-active --quiet tianan-harmony-public.service
systemctl is-active --quiet tianan-mobile.service
cmp /opt/tianan-harmony-public/banks.json /opt/tianan-mobile/initial/banks.json
sha256sum --quiet -c SHA256SUMS
install -d -m 0755 /run/tianan-edge
/usr/sbin/nginx -t -c /opt/tianan-mobile/current/deploy/nginx.conf
rollback() {
    trap - ERR HUP INT TERM
    echo 'Activation failed. Restoring legacy listener.'
    bash deploy/rollback.sh
    exit 1
}
trap rollback ERR HUP INT TERM
systemctl stop tianan-harmony-public.service
systemctl start tianan-edge.service
python3.11 -B -X utf8 deploy/check_service.py --issuer /etc/tianan-mobile/tls/issuer.pem --loopback
systemctl enable tianan-mobile.service tianan-edge.service
systemctl disable tianan-harmony-public.service
systemctl is-active tianan-mobile.service
systemctl is-active tianan-edge.service
trap - ERR HUP INT TERM
echo 'HTTPS live'
