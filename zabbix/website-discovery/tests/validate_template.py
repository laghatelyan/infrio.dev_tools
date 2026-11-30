#!/usr/bin/env python3
"""Validate the repository's Zabbix template structure and internal references."""
from __future__ import annotations

import re
import sys
from pathlib import Path

import yaml


ROOT = Path(__file__).resolve().parents[1]
TEMPLATE_FILE = ROOT / "templates" / "website-discovery.yaml"
DISCOVERY_FILE = ROOT / "scripts" / "website-discovery.sh"


def require(condition: bool, message: str) -> None:
    if not condition:
        raise AssertionError(message)


def walk_uuids(value):
    if isinstance(value, dict):
        for key, item in value.items():
            if key == "uuid":
                yield item
            else:
                yield from walk_uuids(item)
    elif isinstance(value, list):
        for item in value:
            yield from walk_uuids(item)


def main() -> None:
    exported = yaml.safe_load(TEMPLATE_FILE.read_text(encoding="utf-8"))
    require(set(exported) == {"zabbix_export"}, "unexpected YAML root keys")
    config = exported["zabbix_export"]
    require(config.get("version") == "8.0", "template export version must be 8.0")
    templates = config.get("templates", [])
    require(len(templates) == 1, "expected exactly one exported template")
    template = templates[0]
    require(
        template.get("template") == "Template Website Discovery by Agent 2",
        "unexpected template technical name",
    )

    rules = template.get("discovery_rules", [])
    require(len(rules) == 1, "expected one website discovery rule")
    rule = rules[0]
    require(rule.get("type") == "ZABBIX_ACTIVE", "discovery must use active agent checks")
    require(rule.get("key") == "website.discovery", "discovery key mismatch")

    discovery_script = DISCOVERY_FILE.read_text(encoding="utf-8")
    for macro in ("HOST", "BIND", "PORT", "SCHEME"):
        require(
            f"{{#WEBSITE.{macro}}}" in discovery_script,
            f"discovery script does not emit WEBSITE.{macro}",
        )

    items = rule.get("item_prototypes", [])
    item_keys = {item["key"] for item in items}
    require(len(items) == 3, "expected status, response-time and TLS-expiry prototypes")
    for item in items:
        require(item.get("type") == "EXTERNAL", f"{item['name']} is not an external check")
        require(item.get("timeout") == "{$WEBSITE.CHECK.TIMEOUT}", f"{item['name']} must use the configurable timeout macro")
        for macro in ("HOST", "PORT", "SCHEME"):
            require(f"{{#WEBSITE.{macro}}}" in item["key"], f"{item['name']} lacks {macro} macro")

    trigger_items = set()
    for trigger in rule.get("trigger_prototypes", []):
        trigger_items.update(re.findall(r"website-check\.sh\[[^]]+\]", trigger["expression"]))
    require(trigger_items <= item_keys, "trigger expression references an absent item prototype")
    require(len(rule.get("trigger_prototypes", [])) == 5, "expected availability, 5xx, response-time and TLS triggers")
    macros = {macro["macro"]: macro.get("value") for macro in template.get("macros", [])}
    required_macros = {
        "{$WEBSITE.DISCOVERY.INTERVAL}",
        "{$WEBSITE.HTTP.INTERVAL}",
        "{$WEBSITE.TLS.INTERVAL}",
        "{$WEBSITE.CHECK.TIMEOUT}",
        "{$WEBSITE.RESPONSE.TIME.WARN}",
        "{$WEBSITE.TLS.EXPIRY.WARN}",
        "{$WEBSITE.TLS.EXPIRY.CRIT}",
    }
    require(required_macros <= macros.keys(), "missing tunable template macros")
    require(macros["{$WEBSITE.CHECK.TIMEOUT}"] == "20s", "default check timeout must be 20 seconds")

    overrides = rule.get("overrides", [])
    require(len(overrides) == 1, "expected HTTP-only TLS override")
    override = overrides[0]
    require(
        any(
            condition.get("macro") == "{#WEBSITE.SCHEME}"
            and condition.get("value") == "^http$"
            for condition in override.get("filter", {}).get("conditions", [])
        ),
        "TLS override must match HTTP-only sites",
    )

    uuids = list(walk_uuids(config))
    require(all(re.fullmatch(r"[0-9a-f]{32}", value) for value in uuids), "invalid UUID format")
    require(len(uuids) == len(set(uuids)), "duplicate UUID in template export")
    print(f"Template structure valid: {len(items)} item prototypes, 5 trigger prototypes, {len(uuids)} unique UUIDs")


if __name__ == "__main__":
    try:
        main()
    except (AssertionError, KeyError, TypeError, yaml.YAMLError) as error:
        print(f"Template validation failed: {error}", file=sys.stderr)
        raise SystemExit(1)
