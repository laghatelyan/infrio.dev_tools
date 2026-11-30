# Installation

See the main [README](../README.md) for the complete installation procedure.

The monitored host receives only the discovery script and Agent 2 UserParameter. The HTTP/TLS external check helper belongs on the Zabbix server/proxy, not on monitored hosts. Import `templates/website-discovery.yaml` into Zabbix 8.0.
