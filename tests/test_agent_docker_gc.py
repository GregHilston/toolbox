"""agent-docker-gc removes only old, stopped agent-* stacks."""

from __future__ import annotations

import json
import os
import subprocess
import tempfile
import unittest
from datetime import datetime, timedelta, timezone
from pathlib import Path

SCRIPT = Path(__file__).resolve().parent.parent / "nixos/hosts/pcs/bree/agent-docker-gc.sh"
LABEL = "com.docker.compose.project"
# Stub docker: state in $STATE (containers), calls logged to $LOG.
STUB = r"""#!/usr/bin/env python3
import json, os, sys
a = sys.argv[1:]
open(os.environ["LOG"], "a").write(" ".join(a) + "\n")
state = json.load(open(os.environ["STATE"]))
cs = state["containers"]
if a[:1] == ["ps"]:
    statuses, labels, fmt = [], [], False
    for i, x in enumerate(a):
        if x == "--filter":
            k, _, v = a[i + 1].partition("=")
            (statuses if k == "status" else labels).append(v)
        if x == "--format":
            fmt = True
    for c in cs:
        if statuses and c["status"] not in statuses:
            continue
        if "-a" not in a and "-aq" not in a and c["status"] != "running":
            continue
        if any(v != "" and "=" in v and v.split("=", 1)[1] != c["project"] for v in labels):
            continue
        print(c["project"] if fmt else c["id"])
elif a[0] == "inspect":
    print(next(c["finished"] for c in cs if c["id"] == a[-1]))
elif a[0] == "rm":
    state["containers"] = [c for c in cs if c["id"] != a[1]]
    json.dump(state, open(os.environ["STATE"], "w"))
elif a[:2] in (["volume", "ls"], ["network", "ls"]):
    print(a[0] + "-" + a[-1].rsplit("=", 1)[1])
"""


def ago(days: float) -> str:
    return (datetime.now(timezone.utc) - timedelta(days=days)).strftime("%Y-%m-%dT%H:%M:%S.123Z")


GNU_DATE = subprocess.run(["date", "-d", "now"], capture_output=True).returncode == 0


@unittest.skipUnless(GNU_DATE, "needs GNU date; the script runs only on bree")
class AgentDockerGc(unittest.TestCase):
    def run_gc(self, containers: list[dict]) -> tuple[str, str]:
        with tempfile.TemporaryDirectory() as d:
            d = Path(d)
            stub = d / "docker"
            stub.write_text(STUB)
            stub.chmod(0o755)
            (d / "state").write_text(json.dumps({"containers": containers}))
            env = {**os.environ, "DOCKER": str(stub), "STATE": str(d / "state"), "LOG": str(d / "log")}
            # writeShellApplication runs the script under these flags.
            out = subprocess.run(
                ["bash", "-euo", "pipefail", str(SCRIPT)], env=env, capture_output=True, text=True, check=True
            )
            log = (d / "log").read_text() if (d / "log").exists() else ""
            return out.stdout, log

    def test_removes_only_old_stopped_agent_stacks(self) -> None:
        out, log = self.run_gc([
            {"id": "a1", "project": "agent-x", "status": "exited", "finished": ago(5)},
            {"id": "b2", "project": "other", "status": "exited", "finished": ago(5)},
            {"id": "c3", "project": "agent-y", "status": "exited", "finished": ago(1)},
            {"id": "d4", "project": "agent-z", "status": "exited", "finished": ago(5)},
            {"id": "d5", "project": "agent-z", "status": "exited", "finished": ago(1)},
        ])
        self.assertIn("rm a1", log)
        self.assertIn("rm d4", log)
        for kept in ("rm b2", "rm c3", "rm d5", "prune"):
            self.assertNotIn(kept, log)
        self.assertIn("volume rm volume-agent-x", log)
        self.assertIn("network rm network-agent-x", log)
        self.assertNotIn("volume rm volume-agent-z", log)
        self.assertIn("removed stack agent-x", out)
        self.assertNotIn("removed stack agent-z", out)

    def test_live_stack_keeps_exited_container(self) -> None:
        _, log = self.run_gc([
            {"id": "i1", "project": "agent-live", "status": "exited", "finished": ago(9)},
            {"id": "r1", "project": "agent-live", "status": "running", "finished": ""},
        ])
        self.assertNotIn("rm i1", log)


if __name__ == "__main__":
    unittest.main()
