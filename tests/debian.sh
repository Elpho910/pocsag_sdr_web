#!/bin/bash
# Run only inside the disposable test container with preinstalled packages.
set -euo pipefail
[[ -f /.dockerenv && ${PAGER_TEST_CONTAINER:-} == 1 ]] || exit 2
mkdir -p /tmp/stubs
export PATH=/tmp/stubs:$PATH
cat >/tmp/stubs/systemctl <<'STUB'
#!/bin/bash
echo "$*" >>/tmp/services
case "$*" in
  'enable --now nginx') [[ -s /run/nginx.pid ]] || nginx ;;
  'reload nginx') nginx -s reload; sleep 1 ;;
  'start pager-health.service') runuser -u tester -- /usr/local/bin/pager-health-check.sh ;;
esac
STUB
cat >/tmp/stubs/apt-get <<'STUB'
#!/bin/bash
if [[ $1 == install ]]; then shift 2; for pkg in "$@"; do dpkg -s "$pkg" >/dev/null || exit 1; done; fi
STUB
chmod +x /tmp/stubs/*
unit=/etc/systemd/system/pager-decode.service
conf=/etc/pager-sdr-web/pager.env
echo 'ExecStart=/bin/legacy' > "$unit"
if PAGER_USER=tester ./scripts/install.sh; then exit 1; fi
grep -q legacy "$unit"
unlink "$unit"
echo 'listen 8000;' >/etc/nginx/sites-enabled/mmng-ui
if PAGER_USER=tester ./scripts/install.sh; then exit 1; fi
unlink /etc/nginx/sites-enabled/mmng-ui
PAGER_USER=tester ./scripts/install.sh
test -L /etc/nginx/sites-enabled/default
test "$(stat -c %U:%a "$conf")" = root:600
test "$(stat -c %U /var/lib/pager/health.json)" = tester
grep -qx User=tester "$unit"
grep -qx User=tester /etc/systemd/system/pager-health.service
systemd-analyze verify "$unit" /etc/systemd/system/pager-health.{service,timer}
cp config/pi-reference.env "$conf"
chown tester "$conf"
chmod 664 "$conf"
SUDO_USER=root ./scripts/install.sh
cmp "$conf" config/pi-reference.env
test "$(stat -c %U:%a "$conf")" = root:600
grep -q 'restart pager-decode.service pager-health.timer' /tmp/services
curl -fsS http://127.0.0.1:8000/ | cmp - web/index.html
log=/var/lib/pager/messages.log
runuser -u tester -- bash -c 'echo synthetic > /var/lib/pager/messages.log'
exec 3>>"$log"
chmod 775 /var/lib/pager
logrotate -f -s /tmp/rotation /etc/logrotate.d/pager-messages
grep -qx synthetic "$log.1"
test ! -s "$log"
echo continued >&3
curl -fsS -r -10 http://127.0.0.1:8000/data/messages.log | grep -qx continued
runuser -u tester -- /usr/local/bin/pager-health-check.sh
curl -fsS http://127.0.0.1:8000/data/health.json | grep -q '"log_bytes":10'
echo 'PASS legacy guards, install, upgrade, unit verification, nginx, rotation, writes and health'
