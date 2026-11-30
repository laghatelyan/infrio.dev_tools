# Zabbix Website Discovery

Automatic discovery of Nginx and Apache virtual hosts for **Zabbix 8.0**, with HTTP/HTTPS checks executed by the **Zabbix server or proxy**.

> **Stable release: 1.0.0.** CI tests the scripts on Ubuntu 22.04 and 24.04 and imports the template into Zabbix 8.0.

## Architecture

1. `website-discovery.sh` runs on the monitored Linux host through Zabbix Agent 2 and reads active Nginx (`nginx -T`) and Apache (`apachectl -S`) configuration output.
2. The script returns JSON for Zabbix Low-Level Discovery (LLD).
3. LLD creates per-site item prototypes.
4. HTTP/HTTPS checks run on the Zabbix server. When the monitored host is assigned to a proxy, checks are executed by that proxy.
5. `website-check.sh` is an optional **External check** for TLS certificate expiry and certificate metadata. It must be installed on every Zabbix server/proxy that executes these checks.

## Features

- Nginx virtual host discovery from `nginx -T`.
- Apache name-based VirtualHost and Alias discovery from `apachectl -S`.
- Hostname, bind address, port and inferred scheme in LLD JSON.
- Non-standard configured ports are retained.
- Duplicate records are removed and output is sorted.
- HTTP status and response-time checks from Zabbix server/proxy using external checks.
- HTTPS certificate expiry, subject and issuer checks using OpenSSL on server/proxy.
- No Python, PHP, Node.js, jq or third-party package is required by the discovery script.

## Requirements

### Monitored Linux host

- Zabbix Agent 2.
- Bash 4 or newer.
- Nginx and/or Apache tools. The discovery script supports `nginx -T`, HestiaCP's `hestia-nginx -T`, `apachectl -S`, `apache2ctl -S`, `httpd -S` and `apache2 -S`.
- `sudo` and `visudo` (provided by the sudo package) for the restricted discovery command. The installer checks `/usr/sbin` and `/sbin` if `visudo` is missing from `PATH`.

### Zabbix server/proxy

- Zabbix 8.0.
- `curl` for HTTP checks.
- `openssl`, GNU `date` and `timeout` for TLS checks.
- External checks enabled and `ExternalScripts` pointing to the installed script directory.

## Development checks

The local harness uses Bash 4+, Python 3 and PyYAML. It runs with mocks, so it does not need a live web server, Zabbix server or third-party monitoring packages:

```bash
python3 -m pip install -r tests/requirements.txt
bash tests/run.sh
```

This validates script behavior and template structure/references. The GitHub Actions workflow also starts an isolated Zabbix 8.0 stack and imports the template through the official API.

To run the importer against your own disposable Zabbix 8.0 instance, set `ZABBIX_API_URL`, `ZABBIX_USERNAME` and `ZABBIX_PASSWORD`, then run `python3 tests/zabbix-import.py`. It creates or updates the template in that instance, so do not point it at production.

## Installation on monitored host

Run as root from the cloned repository:

```bash
./install.sh
```

The installer places only the discovery script on the monitored host, adds one restricted sudoers rule, configures `website.discovery` in the Agent 2 include directory and restarts Agent 2.

Test locally:

```bash
/usr/local/sbin/website-discovery.sh
sudo -u zabbix zabbix_agent2 -t website.discovery
```

Expected output shape:

```json
{"data":[
  {"{#WEBSITE.HOST}":"example.org","{#WEBSITE.BIND}":"","{#WEBSITE.PORT}":"443","{#WEBSITE.SCHEME}":"https"}
]}
```

## Install external checks on Zabbix server/proxy

On each Zabbix server/proxy that executes the checks, run the installer as root and pass the configured `ExternalScripts` directory if it differs from the default:

```bash
sudo ./install-external-check.sh /usr/lib/zabbix/externalscripts
```

The directory must already exist and the `zabbix` group must be present. Ensure the path matches `ExternalScripts`; restart the server/proxy only if required by your deployment policy.

Examples:

```bash
sudo -u zabbix /usr/lib/zabbix/externalscripts/website-check.sh status example.org 443 https
sudo -u zabbix /usr/lib/zabbix/externalscripts/website-check.sh time example.org 443 https
sudo -u zabbix /usr/lib/zabbix/externalscripts/website-check.sh tls_days example.org 443 https
```

