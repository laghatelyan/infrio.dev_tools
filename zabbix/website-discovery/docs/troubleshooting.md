# Troubleshooting

- Run `nginx -T` and `apachectl -S` as root and confirm the expected vhosts appear.
- On HestiaCP, Nginx may use `/usr/local/hestia/nginx/sbin/hestia-nginx -T`; Apache may be available as `/usr/sbin/apache2 -S`. The discovery script checks these Hestia-compatible names and paths automatically.
- If only the Apache binary is installed (without `apache2ctl`), the discovery script loads the `envvars` file under Apache's compiled `HTTPD_ROOT` before running `-S`.
- When a hostname is configured in both Nginx and Apache, external checks use its Nginx endpoint; Apache-only hosts and their configured ports remain discoverable. If stale discovered items remain after updating the script, allow the LLD lifetime to expire or remove those discovered items in Zabbix.
- Run `/usr/local/sbin/website-discovery.sh` and validate the JSON with `python -m json.tool` if Python is available for diagnostics (Python is not a runtime dependency).
- Run `sudo -u zabbix zabbix_agent2 -t website.discovery`.
- On the server/proxy, run `website-check.sh` as the Zabbix service user.
- Confirm DNS resolution and outbound TCP access from the server/proxy.
- Check `ExternalScripts` and server/proxy logs if external checks return unsupported item or execution errors.
