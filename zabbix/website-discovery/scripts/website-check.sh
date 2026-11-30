#!/usr/bin/env bash
# External check executed by Zabbix server/proxy.
# Usage: website-check.sh {status|time|tls_days|tls_subject|tls_issuer} hostname port scheme
set -Eeuo pipefail
export LC_ALL=C
mode=${1:?mode required}; host=${2:?hostname required}; port=${3:?port required}; scheme=${4:?scheme required}
[[ $host =~ ^[A-Za-z0-9._-]+$ ]] || exit 2
[[ $port =~ ^[0-9]{1,5}$ ]] && ((10#$port>=1 && 10#$port<=65535)) || exit 2
[[ $scheme == http || $scheme == https ]] || exit 2
command -v curl >/dev/null 2>&1 || exit 2
url="$scheme://$host:$port/"
case "$mode" in
  status)
    result=$(curl -k -L --proto-redir =http,https --max-redirs 5 -sS -o /dev/null -w '%{http_code}' --connect-timeout 5 --max-time 15 "$url" 2>/dev/null) || result=0
    [[ $result =~ ^[1-5][0-9]{2}$ ]] || result=0
    printf '%s\n' "$result"
    ;;
  time)
    result=$(curl -k -L --proto-redir =http,https --max-redirs 5 -sS -o /dev/null -w '%{time_total}' --connect-timeout 5 --max-time 15 "$url" 2>/dev/null) || result=0
    awk -v x="$result" 'BEGIN { if (x ~ /^[0-9]+(\.[0-9]+)?$/) printf "%.6f\n", x; else print "0" }'
    ;;
  tls_days|tls_subject|tls_issuer)
    [[ $scheme == https ]] || { printf '0\n'; exit 0; }
    command -v openssl >/dev/null 2>&1 || exit 2
    cert=$(timeout 12 openssl s_client -connect "$host:$port" -servername "$host" </dev/null 2>/dev/null | openssl x509 -noout -enddate -subject -issuer 2>/dev/null) || { echo 'Unable to retrieve TLS certificate' >&2; exit 1; }
    case "$mode" in
      tls_days) end=$(sed -n 's/^notAfter=//p' <<< "$cert"); [[ -n $end ]] || { echo 'Certificate expiry is missing' >&2; exit 1; }; expiry=$(date -d "$end" +%s 2>/dev/null || echo 0); now=$(date +%s); (( expiry>0 )) && echo $(( (expiry-now)/86400 )) || { echo 'Unable to parse certificate expiry' >&2; exit 1; } ;;
      tls_subject) sed -n 's/^subject=//p' <<< "$cert" | head -n1 ;;
      tls_issuer) sed -n 's/^issuer=//p' <<< "$cert" | head -n1 ;;
    esac
    ;;
  *) echo "unsupported mode" >&2; exit 2 ;;
esac
