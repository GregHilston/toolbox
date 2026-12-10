import os
import subprocess
import tempfile
import unittest
from pathlib import Path

BIN = Path(__file__).resolve().parent.parent / "bin" / "interests.sh"
# Stands in for docker: `inspect` succeeds, `exec` prints the digest arguments one per line.
FAKE = '#!/bin/sh\n[ "$1" = inspect ] && exit 0\nshift 5\nfor a in "$@"; do echo "$a"; done\n'


class TestInterestsSh(unittest.TestCase):
    def run_sh(self, *args, **env):
        with tempfile.TemporaryDirectory() as d:
            fake = Path(d) / "docker"
            fake.write_text(FAKE)
            fake.chmod(0o755)
            e = {**os.environ, "PATH": f"{d}:{os.environ['PATH']}", **env}
            e.pop("INTERESTS_BY", None) if "INTERESTS_BY" not in env else None
            p = subprocess.run([str(BIN), *args], capture_output=True, text=True, env=e)
        return p.returncode, p.stdout.splitlines()

    def test_words_are_joined_with_spaces(self):
        rc, out = self.run_sh("add", "--kind", "search", "self", "hosted", "LLM")
        self.assertEqual(rc, 0)
        self.assertEqual(out[-2:], ["--", "self hosted LLM"])

    def test_interests_by_sets_who(self):
        _, out = self.run_sh("add", "gpu", INTERESTS_BY="claude")
        self.assertEqual(out[out.index("--by") + 1], "claude")

    def test_by_defaults_to_cli_and_an_explicit_flag_wins(self):
        _, out = self.run_sh("add", "gpu")
        self.assertEqual(out[out.index("--by") + 1], "cli")
        _, out = self.run_sh("add", "--by", "pi", "gpu", INTERESTS_BY="claude")
        self.assertEqual(out.count("--by"), 1)
        self.assertEqual(out[out.index("--by") + 1], "pi")

    def test_a_bare_add_is_refused(self):
        rc, _ = self.run_sh("add")
        self.assertEqual(rc, 2)


if __name__ == "__main__":
    unittest.main()
