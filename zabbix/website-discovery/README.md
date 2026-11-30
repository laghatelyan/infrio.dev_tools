# Zabbix Website Discovery

Automatic discovery of Nginx and Apache virtual hosts for **Zabbix 8.0**, with HTTP/HTTPS checks executed by the **Zabbix server or proxy**.

> **Development status: Alpha.** The repository contains the Bash discovery and external-check scripts plus installation helpers. The Zabbix template export is not yet included; create the discovery rule and prototypes using the configuration below, then export the finished template from your own Zabbix 8.0 instance. Do not treat this initial release as production-validated.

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
- Nginx and/or Apache tools (`nginx -T`, `apachectl -S`, `apache2ctl -S` or `httpd -S`).
- `sudo` and `visudo` for the restricted discovery command.

### Zabbix server/proxy

- Zabbix 8.0.
- `curl` for HTTP checks.
- `openssl`, GNU `date` and `timeout` for TLS checks.
- External checks enabled and `ExternalScripts` pointing to the installed script directory.

## Installation on monitored host

Run as root from the cloned repository:

```bash
./install.sh
```

The installer places the discovery script in `/usr/local/sbin`, adds one restricted sudoers rule, configures `website.discovery` in the Agent 2 include directory and restarts Agent 2.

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

Copy `scripts/website-check.sh` to the configured `ExternalScripts` directory, e.g.:

```bash
install -o root -g zabbix -m 0750 scripts/website-check.sh /usr/lib/zabbix/externalscripts/website-check.sh
```

The actual directory depends on the package and `ExternalScripts` setting. Ensure the Zabbix server/proxy process user can execute the file. Restart server/proxy only if required by your deployment policy.

Examples:

```bash
sudo -u zabbix /usr/lib/zabbix/externalscripts/website-check.sh status example.org 443 https
sudo -u zabbix /usr/lib/zabbix/externalscripts/website-check.sh time example.org 443 https
sudo -u zabbix /usr/lib/zabbix/externalscripts/website-check.sh tls_days example.org 443 https
```

External checks execute on the Zabbix server, or on the proxy monitoring the host. See the [Zabbix external check documentation](https://www.zabbix.com/documentation/8.0/en/manual/config/items/itemtypes/external).

## Zabbix template configuration

Create a template named `Template Website Discovery by Agent 2` and link it to the monitored hosts.

### Discovery rule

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

### Item prototypes

Create the following prototypes under the discovery rule. Set type to **External check** (type value 10 in exports), information type to Numeric (unsigned) for status and Numeric (float) for response time.

| Name | Key | Type / value |
|---|---|---|
| `Website [{#WEBSITE.HOST}:{#WEBSITE.PORT}] HTTP status` | `website-check.sh[status,{#WEBSITE.HOST},{#WEBSITE.PORT},{#WEBSITE.SCHEME}]` | External check / Numeric unsigned |
| `Website [{#WEBSITE.HOST}:{#WEBSITE.PORT}] response time` | `website-check.sh[time,{#WEBSITE.HOST},{#WEBSITE.PORT},{#WEBSITE.SCHEME}]` | External check / Numeric float |
| `Website [{#WEBSITE.HOST}:{#WEBSITE.PORT}] TLS days remaining` | `website-check.sh[tls_days,{#WEBSITE.HOST},{#WEBSITE.PORT},{#WEBSITE.SCHEME}]` | External check / Numeric (signed) |
| `Website [{#WEBSITE.HOST}:{#WEBSITE.PORT}] TLS subject` | `website-check.sh[tls_subject,{#WEBSITE.HOST},{#WEBSITE.PORT},{#WEBSITE.SCHEME}]` | External check / Character |
| `Website [{#WEBSITE.HOST}:{#WEBSITE.PORT}] TLS issuer` | `website-check.sh[tls_issuer,{#WEBSITE.HOST},{#WEBSITE.PORT},{#WEBSITE.SCHEME}]` | External check / Character |

Set update intervals around 1m for status/time and 1h for certificate metadata. Avoid very short intervals on hosts with hundreds of discovered vhosts.

For HTTP-only vhosts, the TLS prototypes should be filtered out with an LLD override where `{#WEBSITE.SCHEME}` does not equal `https`.

### Trigger prototypes

Suggested trigger prototypes:

- HTTP check failed: `last(/Template Website Discovery by Agent 2/website-check.sh[status,{#WEBSITE.HOST},{#WEBSITE.PORT},{#WEBSITE.SCHEME}])=0`
- HTTP 5xx: status is between 500 and 599.
- TLS expires within 30 days: TLS days remaining is below 30 and above 0.
- TLS expires within 7 days: TLS days remaining is below 7 and above 0.

Use the exact discovered item key in the expression generated by your Zabbix frontend. For a robust deployment, distinguish connection failure (`0`) from an HTTP response such as `404` (the server is reachable, but the site may be misconfigured).

## Important limitations

- The parser reads active configuration output, but it is intentionally lightweight and is not a complete Nginx/Apache configuration parser.
- Nginx includes are expanded by `nginx -T`; unusual multiline directives, complex quoting, variables and uncommon listen syntax need additional testing.
- Apache parsing depends on the human-readable `-S` output, which can vary between versions and distributions.
- Wildcard server names, regex server names, default-only virtual hosts and Unix-socket-only listeners are not reliable external check targets and may be omitted.
- A configured vhost is not proof that public DNS, firewall, routing or NAT makes it reachable.
- HTTP checks request `/` and follow redirects. They do not validate application-specific content.
- The HTTP status/time check uses `curl -k` so a broken certificate does not hide HTTP availability. TLS validity is measured separately with OpenSSL.
- The TLS script connects to the hostname and port from the Zabbix server/proxy. DNS must resolve there.
- The TLS helper currently returns `0` if certificate retrieval fails; use the HTTP status item alongside it to distinguish reachability problems.
- TLS subject/issuer are text values and should not be used as numeric trigger data.
- The initial repository does not include a prebuilt, schema-validated Zabbix YAML/XML template. Configure the rule/prototypes above in Zabbix 8.0 and export the template from the frontend.

## Uninstallation

On the monitored host:

```bash
./uninstall.sh
```

Remove `website-check.sh` from the ExternalScripts directory on each server/proxy manually. Unlink the template before deleting it from Zabbix.

## Security

The agent-side script is run through a narrowly scoped sudoers entry. It does not accept user-supplied command arguments. External checks execute as the Zabbix server/proxy service user. Restrict write access to both script directories to administrators.

## License

MIT. See [LICENSE](LICENSE).
