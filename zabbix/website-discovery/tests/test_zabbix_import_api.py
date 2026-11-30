"""Regression tests for Zabbix JSON-RPC authentication request shapes."""
from __future__ import annotations

import importlib.util
import json
import threading
import unittest
from http.server import BaseHTTPRequestHandler, HTTPServer
from pathlib import Path


IMPORTER = Path(__file__).with_name("zabbix-import.py")
SPEC = importlib.util.spec_from_file_location("zabbix_import", IMPORTER)
assert SPEC is not None and SPEC.loader is not None
zabbix_import = importlib.util.module_from_spec(SPEC)
SPEC.loader.exec_module(zabbix_import)


class RequestHandler(BaseHTTPRequestHandler):
    def do_POST(self):
        length = int(self.headers["Content-Length"])
        payload = json.loads(self.rfile.read(length))
        self.server.requests.append((payload, self.headers.get("Authorization")))
        body = json.dumps({"jsonrpc": "2.0", "result": True, "id": payload["id"]}).encode()
        self.send_response(200)
        self.send_header("Content-Type", "application/json-rpc")
        self.send_header("Content-Length", str(len(body)))
        self.end_headers()
        self.wfile.write(body)

    def log_message(self, *args):
        pass


class ZabbixApiRequestTests(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        cls.server = HTTPServer(("127.0.0.1", 0), RequestHandler)
        cls.server.requests = []
        cls.thread = threading.Thread(target=cls.server.serve_forever, daemon=True)
        cls.thread.start()
        zabbix_import.API_URL = f"http://127.0.0.1:{cls.server.server_port}/api_jsonrpc.php"

    @classmethod
    def tearDownClass(cls):
        cls.server.shutdown()
        cls.server.server_close()

    def setUp(self):
        self.server.requests.clear()

    def test_authenticated_configuration_call_uses_auth_property(self):
        self.assertTrue(zabbix_import.request("configuration.import", {}, auth="test-token"))
        payload, authorization = self.server.requests[-1]
        self.assertEqual(payload["auth"], "test-token")
        self.assertIsNone(authorization)

    def test_logout_uses_empty_array_and_bearer_header(self):
        self.assertTrue(
            zabbix_import.request("user.logout", [], auth="test-token", auth_header=True)
        )
        payload, authorization = self.server.requests[-1]
        self.assertEqual(payload["params"], [])
        self.assertNotIn("auth", payload)
        self.assertEqual(authorization, "Bearer test-token")


if __name__ == "__main__":
    unittest.main()
