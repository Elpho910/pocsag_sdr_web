#!/usr/bin/env bash
set -euo pipefail
[[ $EUID == 0 ]] || { echo 'Use sudo ./scripts/install.sh' >&2; exit 1; }
cd "$(dirname "$0")/.."
die() { echo "$*" >&2; exit 1; }
unit=/etc/systemd/system/pager-decode.service
envfile=/etc/pager-sdr-web/pager.env
site=/etc/nginx/sites-available/pager-sdr-web
link=/etc/nginx/sites-enabled/pager-sdr-web
# Never convert an inline receiver pipeline into the packaged one implicitly.
if [[ -e $unit ]] && ! grep -qx 'ExecStart=/usr/local/bin/run-pager-decode.sh' "$unit"; then
  die 'Custom decoder detected. Use scripts/update-ui.sh or plan a manual migration.'
fi
for other in /etc/nginx/sites-enabled/* /etc/nginx/conf.d/*.conf; do
  [[ -f $other && $other != "$link" ]] || continue
  if sed 's/#.*//' "$other" | tr '\n' ' ' |
    grep -E '(^|[;{}[:space:]])listen[[:space:]]+([^;[:space:]]*:)?8000([;[:space:]]|$)' >/dev/null; then
    die "Port 8000 already configured in $other. Use scripts/update-ui.sh."
  fi
done
if [[ -e $link || -L $link ]]; then
  [[ -L $link && $(readlink -f "$link") == "$site" ]] || die "Unexpected site: $link"
fi
existing=''
if [[ -f $unit ]]; then
  existing=$(sed -n 's/^User=//p' "$unit")
fi
user=${PAGER_USER:-${existing:-${SUDO_USER:-}}}
[[ $user =~ ^[a-z_][a-z0-9_-]*$ ]] && id "$user" >/dev/null && [[ $(id -u "$user") != 0 ]] ||
  die 'Specify an existing non-root account with sudo PAGER_USER=... ./scripts/install.sh'
[[ -z $existing || $user == "$existing" ]] || die 'Migrate service account ownership manually first.'
group=$(id -gn "$user")
home=$(getent passwd "$user" | cut -d: -f6)
[[ $group =~ ^[a-z_][a-z0-9_-]*$ && $home =~ ^/[a-zA-Z0-9_./-]+$ && -d $home ]] || die 'Check account group and home.'
[[ ! -L $envfile && ! -L /var/lib/pager ]] || die 'Refusing symlinked configuration or data directory.'
if [[ -e $envfile ]]; then
  [[ -f $envfile ]] || die 'Expected a regular pager.env file.'
  if grep -E '^(LOG_FILE|LOG_DIR|HEALTH_FILE|RTL_ERROR_LOG|WEB_PORT|WEB_ROOT)=' "$envfile" |
    grep -Ev '^(LOG_FILE=/var/lib/pager/messages.log|LOG_DIR=/var/lib/pager|HEALTH_FILE=/var/lib/pager/health.json|RTL_ERROR_LOG=/var/lib/pager/rtl_fm.err|WEB_PORT=8000|WEB_ROOT=/var/www/pager-ui)$'; then
    die 'Custom paths or port detected. Review migration before installing.'
  fi
fi
export DEBIAN_FRONTEND=noninteractive
apt-get update
apt-get install -y nginx rtl-sdr multimon-ng python3 curl logrotate sysvinit-utils
install -d -m 755 /etc/pager-sdr-web /var/www/pager-ui
install -d -m 755 -o "$user" -g "$group" /var/lib/pager
tmp=$(mktemp -d)
trap 'rm -rf -- "$tmp"' EXIT
render() {
  sed -e "s#__PAGER_USER__#$user#g" -e "s#__PAGER_GROUP__#$group#g" -e "s#__WORKDIR__#$home#g" "$1"
}
for f in pager-decode.service pager-health.service pager-health.timer; do
  render "systemd/$f" > "$tmp/$f"
done
render logrotate/pager-messages > "$tmp/pager-messages"
logrotate -d "$tmp/pager-messages" >/dev/null 2>&1 || die 'Invalid logrotate policy'
# Preserve the original configuration as data. No shell ever sources it.
if [[ -f $envfile ]]; then
  cp -- "$envfile" "$tmp/pager.env"
else
  cp config/pager.env.example "$tmp/pager.env"
fi
install -o root -g root -m 600 "$tmp/pager.env" "$envfile"
# Keep the previous nginx configuration if the staged site fails validation.
if [[ -e $site ]]; then cp "$site" "$tmp/old-site"; fi
if [[ -L $link ]]; then touch "$tmp/enabled"; fi
install -m 644 nginx/pager-sdr-web.conf "$site"
ln -sfn "$site" "$link"
if ! nginx -t; then
  if [[ ! -e $tmp/enabled ]]; then unlink "$link"; fi
  if [[ -e $tmp/old-site ]]; then cp "$tmp/old-site" "$site"; else unlink "$site"; fi
  die 'nginx validation failed, restored the prior site.'
fi
install -m 755 scripts/{pager-clean-filter.py,pager-health-check.sh,run-pager-decode.sh} /usr/local/bin/
install -m 644 "$tmp"/*.service "$tmp"/*.timer /etc/systemd/system/
install -m 644 "$tmp/pager-messages" /etc/logrotate.d/
systemctl daemon-reload
systemctl enable --now nginx
systemctl reload nginx
bash scripts/update-ui.sh
systemctl enable pager-decode.service pager-health.timer
systemctl restart pager-decode.service pager-health.timer
systemctl start pager-health.service
echo "Installed for $user. Edit $envfile and restart pager-decode after tuning changes."
