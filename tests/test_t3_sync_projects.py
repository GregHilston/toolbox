"""bin/t3-sync-projects.sh against three fake hosts, each its own $HOME."""

import os
import shutil
import sqlite3
import subprocess
import tempfile
import unittest
from pathlib import Path

SCRIPT = Path(__file__).resolve().parent.parent / "bin" / "t3-sync-projects.sh"

FAKES = {
    "hostname": "echo a",
    "ssh": 'while [ "$1" = -o ]; do shift 2; done\n'
    '[ -d "$HOSTS/$1" ] || exit 255\n'
    'HOME="$HOSTS/$1" exec bash -c "$2"',
    "t3": 'for d; do :; done\n'
    'sqlite3 "$HOME/.t3-server/userdata/statev2.sqlite" '
    "\"insert into projection_projects values('$d', null, null)\"",
}


@unittest.skipUnless(shutil.which("sqlite3"), "needs the sqlite3 command")
class T3SyncProjects(unittest.TestCase):
    def setUp(self):
        tmp = tempfile.TemporaryDirectory()
        self.addCleanup(tmp.cleanup)
        self.tmp = Path(tmp.name).resolve()
        fakes = self.tmp / "fakes"
        fakes.mkdir()
        for name, body in FAKES.items():
            (fakes / name).write_text(f"#!/usr/bin/env bash\n{body}\n")
            (fakes / name).chmod(0o755)
        self.env = {
            **os.environ,
            "PATH": f"{fakes}:{os.environ['PATH']}",
            "HOSTS": str(self.tmp / "hosts"),
            "HOME": str(self.tmp / "hosts" / "a"),
        }
        for host in "abc":
            (self.home(host) / "Git").mkdir(parents=True)
            (self.home(host) / ".t3-server/userdata").mkdir(parents=True)
            self.sql(host, "create table projection_projects(workspace_root, archived_at, deleted_at)")

    def home(self, host):
        return self.tmp / "hosts" / host

    def sql(self, host, query, *args):
        db = sqlite3.connect(self.home(host) / ".t3-server/userdata/statev2.sqlite")
        with db:
            rows = db.execute(query, args).fetchall()
        db.close()
        return rows

    def project(self, host, name, archived=None, origin=True):
        upstream = self.tmp / "upstream" / name
        subprocess.run(["git", "init", "-q", "--bare", upstream], check=True)
        path = self.home(host) / "Git" / name
        subprocess.run(["git", "init", "-q", path], check=True)
        if origin:
            subprocess.run(["git", "-C", path, "remote", "add", "origin", upstream], check=True)
        self.sql(host, "insert into projection_projects values(?, ?, null)", str(path), archived)

    def names(self, host):
        return sorted(Path(r[0]).name for r in self.sql(host, "select workspace_root from projection_projects"))

    def run_script(self, *hosts):
        return subprocess.run([SCRIPT, *hosts], env=self.env, capture_output=True, text=True)

    def test_every_host_ends_with_every_project(self):
        for host, name in zip("abc", ("one", "two", "three")):
            self.project(host, name)
        first = self.run_script("a", "b", "c")
        self.assertEqual(first.returncode, 0, first.stdout + first.stderr)
        for host in "abc":
            self.assertEqual(self.names(host), ["one", "three", "two"])
            self.assertTrue((self.home(host) / "Git/two/.git").is_dir())
        second = self.run_script("a", "b", "c")
        self.assertEqual(second.returncode, 0, second.stdout + second.stderr)
        self.assertNotIn("added", second.stdout)
        self.assertEqual(len(self.names("a")), 3)

    def test_archived_and_originless_projects_stay_put(self):
        self.project("a", "old", archived="2026-01-01")
        self.project("a", "local", origin=False)
        self.project("a", "kept")
        self.run_script("a", "b")
        self.assertEqual(self.names("b"), ["kept"])

    def test_origin_with_a_login_never_leaves_its_host(self):
        self.project("a", "private")
        url = "https://user:hunter2@example.com/private.git"
        subprocess.run(["git", "-C", self.home("a") / "Git/private", "remote", "set-url", "origin", url], check=True)
        result = self.run_script("a", "b")
        self.assertEqual(self.names("b"), [])
        self.assertNotIn("hunter2", result.stdout + result.stderr)

    def test_failed_clone_does_not_stop_the_next(self):
        self.project("a", "broken")
        self.project("a", "fine")
        shutil.rmtree(self.tmp / "upstream/broken")
        self.assertEqual(self.run_script("a", "b").returncode, 1)
        self.assertEqual(self.names("b"), ["fine"])

    def test_unreachable_host_fails_but_the_rest_sync(self):
        self.project("a", "one")
        result = self.run_script("a", "gone", "b")
        self.assertEqual(result.returncode, 1)
        self.assertEqual(self.names("b"), ["one"])


if __name__ == "__main__":
    unittest.main()
