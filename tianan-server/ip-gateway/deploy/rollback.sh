#!/usr/bin/env bash
# Restore the legacy public snapshot. The new library and accounts remain in their own database.
set -euo pipefail
test "$(id -u)" = 0
systemctl disable --now tianan-edge.service
systemctl enable --now tianan-harmony-public.service
systemctl disable --now tianan-mobile.service
for step in {1..20}; do
  if curl --noproxy '*' -fs --max-time 2 http://127.0.0.1:8766/healthz; then echo; exit 0; fi
  sleep .3
done
exit 1
