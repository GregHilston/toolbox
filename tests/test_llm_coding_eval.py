"""llm-coding-eval: every task's test accepts its reference, rejects a stub, and a fake endpoint scores end to end."""

from __future__ import annotations

import argparse
import json
import sys
import threading
import unittest
from http.server import BaseHTTPRequestHandler, HTTPServer

from _loader import BIN, load

sys.path.insert(0, str(BIN / "llm-coding-eval"))
mod = load("llm-coding-eval/run.py")
tasks = sys.modules["tasks"]


class TestExtract(unittest.TestCase):
    def test_longest_block_wins(self):
        reply = "```python\nlong = 1\nmore = 2\n```\nuse: \n```\nf()\n```"
        self.assertEqual(mod.extract_code(reply), "long = 1\nmore = 2\n")

    def test_unterminated_fence(self):
        self.assertEqual(mod.extract_code("```python\nx = 1\n"), "x = 1\n")

    def test_no_fence(self):
        self.assertEqual(mod.extract_code("x = 1"), "x = 1")


class TestTargets(unittest.TestCase):
    def test_parse(self):
        t = mod.parse_target("a=http://h/v1|m|key")
        self.assertEqual((t["label"], t["url"], t["model"], t["key"]), ("a", "http://h/v1", "m", True))
        self.assertFalse(mod.parse_target("a=http://h/v1|m")["key"])

    def test_parse_rejects(self):
        with self.assertRaises(SystemExit):
            mod.parse_target("nonsense")


@unittest.skipUnless(mod.sandbox_prefix(), "needs sandbox-exec or unshare")
class TestSelftest(unittest.TestCase):
    def test_tasks_are_sound(self):
        sandbox = mod.sandbox_prefix()
        runnable = [t for t in tasks.TASKS if t["kind"] != "nix" or mod.has_nix()]
        self.assertEqual(mod.selftest(runnable, sandbox), 0)

    def test_ids_unique(self):
        ids = [t["id"] for t in tasks.TASKS]
        self.assertEqual(len(ids), len(set(ids)))

    def test_network_is_denied(self):
        task = {"kind": "py", "test": "import solution", "id": "net"}
        code = (
            "import socket\ns = socket.socket()\ns.settimeout(2)\n"
            "try:\n    s.connect(('1.1.1.1', 80))\nexcept OSError:\n    pass\nelse:\n    raise SystemExit('connected')\n"
        )
        self.assertEqual(mod.check(task, code, mod.sandbox_prefix()), (True, ""))

    def test_secrets_and_writes_are_out_of_reach(self):
        import os
        os.environ["LITELLM_API_KEY"] = "sentinel"
        self.addCleanup(os.environ.pop, "LITELLM_API_KEY")
        task = {"kind": "py", "test": "import solution", "id": "env"}
        self.assertTrue(mod.check(task, "import os\nassert 'LITELLM_API_KEY' not in os.environ\n", mod.sandbox_prefix())[0])
        if mod.sandbox_prefix()[0] == "sandbox-exec":
            code = "try:\n    open('/tmp/llm-eval-write-probe', 'w')\nexcept OSError:\n    pass\nelse:\n    raise SystemExit('wrote')\n"
            self.assertTrue(mod.check(task, code, mod.sandbox_prefix())[0])


class Handler(BaseHTTPRequestHandler):
    refs: dict[str, str] = {}

    def do_POST(self):
        body = json.loads(self.rfile.read(int(self.headers["content-length"])))
        prompt = body["messages"][-1]["content"]
        ref = next((t["ref"] for t in tasks.TASKS if t["prompt"] == prompt), "")
        if body["model"] == "bad":
            ref = "x = 1"
        out = json.dumps({
            "choices": [{"message": {"content": f"```\n{ref}```"}, "finish_reason": "stop"}],
            "usage": {"prompt_tokens": 100, "completion_tokens": 50},
        }).encode()
        self.send_response(200)
        self.send_header("content-type", "application/json")
        self.send_header("x-litellm-response-cost", "0.002")
        self.end_headers()
        self.wfile.write(out)

    def log_message(self, *a):
        pass


@unittest.skipUnless(mod.sandbox_prefix(), "needs sandbox-exec or unshare")
class TestEndToEnd(unittest.TestCase):
    def test_scores_and_cost(self):
        srv = HTTPServer(("127.0.0.1", 0), Handler)
        threading.Thread(target=srv.serve_forever, daemon=True).start()
        self.addCleanup(srv.server_close)
        self.addCleanup(srv.shutdown)
        url = f"http://127.0.0.1:{srv.server_port}/v1"
        subset = [t for t in tasks.TASKS if t["id"] in ("two_sum", "roman_to_int")]
        args = argparse.Namespace(max_tokens=100, timeout=10, dump=None)
        sandbox = mod.sandbox_prefix()
        good = mod.run_target({"label": "good", "url": url, "model": "ok", "key": False}, subset, None, args, sandbox)
        bad = mod.run_target({"label": "bad", "url": url, "model": "bad", "key": False}, subset, None, args, sandbox)
        self.assertEqual([r["passed"] for r in good], [True, True])
        self.assertEqual([r["passed"] for r in bad], [False, False])
        table = mod.summarize(good + bad, {})
        self.assertIn("| good | 2/2 | 100 |", table)
        self.assertIn("| bad | 0/2 | 0 |", table)
        self.assertIn("0.0040", table)

    def test_stops_after_repeated_errors(self):
        subset = tasks.TASKS[:6]
        args = argparse.Namespace(max_tokens=10, timeout=1, dump=None)
        orig = mod.time.sleep
        mod.time.sleep = lambda s: None
        self.addCleanup(setattr, mod.time, "sleep", orig)
        res = mod.run_target({"label": "dead", "url": "http://127.0.0.1:1/v1", "model": "m", "key": False},
                             subset, None, args, mod.sandbox_prefix())
        self.assertEqual(len(res), 6)
        self.assertEqual([r["reason"] for r in res[3:]], ["not run"] * 3)


if __name__ == "__main__":
    unittest.main()
