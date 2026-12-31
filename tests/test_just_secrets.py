"""`just secrets` gives each host only the keys and pi models it may hold.

Runs the real recipe in a scratch copy with a fake `op` and `hostname`.
"""

from __future__ import annotations

import json
import os
import shutil
import subprocess
import tempfile
import unittest
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
MACHINES = {"moria", "bree", "dungeon"}
TEMPLATES = [
    "nixos/justfile",
    "nixos/secrets/.env.tpl",
    "nixos/secrets/wayvnc.conf.tpl",
    "dot/omlx/.omlx/settings.json.tpl",
    "dot/pi/.pi/agent/models.json.tpl",
    "dot/pi/.pi/agent/homeassistant.json.tpl",
]
FAKE_OP = """#!/usr/bin/env bash
[ "$1" = read ] && { echo fake; exit; }
in=/dev/stdin
while [ $# -gt 0 ]; do
  case "$1" in -i) in=$2; shift ;; -o) out=$2; shift ;; esac
  shift
done
cat "$in" > "$out"
"""


@unittest.skipUnless(shutil.which("just") and shutil.which("zsh"), "needs just and zsh")
class JustSecrets(unittest.TestCase):
    def render(self, host: str) -> tuple[set[str], dict]:
        with tempfile.TemporaryDirectory() as d:
            root = Path(d)
            for rel in TEMPLATES:
                (root / rel).parent.mkdir(parents=True, exist_ok=True)
                shutil.copy(ROOT / rel, root / rel)
            fakes = root / "fakes"
            fakes.mkdir()
            for name, text in (("op", FAKE_OP), ("hostname", f"#!/bin/sh\necho {host}\n")):
                (fakes / name).write_text(text)
                (fakes / name).chmod(0o755)
            env = {**os.environ, "HOME": d, "PATH": f"{fakes}:{os.environ['PATH']}", "OP_SERVICE_ACCOUNT_TOKEN": "fake"}
            subprocess.run(["just", "secrets"], cwd=root / "nixos", env=env, check=True, capture_output=True)
            lines = (root / "nixos/secrets/.env").read_text().splitlines()
            models = json.loads((root / "dot/pi/.pi/agent/models.json").read_text())
            return {line.split("=")[0] for line in lines if "=" in line}, models["providers"]

    def test_only_the_model_machines_get_brees_key(self) -> None:
        for host in ("moria", "bree", "dungeon", "citadel", "rohan", "foundation", "renamed"):
            keys, _ = self.render(host)
            self.assertEqual("BREE_LLAMA_API_KEY" in keys, host in MACHINES, host)

    def test_macs_offer_the_machines_with_their_own_on_loopback(self) -> None:
        for host in ("moria", "dungeon"):
            _, providers = self.render(host)
            self.assertEqual(set(providers), {"litellm"} | MACHINES)
            for name in MACHINES:
                self.assertEqual("127.0.0.1" in providers[name]["baseUrl"], name == host, f"{name} on {host}")

    def test_citadel_gets_no_providers(self) -> None:
        # Nix writes citadel's models.json.
        self.assertEqual(self.render("citadel")[1], {})

    def test_an_unknown_host_gets_no_gateway_key(self) -> None:
        keys, providers = self.render("renamed")
        self.assertEqual(providers, {})
        self.assertNotIn("LITELLM_API_KEY", keys)


if __name__ == "__main__":
    unittest.main()
