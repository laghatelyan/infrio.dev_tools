#!/usr/bin/env bash
set -Eeuo pipefail
[[ $EUID -eq 0 ]] || { echo 'Run as root' >&2; exit 1; }
ROOT=$(cd -- "$(dirname -- "$0")" && pwd)
VISUDO=$(command -v visudo 2>/dev/null || true)
if [[ -z $VISUDO ]]; then
  for candidate in /usr/sbin/visudo /sbin/visudo; do
    if [[ -x $candidate ]]; then VISUDO=$candidate; break; fi
  done
fi
[[ -n $VISUDO ]] || {
  echo 'visudo was not found. Install the sudo package (which provides visudo) and rerun this installer.' >&2
  exit 1
}

install -D -o root -g root -m 0750 "$ROOT/scripts/website-discovery.sh" /usr/local/sbin/website-discovery.sh
install -d -m 0755 /etc/zabbix/zabbix_agent2.d
sudoers_tmp=$(mktemp)
trap 'rm -f -- "$sudoers_tmp"' EXIT
cat > "$sudoers_tmp" <<'SUDO'
zabbix ALL=(root) NOPASSWD: /usr/local/sbin/website-discovery.sh ""
SUDO
chmod 0440 "$sudoers_tmp"
"$VISUDO" -cf "$sudoers_tmp" >/dev/null
install -o root -g root -m 0440 "$sudoers_tmp" /etc/sudoers.d/zabbix-website-discovery
cat > /etc/zabbix/zabbix_agent2.d/website-discovery.conf <<'CONF'
UserParameter=website.discovery,/usr/bin/sudo -n /usr/local/sbin/website-discovery.sh
CONF
if command -v systemctl >/dev/null 2>&1; then systemctl restart zabbix-agent2; fi
echo 'Installed agent-side discovery. Import templates/website-discovery.yaml and install the external check on the Zabbix server/proxy.'
