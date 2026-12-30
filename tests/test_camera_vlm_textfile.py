"""camera-vlm-textfile.sh reports up and the held model, and goes to 0 when the server is down."""

from __future__ import annotations

import os
import subprocess
import tempfile
import unittest
from pathlib import Path

SCRIPT = Path(__file__).resolve().parent.parent / "bin" / "camera-vlm-textfile.sh"

MODELS = '{"object":"list","data":[{"id":"lfm3-vl-2b","object":"model"}]}'


def run(curl: str) -> tuple[int, str]:
    with tempfile.TemporaryDirectory() as tmp:
        stubs = Path(tmp, "stubs")
        stubs.mkdir()
        (stubs / "curl").write_text(f"#!/bin/sh\n{curl}\n")
        (stubs / "curl").chmod(0o755)
        out = Path(tmp, "out")
        env = {"PATH": f"{stubs}:{os.environ['PATH']}", "HOME": tmp, "NODE_EXPORTER_TEXTFILE_DIR": str(out)}
        rc = subprocess.run(["bash", str(SCRIPT)], env=env, capture_output=True).returncode
        prom = out / "camera_vlm.prom"
        leftovers = [p.name for p in out.iterdir() if p.name != "camera_vlm.prom"]
        return rc, (prom.read_text() if prom.exists() else "") + "".join(leftovers)


class TestCameraVlmTextfile(unittest.TestCase):
    def test_up_names_the_model(self):
        rc, prom = run(f"""case "$*" in *models*) echo '{MODELS}';; *) echo '{{"status":"ok"}}';; esac""")
        self.assertEqual(rc, 0)
        self.assertIn("camera_vlm_up 1", prom)
        self.assertIn('camera_vlm_model_info{model="lfm3-vl-2b"} 1', prom)

    def test_down_writes_zero_and_no_model(self):
        rc, prom = run("exit 7")
        self.assertEqual(rc, 0)
        self.assertIn("camera_vlm_up 0", prom)
        self.assertNotIn("camera_vlm_model_info", prom)
        self.assertNotIn(".prom.", prom, "a temp file was left behind")

    def test_a_failed_model_listing_keeps_up(self):
        rc, prom = run("""case "$*" in *models*) exit 22;; *) echo ok;; esac""")
        self.assertEqual(rc, 0)
        self.assertIn("camera_vlm_up 1", prom)
        self.assertNotIn("camera_vlm_model_info", prom)


if __name__ == "__main__":
    unittest.main()
