# Changelog

## Unreleased
- Added an importable Zabbix 8.0 template with item/trigger prototypes.
- Split agent and server/proxy installation so external checks are installed in the configured ExternalScripts directory.
- Report TLS retrieval/parse errors as unsupported external checks instead of returning a misleading zero.
- Excluded wildcard server names from discovery targets.

## 0.1.0-alpha
- Initial Nginx and Apache discovery implementation.
- Zabbix Agent 2 UserParameter installer.
- Server/proxy-side HTTP and TLS external check helper.
- Initial documentation and installation scripts.
