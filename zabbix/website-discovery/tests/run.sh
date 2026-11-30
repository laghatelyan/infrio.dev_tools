#!/usr/bin/env bash
set -Eeuo pipefail

ROOT=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/.." && pwd)
TEST_ROOT=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)
TMP=$(mktemp -d)
trap 'rm -rf "$TMP"' EXIT
MOCK_BIN="$TMP/bin"
mkdir -p "$MOCK_BIN"
passed=0
failed=0

fail() { printf 'not ok - %s\n' "$1" >&2; failed=$((failed + 1)); }
pass() { printf 'ok - %s\n' "$1"; passed=$((passed + 1)); }
for script in "$ROOT"/scripts/*.sh "$ROOT"/install.sh "$ROOT"/install-external-check.sh "$ROOT"/uninstall.sh; do
  if bash -n "$script"; then pass "Bash syntax: ${script##*/}"; else fail "Bash syntax: ${script##*/}"; fi
done
if grep -Fq '/usr/local/sbin/website-discovery.sh ""' "$ROOT/install.sh"; then
  pass 'sudoers rule rejects discovery command arguments'
else
  fail 'sudoers rule rejects discovery command arguments'
fi
assert_eq() {
  local expected=$1 actual=$2 description=$3
  if [[ $actual == "$expected" ]]; then pass "$description"; else
    fail "$description (expected <$expected>, got <$actual>)"
  fi
}
assert_fails() {
  local description=$1
  shift
  if "$@" >/dev/null 2>&1; then fail "$description (unexpected success)"; else pass "$description"; fi
}

cat > "$MOCK_BIN/nginx" <<'MOCK'
#!/usr/bin/env bash
[[ ${1:-} == -T ]] || exit 2
[[ -n ${MOCK_NGINX_FIXTURE:-} ]] && cat "$MOCK_NGINX_FIXTURE"
MOCK
cat > "$MOCK_BIN/apache2ctl" <<'MOCK'
#!/usr/bin/env bash
[[ ${1:-} == -S ]] || exit 2
[[ -n ${MOCK_APACHE_FIXTURE:-} ]] && sed "s|@SSL_CONF@|$MOCK_APACHE_SSL_CONF:1|g" "$MOCK_APACHE_FIXTURE"
MOCK
cat > "$MOCK_BIN/apachectl" <<'MOCK'
#!/usr/bin/env bash
exit 0
MOCK
cat > "$MOCK_BIN/httpd" <<'MOCK'
#!/usr/bin/env bash
exit 0
MOCK
cat > "$MOCK_BIN/curl" <<'MOCK'
#!/usr/bin/env bash
[[ ${MOCK_CURL_RC:-0} == 0 ]] || exit "$MOCK_CURL_RC"
case " $* " in *" --proto-redir =http,https --max-redirs 5 "*) ;; *) exit 2 ;; esac
case " $* " in
  *"%{http_code}"*) printf '%s' "${MOCK_CURL_STATUS:-200}" ;;
  *"%{time_total}"*) printf '%s' "${MOCK_CURL_TIME:-0.125000}" ;;
  *) exit 2 ;;
esac
MOCK
cat > "$MOCK_BIN/timeout" <<'MOCK'
#!/usr/bin/env bash
shift
exec "$@"
MOCK
cat > "$MOCK_BIN/openssl" <<'MOCK'
#!/usr/bin/env bash
if [[ ${1:-} == s_client ]]; then
  printf 'test handshake\n'
elif [[ ${1:-} == x509 ]]; then
  [[ ${MOCK_CERT:-valid} == valid ]] || exit 1
  cat >/dev/null
  printf 'notAfter=May  6 12:00:00 2033 GMT\nsubject=CN=example.org\nissuer=CN=Example CA\n'
else
  exit 2
