#!/usr/bin/env bash
set -Eeuo pipefail
[[ $EUID -eq 0 ]] || { echo 'Run as root' >&2; exit 1; }
ROOT=$(cd -- "$(dirname -- "$0")" && pwd)
TARGET=${1:-/usr/lib/zabbix/externalscripts}
[[ -d $TARGET ]] || { echo "ExternalScripts directory does not exist: $TARGET" >&2; exit 1; }
install -o root -g zabbix -m 0750 "$ROOT/scripts/website-check.sh" "$TARGET/website-check.sh"
echo "Installed $TARGET/website-check.sh. Confirm this path is configured as ExternalScripts on this server/proxy."
