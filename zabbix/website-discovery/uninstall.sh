#!/usr/bin/env bash
set -Eeuo pipefail
[[ $EUID -eq 0 ]] || { echo 'Run as root' >&2; exit 1; }
rm -f /usr/local/sbin/website-discovery.sh /usr/local/lib/zabbix/externalscripts/website-check.sh
rm -f /etc/sudoers.d/zabbix-website-discovery /etc/zabbix/zabbix_agent2.d/website-discovery.conf
systemctl restart zabbix-agent2 2>/dev/null || true
echo 'Removed agent-side website discovery integration. Remove website-check.sh from each server/proxy ExternalScripts directory and unlink/delete the Zabbix template separately.'
