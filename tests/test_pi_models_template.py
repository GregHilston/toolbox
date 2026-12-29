"""pi's models.json template offers the LiteLLM gateway as home-lab defines it.

The aliases and the key reference are a contract with home-lab's gateway config,
and pi.nix reads this same file for rohan's models.json and the Ctrl+P cycle, so
a typo here breaks every host at once.
"""

from __future__ import annotations

import json
import re
import unittest
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
TEMPLATE = ROOT / "dot" / "pi" / ".pi" / "agent" / "models.json.tpl"


class GatewayProvider(unittest.TestCase):
    def setUp(self) -> None:
        self.providers = json.loads(TEMPLATE.read_text())["providers"]
        self.gateway = self.providers["litellm"]

    def test_is_listed_first(self) -> None:
        self.assertEqual(next(iter(self.providers)), "litellm")

    def test_endpoint_and_key(self) -> None:
        self.assertEqual(self.gateway["baseUrl"], "https://llm.grehg2.xyz/v1")
        self.assertEqual(self.gateway["apiKey"], "{{ op://Infra/LiteLLM/master_key }}")

    def test_offers_exactly_the_gateway_aliases(self) -> None:
        ids = [m["id"] for m in self.gateway["models"]]
        self.assertEqual(sorted(ids), ["cloud", "cloud-deepseek", "cloud-go", "cloud-goat", "cloud-luna", "cloud-zro", "local-big", "local-lab", "local-small"])

    def test_local_aliases_fit_the_lab_profile(self) -> None:
        # Past 65536 the oMLX :lab profile rejects the prompt.
        for m in self.gateway["models"]:
            if m["id"].startswith("local-"):
                self.assertLessEqual(m["contextWindow"], 65536, m["id"])

    def test_only_cloud_aliases_cost_money(self) -> None:
        for m in self.gateway["models"]:
            paid = any(m["cost"].values())
            self.assertEqual(paid, m["id"].startswith("cloud"), m["id"])

    def test_gateway_labels_name_no_machine(self) -> None:
        # Else `--model bree` can resolve to the gateway.
        for m in self.gateway["models"]:
            self.assertNotRegex(m["name"], r"(?i)moria|bree|dungeon", m["id"])


class MachineProviders(unittest.TestCase):
    def setUp(self) -> None:
        providers = json.loads(TEMPLATE.read_text())["providers"]
        self.omlx = providers["omlx"]
        self.machines = {name: providers[name] for name in ("moria", "bree", "dungeon")}
        self.window = {m["id"]: m["contextWindow"] for p in self.machines.values() for m in p["models"]}

    def test_citadel_keeps_its_own_omlx(self) -> None:
        self.assertEqual(self.omlx["baseUrl"], "http://127.0.0.1:8000/v1")
        self.assertTrue(self.omlx["apiKey"].startswith("!/usr/bin/jq "))

    def test_citadel_offers_only_the_models_nix_installs(self) -> None:
        host = (ROOT / "nixos/hosts/macs/citadel/default.nix").read_text()
        light = re.search(r'lightModel = \{\s+dir = "([^"]+)"', host)
        extra = re.findall(r'^    models\."([^"]+)" =', host, re.M)
        self.assertEqual([m["id"] for m in self.omlx["models"]], [light[1], *extra])

    def test_citadel_loads_only_part_of_the_agent_suite(self) -> None:
        # All of it brings a second, unsandboxed bash.
        host = (ROOT / "nixos/hosts/macs/citadel/default.nix").read_text()
        self.assertIn('source = "npm:pi-agent-suite";', host)
        self.assertNotRegex(host, r'(?m)^\s+"npm:pi-agent-suite"$')

    def test_citadel_thinks_only_on_qwen(self) -> None:
        # pi.nix starts each reasoning model at medium.
        thinks = [m for m in self.omlx["models"] if m.get("reasoning")]
        self.assertEqual([m["id"] for m in thinks], ["Qwen4-35B-A3B-oQ3h-mtp"])
        self.assertEqual(thinks[0]["thinkingLevelMap"]["medium"], "medium")

    def test_entries_name_their_machine(self) -> None:
        for name, p in self.machines.items():
            for m in p["models"]:
                self.assertTrue(m["name"].startswith(name), m["name"])

    def test_keys_are_looked_up_never_rendered(self) -> None:
        for name, p in self.machines.items():
            var = "BREE_LLAMA_API_KEY" if name == "bree" else "OMLX_API_KEY"
            self.assertTrue(p["apiKey"].startswith("!"), name)
            self.assertTrue(p["apiKey"].endswith(f"with-secrets\" {var} -- printenv {var}"), name)

    def test_windows_fit_the_servers(self) -> None:
        omlx = ROOT / "dot" / "omlx" / ".omlx"
        cap = json.loads((omlx / "settings.json.tpl").read_text())["sampling"]["max_context_window"]
        profiles = json.loads((omlx / "model_profiles.json").read_text())["profiles"]
        lab = profiles["Qwen4-35B-A3B-oQ3h-mtp"]["lab"]["settings"]["max_context_window"]
        bree = re.search(r"ctx-size = (\d+);", (ROOT / "nixos/hosts/pcs/bree/llm.nix").read_text())
        strata = re.search(r'"--max-context"\) as \$i \| \.\[\$i \+ 1\] = "(\d+)"', (ROOT / "bin/strata-setup.sh").read_text())
        self.assertLessEqual(self.window["Qwen4-35B-A3B-unsloth-MLX-4bit"], cap)
        self.assertLessEqual(self.window["Muse-Glimmer-1.5-30B-oQ4e"], cap)
        # Past these, citadel runs out of memory.
        caps = {"Qwen4-35B-A3B-oQ3h-mtp": 131072, "gemma-4-26b-a4b-it-4bit": 65536}
        for m in self.omlx["models"]:
            self.assertLessEqual(m["contextWindow"], caps[m["id"]], m["id"])
        self.assertLessEqual(self.window["Qwen4-35B-A3B-oQ3h-mtp:lab"], lab)
        self.assertLessEqual(self.window["qwen4-35b-a3b"], int(bree[1]))
        self.assertLessEqual(self.window["qwen3.8-flash-next-iq3_s"], int(strata[1]))


if __name__ == "__main__":
    unittest.main()
