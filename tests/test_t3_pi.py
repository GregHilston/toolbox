import json
import runpy
import tempfile
import unittest
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
configure = runpy.run_path(str(ROOT / "bin/t3-pi.py"))["configure"]


class T3Pi(unittest.TestCase):
    def setUp(self):
        temp = tempfile.TemporaryDirectory()
        self.addCleanup(temp.cleanup)
        self.home = Path(temp.name)
        agent = self.home / ".pi/agent"
        agent.mkdir(parents=True)
        models = (ROOT / "dot/pi/.pi/agent/models.json.tpl").read_text()
        (agent / "models.json").write_text(models)
        self.scope = agent / "settings.json"
        enabled = [f"{name}/{m['id']}" for name, p in json.loads(models)["providers"].items()
                   for m in p["models"]]
        self.scope.write_text(json.dumps({"enabledModels": enabled}))
        self.server = self.home / ".t3-server/userdata/settings.json"
        self.desktop = self.home / ".t3/userdata/settings.json"

    def test_server_preserves_other_settings_and_repeated_run_is_inert(self):
        self.server.parent.mkdir(parents=True)
        self.server.write_text(json.dumps({
            "favorites": ["example"],
            "providerInstances": {"codex": {"driver": "codex"}, "pi": {
                "driver": "pi", "enabled": False, "config": {"enabled": False, "launchArgs": "--example"}
            }},
        }))
        configure(self.home, "bree", "server", "/bin/pi", True)
        data = json.loads(self.server.read_text())
        self.assertEqual(data["favorites"], ["example"])
        self.assertEqual(data["providerInstances"]["codex"], {"driver": "codex"})
        self.assertEqual(data["providerInstances"]["pi"], {
            "driver": "pi", "enabled": True,
            "config": {"binaryPath": "/bin/pi", "launchArgs": "--example"},
        })
        before = self.server.stat().st_ino
        configure(self.home, "bree", "server", "/bin/pi", True)
        self.assertEqual(self.server.stat().st_ino, before)
        self.assertFalse(self.desktop.exists())

    def test_preview_and_first_desktop_setup(self):
        binary = "/example/pi-with-secrets"
        configure(self.home, "moria", "desktop", binary, False)
        self.assertFalse(self.desktop.exists())
        configure(self.home, "moria", "desktop", binary, True)
        self.assertEqual(json.loads(self.desktop.read_text()), {
            "providerInstances": {"pi": {"driver": "pi", "enabled": True,
                                         "config": {"binaryPath": binary}}}})
        self.assertFalse(self.server.exists())

    def test_rejects_work_host_and_stale_profile(self):
        with self.assertRaises(SystemExit):
            configure(self.home, "citadel", "server", "/bin/pi", True)
        self.scope.write_text('{"enabledModels":["litellm/local-small"]}')
        with self.assertRaises(SystemExit):
            configure(self.home, "dungeon", "server", "/bin/pi", True)
        self.assertFalse(self.server.exists())