External checks execute on the Zabbix server, or on the proxy monitoring the host. See the [Zabbix external check documentation](https://www.zabbix.com/documentation/8.0/en/manual/config/items/itemtypes/external).
The helper also supports `tls_subject` and `tls_issuer` for manual checks; these text modes are not included as template items because external-check error output can be stored as text data.

## Import the Zabbix template

Import [`templates/website-discovery.yaml`](templates/website-discovery.yaml) in **Data collection → Templates → Import**, then link `Template Website Discovery by Agent 2` to the monitored hosts. It includes the discovery rule, HTTP/TLS item prototypes, availability/5xx/response-time/certificate trigger prototypes and an override that disables TLS prototypes and triggers for HTTP-only sites.

Checks execute on the server/proxy assigned to the monitored host. Confirm that server/proxy DNS can resolve each discovered hostname and outbound access is allowed. The TLS certificate item becomes unsupported if certificate retrieval or parsing fails, so monitoring distinguishes that failure from an actual certificate with zero days remaining.

### Included discovery configuration

The discovery rule is configured as follows:

| Field | Value |
|---|---|
| Name | Website discovery |
| Type | Zabbix agent (active) |
| Key | `website.discovery` |
| Update interval | `5m` |
| Keep lost resources | Disable immediately; delete after `7d` |

LLD macros are included directly in the discovery JSON:

- `{#WEBSITE.HOST}`
- `{#WEBSITE.BIND}`
- `{#WEBSITE.PORT}`
- `{#WEBSITE.SCHEME}`

The template exposes macros for discovery and check intervals, per-check timeout, response-time warning, and warning/critical TLS expiry windows. Defaults are 5m discovery, 1m HTTP checks, 1h TLS checks, 20s timeout, 2s average response-time warning, and 30/7-day TLS warning/critical windows. TLS days remaining is signed so expired certificates report negative values; retrieval failures make the item unsupported.

## Important limitations

- The parser reads active configuration output, but it is intentionally lightweight and is not a complete Nginx/Apache configuration parser.
- Nginx includes are expanded by `nginx -T`; unusual multiline directives, complex quoting, variables and uncommon listen syntax need additional testing.
- Apache parsing depends on the human-readable `-S` output, which can vary between versions and distributions. For non-443 HTTPS vhosts, scheme inference checks the source VirtualHost file reported by `apachectl -S` for `SSLEngine on`; SSL directives supplied through complex include/variable setups may not be detected.
- Wildcard server names, regex server names, default-only virtual hosts and Unix-socket-only listeners are not reliable external check targets and are omitted.
- If the same hostname appears in both Nginx and Apache configuration, only its Nginx endpoint is used for external checks. Apache entries whose host is the bind address of a discovered Nginx website are also omitted, avoiding default backend IP targets. Apache-only hosts and custom ports remain supported. Regex and wildcard names are omitted because they are not literal check targets.
- A configured vhost is not proof that public DNS, firewall, routing or NAT makes it reachable.
- HTTP checks request `/` and follow redirects. They do not validate application-specific content.
- The HTTP status/time check uses `curl -k` so a broken certificate does not hide HTTP availability. TLS validity is measured separately with OpenSSL.
- The TLS item reports certificate expiry only; it does not validate certificate trust chains or hostname matching.
- The TLS script connects to the hostname and port from the Zabbix server/proxy. DNS must resolve there.
- The TLS helper fails the item when certificate retrieval or expiry parsing fails; inspect unsupported item details and the HTTP status item to diagnose reachability.
- TLS subject/issuer are text values and should not be used as numeric trigger data.
- The YAML template follows the Zabbix 8.0 import format; importing it into a live Zabbix instance is the final schema validation step.

## Uninstallation

On the monitored host:

```bash
./uninstall.sh
```

Remove `website-check.sh` from the ExternalScripts directory on each server/proxy manually. Unlink the template before deleting it from Zabbix.

## Security

The agent-side script is run through a narrowly scoped sudoers entry that permits no command-line arguments. External checks execute as the Zabbix server/proxy service user.

HTTP/TLS checks connect from the Zabbix server/proxy to each discovered host and port. HTTP checks follow up to five redirects and use `curl -k` so certificate problems do not hide availability. Treat discovery data as trusted input: only link this template to hosts whose web-server configuration is trusted, and restrict server/proxy egress to approved destinations. Otherwise, a discovered name or redirect could be used to make the server/proxy access internal services. TLS expiry is checked separately and does not validate the certificate chain.

Keep private credentials and key files out of the repository; the root `.gitignore` excludes common local credential and key file patterns.

## License

MIT. See [LICENSE](LICENSE).
