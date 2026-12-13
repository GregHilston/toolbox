"""agent-docker-gc removes only old, stopped agent-* stacks."""

from __future__ import annotations

import os
import subprocess
import tempfile
import unittest
from datetime import datetime, timedelta, timezone
from pathlib import Path

SCRIPT = Path(__file__).resolve().parent.parent / "nixos/hosts/pcs/bree/agent-docker-gc.sh"
STUB = """#!/usr/bin/env bash
echo "$*" >> "$LOG"
last=${*: -1}
case "$1 $2" in
  "ps -a") cat "$DIR/ps" ;;
  "ps -aq") grep -q "project=$(echo "$*" | sed 's/.*project=//')\\$" "$DIR/left" 2>/dev/null && echo left ;;
  inspect*) cat "$DIR/finished-$4" ;;
  "volume ls") echo "vol-${last##*=}" ;;
  "network ls") echo "net-${last##*=}" ;;
esac
"""


class AgentDockerGc(unittest.TestCase):
    def test_removes_only_old_stopped_agent_stacks(self) -> None:
        old = (datetime.now(timezone.utc) - timedelta(days=5)).strftime("%Y-%m-%dT%H:%M:%S.123Z")
        new = (datetime.now(timezone.utc) - timedelta(days=1)).strftime("%Y-%m-%dT%H:%M:%S.123Z")
        with tempfile.TemporaryDirectory() as d:
            d = Path(d)
            stub = d / "docker"
            stub.write_text(STUB)
            stub.chmod(0o755)
            (d / "ps").write_text("a1 agent-x\nb2 other\nc3 agent-y\nd4 agent-z\n")
            (d / "finished-a1").write_text(old)
            (d / "finished-c3").write_text(new)
            (d / "finished-d4").write_text(old)
            (d / "left").write_text("")
            log = d / "log"
            env = {**os.environ, "DOCKER": str(stub), "DIR": str(d), "LOG": str(log)}
            out = subprocess.run(["bash", str(SCRIPT)], env=env, capture_output=True, text=True, check=True)
            calls = log.read_text()
        self.assertIn("rm a1", calls)
        self.assertIn("rm d4", calls)
        self.assertNotIn("rm b2", calls)
        self.assertNotIn("rm c3", calls)
        self.assertNotIn("vol-other", calls)
        self.assertIn("volume rm vol-agent-x", calls)
        self.assertIn("network rm net-agent-z", calls)
        self.assertNotIn("prune", calls)
        self.assertIn("removed stack agent-x", out.stdout)


if __name__ == "__main__":
    unittest.main()
