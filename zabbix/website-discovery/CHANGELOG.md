# Changelog

## 1.0.0 — 2026-11-30
- Added an importable Zabbix 8.0 template with item/trigger prototypes.
- Split agent and server/proxy installation so external checks are installed in the configured ExternalScripts directory.
- Report TLS retrieval/parse errors as unsupported external checks instead of returning a misleading zero.
- Excluded wildcard server names from discovery targets.
- Fixed Nginx discovery records with an empty bind address being dropped by Bash field splitting.
- Detect Apache HTTPS vhosts on non-standard ports when `SSLEngine on` is present in the source VirtualHost file.
- Added Bash smoke tests for Nginx/Apache discovery, HTTP/TLS checks and template structure.
- Added configurable template macros and response-time / critical TLS-expiry triggers.
- Added Ubuntu CI and an isolated Zabbix 8.0 API import job for the template.

## Unreleased

## 0.1.0-alpha
- Initial Nginx and Apache discovery implementation.
- Zabbix Agent 2 UserParameter installer.
- Server/proxy-side HTTP and TLS external check helper.
- Initial documentation and installation scripts.
