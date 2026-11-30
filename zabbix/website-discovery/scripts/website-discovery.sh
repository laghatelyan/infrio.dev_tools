#!/usr/bin/env bash
# Discover virtual hosts from active Nginx/Apache configuration.
set -Eeuo pipefail
export LC_ALL=C

declare -A SEEN=() NGINX_HOSTS=() NGINX_BINDS=()
rows=()

json_escape() {
  local s=${1-}
  s=${s//\\/\\\\}; s=${s//\"/\\\"}; s=${s//$'\n'/\\n}; s=${s//$'\r'/\\r}; s=${s//$'\t'/\\t}
  printf '%s' "$s"
}

valid_host() {
  local h=${1,,}
  [[ $h =~ ^[a-z0-9]([a-z0-9.-]*[a-z0-9])?$ ]] || return 1
  [[ $h != *..* ]] || return 1
  [[ $h != localhost ]] || return 1
  return 0
}

add() {
  local host=${1,,} bind=${2:-} port=${3:-} scheme=${4:-}
  valid_host "$host" || return 0
  [[ $port =~ ^[0-9]{1,5}$ ]] || return 0
  ((10#$port >= 1 && 10#$port <= 65535)) || return 0
  [[ $scheme == http || $scheme == https ]] || return 0
  local key="$host|$bind|$port|$scheme"
  [[ ${SEEN[$key]+yes} ]] && return 0
  SEEN[$key]=1
  rows+=("$host|$bind|$port|$scheme")
}

# Nginx: parse the active configuration; HestiaCP may use its own binary outside PATH.
NGINX=""
NGINX_FLAGS=()
for c in nginx /usr/sbin/nginx hestia-nginx /usr/local/hestia/nginx/sbin/hestia-nginx; do
  if command -v "$c" >/dev/null 2>&1; then
    NGINX=$(command -v "$c")
    break
  fi
done
if [[ -n $NGINX ]] && command -v pgrep >/dev/null 2>&1; then
  nginx_pid=$(pgrep -xo nginx 2>/dev/null || true)
  if [[ $nginx_pid =~ ^[0-9]+$ && -r /proc/$nginx_pid/cmdline ]]; then
    nginx_cmdline=$(tr '\0' ' ' < "/proc/$nginx_pid/cmdline")
    if [[ $nginx_cmdline =~ (^|[[:space:]])-c[[:space:]]+([^[:space:]]+) ]]; then
      NGINX_FLAGS=(-c "${BASH_REMATCH[2]}")
    fi
  fi
fi
if [[ -n $NGINX ]]; then
  mapfile -t nginx_rows < <("$NGINX" -T "${NGINX_FLAGS[@]}" 2>/dev/null | awk '
    function trim(s){gsub(/^[ \t]+|[ \t]+$/, "", s); return s}
    function emit( i,j,n,host,ep,ssl,ip,port,parts) {
      for(i=1;i<=nn;i++) for(j=1;j<=nl;j++) {
        host=names[i]; ep=listens[j]; ssl=listen_ssl[j]
        if(ep ~ /^unix:/) continue
        ip=""; port=""
        if(ep ~ /^\[/) { tmpaddr=ep; sub(/^\[/,"",tmpaddr); ip=tmpaddr; sub(/\].*/,"",ip); sub(/^.*\]:/,"",tmpaddr); port=tmpaddr }
        else if(ep ~ /:/) { n=split(ep,parts,":"); port=parts[n]; ip=ep; sub(/:[^:]*$/, "", ip); if(ip=="*") ip="" }
        else port=ep
        if(port ~ /^[0-9]+$/) print host "\t" (ip==""?"-":ip) "\t" port "\t" ((ssl || port==443)?"https":"http")
      }
    }
    /^[ \t]*server[ \t]*\{/ { if(!inside){inside=1; depth=1; nn=nl=0; delete names; delete listens; delete listen_ssl}; next }
    inside {
      line=$0; sub(/#.*/,"",line)
      if(depth==1 && line ~ /^[ \t]*server_name[ \t]+/) {
        sub(/^[ \t]*server_name[ \t]+/,"",line); sub(/;.*/,"",line); n=split(trim(line),vals,/[ \t]+/)
        for(i=1;i<=n;i++) if(vals[i]!="") names[++nn]=vals[i]
      }
      if(depth==1 && line ~ /^[ \t]*listen[ \t]+/) {
        sub(/^[ \t]*listen[ \t]+/,"",line); sub(/;.*/,"",line); n=split(trim(line),vals,/[ \t]+/); ep=vals[1]; ssl=0
        for(i=2;i<=n;i++) if(vals[i]=="ssl") ssl=1
        listens[++nl]=ep; listen_ssl[nl]=ssl
      }
      t=line; op=gsub(/\{/,"{",t); t=line; cl=gsub(/\}/,"}",t); depth+=op-cl
      if(depth<=0){emit(); inside=0}
    }
  ')
  for entry in "${nginx_rows[@]}"; do
    IFS=$'\t' read -r h ip p proto <<< "$entry"
    if [[ $ip == - ]]; then ip=""; fi
    if valid_host "$h"; then
      host_key=${h,,}
      NGINX_HOSTS[$host_key]=1
      if [[ -n $ip ]]; then NGINX_BINDS[$ip]=1; fi
    fi
    add "$h" "$ip" "$p" "$proto"
  done
fi

# Apache: control wrappers and the apache2 binary emit namevhost and alias context.
APACHE=""
for c in apache2ctl apachectl httpd apache2 /usr/sbin/apache2; do
  if command -v "$c" >/dev/null 2>&1; then APACHE=$(command -v "$c"); break; fi
done
if [[ -n $APACHE ]]; then
  apache_dump() {
    if [[ ${APACHE##*/} == apache2 ]]; then
      local apache_root
      apache_root=$("$APACHE" -V 2>&1 | sed -n 's/.*HTTPD_ROOT="\([^"]*\)".*/\1/p' | head -n1)
      if [[ -n $apache_root && -r $apache_root/envvars ]]; then
        # Debian-family Apache binaries need the same environment loaded by apache2ctl.
        # Their envvars file may reference unset variables, so source it without nounset.
        (
          set +u
          # shellcheck disable=SC1090
          . "$apache_root/envvars"
          "$APACHE" -S
        ) 2>&1
        return
      fi
    fi
    "$APACHE" -S 2>&1
  }
  while IFS='|' read -r h p proto; do
    # When both servers define a hostname, use the Nginx-facing endpoint for
    # external checks. Apache may be a private reverse-proxy backend on any port.
    if ! valid_host "$h"; then continue; fi
    host_key=${h,,}
    if [[ ${NGINX_HOSTS[$host_key]+yes} ]]; then continue; fi
    if [[ ${NGINX_BINDS[$host_key]+yes} ]]; then continue; fi
    add "$h" "" "$p" "$proto"
  done < <(
    apache_dump | awk '
      function has_ssl(location,    source_line, config, line_number, inside, enabled) {
        if(location=="") return 0
        if(match(location, /:[0-9]+$/)) {
          source_line=substr(location, RSTART+1, RLENGTH-1)
          location=substr(location, 1, RSTART-1)
        } else source_line=1
        while((getline config < location)>0) {
          line_number++
          if(line_number<source_line) continue
          sub(/#.*/, "", config)
          if(config ~ /^[ \t]*<VirtualHost([ \t]|>)/) inside=1
          if(inside && tolower(config) ~ /^[ \t]*sslengine[ \t]+on([ \t]*;?[ \t]*)?$/) enabled=1
          if(inside && config ~ /^[ \t]*<\/VirtualHost[ \t]*>/) break
        }
        close(location)
        return enabled
      }
      /port [0-9]+ namevhost / {
        line=$0
        sub(/^.*port /,"",line); split(line,a,/[ \t]+/); port=a[1]
        sub(/^.*namevhost /,"",line)
        location=""
        if(match(line, /\([^()]+:[0-9]+\)$/)) location=substr(line, RSTART+1, RLENGTH-2)
        sub(/[ \t]*\(.*/,"",line); host=trim(line)
        scheme=(port==443 || has_ssl(location)?"https":"http")
        if(host!="") print host "|" port "|" scheme
      }
      function trim(s){gsub(/^[ \t]+|[ \t]+$/, "", s); return s}
      /^[ \t]+alias / { line=$0; sub(/^[ \t]+alias[ \t]+/,"",line); split(line,a,/[ \t]+/); if(port!="" && a[1]!="") print a[1] "|" port "|" scheme }
    '
  )
fi

# Emit stable, deterministic LLD JSON.
IFS=$'\n' rows=($(printf '%s\n' "${rows[@]:-}" | sort -u)); unset IFS
printf '{"data":['
first=1
for row in "${rows[@]}"; do
  IFS='|' read -r host bind port scheme <<< "$row"
  (( first )) || printf ','; first=0
  printf '{"{#WEBSITE.HOST}":"%s","{#WEBSITE.BIND}":"%s","{#WEBSITE.PORT}":"%s","{#WEBSITE.SCHEME}":"%s"}' \
    "$(json_escape "$host")" "$(json_escape "$bind")" "$(json_escape "$port")" "$(json_escape "$scheme")"
done
printf ']}\n'
