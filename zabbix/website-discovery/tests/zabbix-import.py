#!/usr/bin/env python3
"""Import the shipped template into a running Zabbix 8.0 test instance."""
from __future__ import annotations

import json
import os
import sys
import time
import urllib.error
import urllib.request
from pathlib import Path


API_URL = os.environ.get("ZABBIX_API_URL", "http://127.0.0.1:8080/api_jsonrpc.php")
USERNAME = os.environ.get("ZABBIX_USERNAME", "Admin")
PASSWORD = os.environ.get("ZABBIX_PASSWORD", "zabbix")
TEMPLATE = Path(__file__).resolve().parents[1] / "templates" / "website-discovery.yaml"


def request(method: str, params, auth: str | None = None, auth_header: bool = False):
    request_id = int(time.time() * 1000) % 2_000_000_000
    body = {"jsonrpc": "2.0", "method": method, "params": params, "id": request_id}
    if auth and not auth_header:
        body["auth"] = auth
    headers = {"Content-Type": "application/json-rpc"}
    if auth and auth_header:
        headers["Authorization"] = f"Bearer {auth}"
    req = urllib.request.Request(
        API_URL,
        data=json.dumps(body).encode("utf-8"),
        headers=headers,
    )
    with urllib.request.urlopen(req, timeout=10) as response:
        result = json.load(response)
    if "error" in result:
        error = result["error"]
        raise RuntimeError(f"{method} failed ({error.get('code')}): {error.get('data', error.get('message'))}")
    return result["result"]


def wait_for_api() -> None:
    deadline = time.monotonic() + 300
    last_error = "API has not responded"
    while time.monotonic() < deadline:
        try:
            version = request("apiinfo.version", {})
            if not str(version).startswith("8.0."):
                raise RuntimeError(f"expected Zabbix 8.0, received {version}")
            return
        except (OSError, TimeoutError, urllib.error.URLError, RuntimeError) as error:
            last_error = str(error)
            time.sleep(5)
    raise RuntimeError(f"Zabbix API did not become ready: {last_error}")


def main() -> None:
    wait_for_api()
    token = request("user.login", {"username": USERNAME, "password": PASSWORD})
    try:
        source = TEMPLATE.read_text(encoding="utf-8")
        imported = request(
            "configuration.import",
            {
                "format": "yaml",
                "source": source,
                "rules": {
                    "template_groups": {"createMissing": True, "updateExisting": True},
                    "templates": {"createMissing": True, "updateExisting": True},
                    "discoveryRules": {"createMissing": True, "updateExisting": True, "deleteMissing": True},
                    "items": {"createMissing": True, "updateExisting": True, "deleteMissing": True},
                    "triggers": {"createMissing": True, "updateExisting": True, "deleteMissing": True},
                },
            },
            auth=token,
        )
        if imported is not True:
            raise RuntimeError(f"configuration.import returned {imported!r}")
        templates = request(
            "template.get",
            {
                "output": ["templateid", "host", "name"],
                "filter": {"host": ["Template Website Discovery by Agent 2"]},
            },
            auth=token,
        )
        if len(templates) != 1:
            raise RuntimeError(f"expected one imported template, found {len(templates)}")
        print("Zabbix 8.0 imported templates/website-discovery.yaml successfully")
    finally:
        request("user.logout", [], auth=token, auth_header=True)


if __name__ == "__main__":
    try:
        main()
    except (OSError, RuntimeError, urllib.error.URLError) as error:
        print(f"Zabbix template import failed: {error}", file=sys.stderr)
        raise SystemExit(1)
