#!/usr/bin/env bash
set -Eeuo pipefail
[[ $EUID -eq 0 ]] || { echo 'Run as root' >&2; exit 1; }
ROOT=$(cd -- "$(dirname -- "$0")" && pwd)
install -D -o root -g root -m 0750 "$ROOT/scripts/website-discovery.sh" /usr/local/sbin/website-discovery.sh
install -D -o root -g root -m 0755 "$ROOT/scripts/website-check.sh" /usr/local/lib/zabbix/externalscripts/website-check.sh
install -d -m 0755 /etc/zabbix/zabbix_agent2.d
cat > /etc/sudoers.d/zabbix-website-discovery <<'SUDO'
zabbix ALL=(root) NOPASSWD: /usr/local/sbin/website-discovery.sh
SUDO
chmod 0440 /etc/sudoers.d/zabbix-website-discovery
visudo -cf /etc/sudoers.d/zabbix-website-discovery >/dev/null
cat > /etc/zabbix/zabbix_agent2.d/website-discovery.conf <<'CONF'
UserParameter=website.discovery,/usr/bin/sudo -n /usr/local/sbin/website-discovery.sh
CONF
if command -v systemctl >/dev/null 2>&1; then systemctl restart zabbix-agent2; fi
echo 'Installed. Import the Zabbix template and configure ExternalScripts on the server/proxy.'