fi
MOCK
cat > "$MOCK_BIN/date" <<'MOCK'
#!/usr/bin/env bash
if [[ ${1:-} == -d ]]; then printf '%s\n' "${MOCK_EXPIRY:-2000000000}"; else printf '%s\n' "${MOCK_NOW:-1000000000}"; fi
MOCK
chmod +x "$MOCK_BIN"/*
export PATH="$MOCK_BIN:$PATH"

export MOCK_NGINX_FIXTURE="$TEST_ROOT/nginx/discovery.conf"
nginx_json=$("$ROOT/scripts/website-discovery.sh")
expected_nginx='{"data":[{"{#WEBSITE.HOST}":"example.org","{#WEBSITE.BIND}":"","{#WEBSITE.PORT}":"443","{#WEBSITE.SCHEME}":"https"},{"{#WEBSITE.HOST}":"example.org","{#WEBSITE.BIND}":"","{#WEBSITE.PORT}":"80","{#WEBSITE.SCHEME}":"http"},{"{#WEBSITE.HOST}":"secure.example.org","{#WEBSITE.BIND}":"::","{#WEBSITE.PORT}":"8443","{#WEBSITE.SCHEME}":"https"},{"{#WEBSITE.HOST}":"www.example.org","{#WEBSITE.BIND}":"","{#WEBSITE.PORT}":"443","{#WEBSITE.SCHEME}":"https"},{"{#WEBSITE.HOST}":"www.example.org","{#WEBSITE.BIND}":"","{#WEBSITE.PORT}":"80","{#WEBSITE.SCHEME}":"http"}]}'
assert_eq "$expected_nginx" "$nginx_json" 'Nginx discovery, schemes, IPv6 bind, and filtering'

unset MOCK_NGINX_FIXTURE
export MOCK_APACHE_FIXTURE="$TEST_ROOT/apache/discovery.txt"
export MOCK_APACHE_SSL_CONF="$TEST_ROOT/apache/ssl-vhost.conf"
apache_json=$("$ROOT/scripts/website-discovery.sh")
expected_apache='{"data":[{"{#WEBSITE.HOST}":"apache-example.org","{#WEBSITE.BIND}":"","{#WEBSITE.PORT}":"80","{#WEBSITE.SCHEME}":"http"},{"{#WEBSITE.HOST}":"custom-http.example.org","{#WEBSITE.BIND}":"","{#WEBSITE.PORT}":"8080","{#WEBSITE.SCHEME}":"http"},{"{#WEBSITE.HOST}":"secure-apache.example.org","{#WEBSITE.BIND}":"","{#WEBSITE.PORT}":"8443","{#WEBSITE.SCHEME}":"https"},{"{#WEBSITE.HOST}":"tls-apache.example.org","{#WEBSITE.BIND}":"","{#WEBSITE.PORT}":"8443","{#WEBSITE.SCHEME}":"https"},{"{#WEBSITE.HOST}":"www.apache-example.org","{#WEBSITE.BIND}":"","{#WEBSITE.PORT}":"80","{#WEBSITE.SCHEME}":"http"}]}'
assert_eq "$expected_apache" "$apache_json" 'Apache name-vhost and alias discovery'
unset MOCK_APACHE_FIXTURE MOCK_APACHE_SSL_CONF
empty_json=$("$ROOT/scripts/website-discovery.sh")
assert_eq '{"data":[]}' "$empty_json" 'empty host has valid empty LLD JSON'

check="$ROOT/scripts/website-check.sh"
assert_fails 'external check rejects injected hostname' "$check" status 'example.org;id' 443 https
assert_fails 'external check rejects out-of-range port' "$check" status example.org 65536 https
assert_eq 503 "$(MOCK_CURL_STATUS=503 "$check" status example.org 443 https)" 'HTTP check preserves 5xx response'
assert_eq 0 "$(MOCK_CURL_STATUS=000 "$check" status example.org 443 https)" 'HTTP status 000 maps to unavailable'
assert_eq 0 "$(MOCK_CURL_RC=7 "$check" status example.org 443 https)" 'curl connection failure maps to unavailable'
assert_eq 0.125000 "$("$check" time example.org 443 https)" 'response-time check returns numeric seconds'
assert_eq 0 "$(MOCK_CURL_TIME=invalid "$check" time example.org 443 https)" 'invalid response time maps to zero'
assert_eq 11574 "$("$check" tls_days example.org 443 https)" 'TLS days check parses certificate expiry'
assert_eq -1 "$(MOCK_EXPIRY=999913600 "$check" tls_days example.org 443 https)" 'expired certificate reports negative days'
assert_eq 'CN=example.org' "$("$check" tls_subject example.org 443 https)" 'TLS subject metadata is extracted'
assert_eq 'CN=Example CA' "$("$check" tls_issuer example.org 443 https)" 'TLS issuer metadata is extracted'
assert_fails 'invalid TLS expiry is reported as an item error' env MOCK_EXPIRY=0 "$check" tls_days example.org 443 https
assert_fails 'TLS retrieval failure is reported as an item error' env MOCK_CERT=invalid "$check" tls_days example.org 443 https

PYTHON_BIN=
if command -v python3 >/dev/null 2>&1 && python3 -c 'import sys; assert sys.version_info >= (3, 8)' >/dev/null 2>&1; then
  PYTHON_BIN=python3
elif command -v python >/dev/null 2>&1 && python -c 'import sys; assert sys.version_info >= (3, 8)' >/dev/null 2>&1; then
  PYTHON_BIN=python
fi
if [[ -n $PYTHON_BIN ]]; then
  if "$PYTHON_BIN" -B "$TEST_ROOT/validate_template.py"; then pass 'Zabbix template structure and references'; else fail 'Zabbix template structure and references'; fi
  if "$PYTHON_BIN" -B -m unittest discover -s "$TEST_ROOT" -p 'test_*.py'; then pass 'Zabbix API request regression tests'; else fail 'Zabbix API request regression tests'; fi
else
  fail 'Python 3 is required for template validation'
fi

printf '\n%d passed, %d failed\n' "$passed" "$failed"
(( failed == 0 ))
