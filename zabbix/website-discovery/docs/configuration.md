# Configuration

The discovery key is `website.discovery`. It returns LLD macros `{#WEBSITE.HOST}`, `{#WEBSITE.BIND}`, `{#WEBSITE.PORT}` and `{#WEBSITE.SCHEME}`.

The importable Zabbix 8.0 template is `../templates/website-discovery.yaml`. It contains the LLD rule, external-check item prototypes, alert prototypes and an override that disables TLS items for HTTP sites. Review the template in the frontend after import.
