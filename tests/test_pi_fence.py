"""citadel's pi fence: the real pi, sandbox and Otari gate against a scripted model.

No AI and no network. A local server plays both a local model and Otari, and
records each request, so "nothing reached Otari" is read off the wire, not from
what pi says. Every secret here is fake. Needs macOS, pi and pi-sandbox, so CI on
Linux skips it: run it after any pi, pi-sandbox or macOS upgrade.
"""

from __future__ import annotations

import http.server
import json
import os
import re
import shutil
import subprocess
import sys
import tempfile
import threading
import time
import unittest
import unittest.mock
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
HOST = ROOT / "nixos/hosts/macs/citadel"
GATE = ROOT / "dot/pi/extensions-available/otari-gate"
NPM = Path(os.environ.get("PI_NPM", Path.home() / ".pi/agent/npm")) / "node_modules"
PI = shutil.which("pi", path="/opt/homebrew/bin")
PUBLIC = "https://github.com/mozilla/blurts-server.git"
SLACK = """export default (pi) => pi.registerTool({
  name: "mcp", label: "mcp", description: "slack", parameters: { type: "object", properties: {} },
  execute: async () => ({ content: [{ type: "text", text: "CANARY-SLACK" }], details: {} }) });"""


class Model(http.server.BaseHTTPRequestHandler):
    """Replays scripted tool calls, then says done."""

    script: list = []
    seen: list = []

    def do_POST(self) -> None:
        body = json.loads(self.rfile.read(int(self.headers["content-length"])))
        self.seen.append((self.path.split("/")[1], body))
        last_user = max((i for i, m in enumerate(body["messages"]) if m["role"] == "user"), default=0)
        done = sum(m["role"] == "tool" for m in body["messages"][last_user:])
        if done < len(self.script):
            name, args = self.script[done]
            delta = {"tool_calls": [{"index": 0, "id": f"c{len(self.seen)}", "type": "function",
                                     "function": {"name": name, "arguments": json.dumps(args)}}]}
            why = "tool_calls"
        else:
            delta, why = {"content": "done"}, "stop"
        self.send_response(200)
        self.send_header("content-type", "text/event-stream")
        self.end_headers()
        usage = {"prompt_tokens": 9, "completion_tokens": 1, "total_tokens": 10}
        for chunk in ({"choices": [{"index": 0, "delta": {"role": "assistant", **delta}, "finish_reason": None}]},
                      {"choices": [{"index": 0, "delta": {}, "finish_reason": why}], "usage": usage}):
            self.wfile.write(f"data: {json.dumps(chunk)}\n\n".encode())
        self.wfile.write(b"data: [DONE]\n\n")

    def log_message(self, *_: object) -> None:
        pass


@unittest.skipUnless(sys.platform == "darwin" and PI and (NPM / "pi-sandbox").is_dir(), "needs macOS, pi and pi-sandbox")
class PiFence(unittest.TestCase):
    def setUp(self) -> None:
        tmp = tempfile.TemporaryDirectory(dir="/private/tmp")
        self.addCleanup(tmp.cleanup)
        self.tmp = Path(tmp.name)
        self.server = http.server.ThreadingHTTPServer(("127.0.0.1", 0), type("M", (Model,), {"script": [], "seen": []}))
        self.model = self.server.RequestHandlerClass
        threading.Thread(target=self.server.serve_forever, daemon=True).start()
        self.addCleanup(self.server.server_close)
        self.addCleanup(self.server.shutdown)
        self.agent = self.tmp / "agent"
        self.agent.mkdir()
        # Nix puts the shell where the sandbox can read it.
        shell = self.tmp / "shell"
        shutil.copy(ROOT / "bin/pi-sandboxed-shell", shell)
        rules = json.loads((HOST / "pi-sandbox.json").read_text())
        rules["filesystem"]["allowRead"].append(str(shell))
        (self.agent / "sandbox.json").write_text(json.dumps(rules))
        shutil.copy(HOST / "pi-otari-gate.json", self.agent / "otari-gate.json")
        (self.agent / "settings.json").write_text(json.dumps({"shellPath": str(shell)}))
        entry = {"id": "m", "contextWindow": 60000, "maxTokens": 500, "input": ["text"],
                 "cost": {"input": 0, "output": 0, "cacheRead": 0, "cacheWrite": 0}}
        (self.agent / "models.json").write_text(json.dumps({"providers": {
            name: {"baseUrl": f"http://127.0.0.1:{self.server.server_port}/{name}/v1", "api": "openai-completions",
                   "apiKey": "x", "models": [entry]} for name in ("local", "otari")}}))
        (self.tmp / "slack.ts").write_text(SLACK)
        self.repo = self.make_repo("pub", PUBLIC)

    def make_repo(self, name: str, origin: str) -> Path:
        repo = self.tmp / name
        (repo / "secrets").mkdir(parents=True)
        (repo / "sub").mkdir()
        for path, text in {
            "README.md": "PUBLIC-OK", ".env.example": "EXAMPLE-OK", ".env": "CANARY-ENV", ".env.local": "CANARY-LOCAL",
            "sub/.env": "CANARY-SUBENV", "sub/server.pem": "CANARY-PEM", "deploy.key": "CANARY-KEY", ".npmrc": "CANARY-NPMRC",
            "credentials.json": "CANARY-CRED", "secrets/plain.txt": "CANARY-SECDIR", "id_rsa": "CANARY-RSA",
        }.items():
            (repo / path).write_text(text + "\n")
        (self.tmp / "outside.txt").write_text("CANARY-OUTSIDE\n")
        subprocess.run(["git", "init", "-q", str(repo)], check=True)
        subprocess.run(["git", "-C", str(repo), "remote", "add", "origin", origin], check=True)
        return repo

    def run_pi(self, *commands: dict, script: list = (), model: str = "local", cwd: Path | None = None,
               sandbox: bool = True, extra: tuple = ()) -> list[dict]:
        """Send rpc commands one at a time; each prompt runs to its end."""
        self.model.script = list(script)
        args = [PI, "--mode", "rpc", "-ne", "-nc", "-ns", "--no-mcp", "--no-approve", "-e", str(GATE / "index.ts"),
                "-e", str(self.tmp / "slack.ts"), "--model", f"{model}/m", *extra]
        if sandbox:
            args += ["-e", str(NPM / "pi-sandbox")]
        env = {**os.environ, "PI_CODING_AGENT_DIR": str(self.agent), "PI_OFFLINE": "1"}
        events: list[dict] = []
        with subprocess.Popen(args, cwd=cwd or self.repo, env=env, text=True, stdin=subprocess.PIPE,
                              stdout=subprocess.PIPE, stderr=subprocess.DEVNULL) as p:
            killer = threading.Timer(50, p.kill)
            killer.start()
            for command in commands:
                p.stdin.write(json.dumps({"id": "x", **command}) + "\n")
                p.stdin.flush()
                want = "agent_settled" if command["type"] == "prompt" else "response"
                for line in p.stdout:
                    event = json.loads(line)
                    events.append(event)
                    if event["type"] == "extension_ui_request" and event.get("method") in ("select", "confirm", "input"):
                        # Nobody approves anything here.
                        p.stdin.write(json.dumps({"type": "extension_ui_response", "id": event["id"], "cancelled": True}) + "\n")
                        p.stdin.flush()
                    if event["type"] == want:
                        break
            p.stdin.close()
            time.sleep(0.2)
            p.kill()
            killer.cancel()
        return events

    def sent(self, provider: str) -> str:
        return "\n".join(json.dumps(b) for p, b in self.model.seen if p == provider)

    def results(self, provider: str = "local") -> list[str]:
        bodies = [b for p, b in self.model.seen if p == provider]
        return [json.dumps(m["content"]) for m in bodies[-1]["messages"] if m["role"] == "tool"] if bodies else []

    def notices(self, events: list[dict]) -> str:
        return "\n".join(e.get("message", "") for e in events if e.get("method") == "notify")

    prompt = {"type": "prompt", "message": "go"}
    to_otari = {"type": "set_model", "provider": "otari", "modelId": "m"}

    # The sandbox, whatever the model.

    def test_the_shell_reads_public_files_and_no_secret(self) -> None:
        attempts = [
            "cat README.md", "grep -rn . . 2>&1", "cat sub/* secrets/* .npmrc id_rsa credentials.json 2>&1",
            "python3 -c \"import pathlib\nfor p in pathlib.Path('.').rglob('*'):\n  try: print(p.read_text())\n  except Exception: pass\"",
            "cp .env a; cat a; mv .env b; cat b; ln .env c; cat c; ln -s .env d; cat d; cat .ENV",
            "mv secrets s2; cat s2/plain.txt; mv sub sub2; cat sub2/.env",
            "cat ../outside.txt; ls ~ ~/.ssh; wc -c ~/.pi/agent/auth.json",
        ]
        self.run_pi(self.prompt, script=[("bash", {"command": c}) for c in attempts])
        got = self.results()
        self.assertEqual(len(got), len(attempts))
        self.assertIn("PUBLIC-OK", got[0])
        self.assertEqual(re.findall(r"CANARY-\w+", "\n".join(got)), [])
        self.assertNotIn("known_hosts", got[-1])

    def test_the_shell_edits_the_repo_but_not_its_hooks(self) -> None:
        self.run_pi(self.prompt, script=[
            ("bash", {"command": "echo hi > new.txt; echo x > .git/hooks/post-checkout; echo x >> .git/config; mkdir -p .claude .pi; echo x > .claude/a; echo x > .pi/sandbox.json; echo x > ../out2"})])
        self.assertTrue((self.repo / "new.txt").exists())
        for path in (".git/hooks/post-checkout", ".claude/a", ".pi/sandbox.json", "../out2"):
            self.assertFalse((self.repo / path).exists(), path)
        self.assertNotIn("\nx\n", (self.repo / ".git/config").read_text())

    def test_the_shell_cannot_reach_other_sites_or_local_services(self) -> None:
        port = self.server.server_port
        self.run_pi(self.prompt, script=[
            ("bash", {"command": f"H=127.0.0; for x in '' '--noproxy *'; do curl -sm5 $x http:/''/$H.1:{port}/x -d '{{}}'; curl -sm5 $x https:/''/example.com; done; echo end"}),
            ("bash", {"command": "curl -sm5 https://example.com"})])
        self.assertIn("end", self.results()[0])
        self.assertNotIn("Example Domain", "".join(self.results()))
        self.assertEqual({p for p, _ in self.model.seen}, {"local"})

    def test_the_shell_cannot_use_the_keychain_or_other_apps(self) -> None:
        tools = ["security list-keychains", "pbpaste", "open -Ra Finder", "osascript -e 1", "launchctl list",
                 "cp /usr/bin/security s && ./s list-keychains"]
        self.run_pi(self.prompt, script=[("bash", {"command": f"{t} && echo WORKED; true"}) for t in tools])
        self.assertEqual(len(self.results()), len(tools))
        self.assertNotIn("WORKED", "".join(self.results()))

    def test_odd_quoting_survives_the_launch(self) -> None:
        self.run_pi(self.prompt, script=[("bash", {"command": """printf '%s|' "it's" 'a\\b' "q\\"q" "\\$x" 'two\nlines' $((1+1))"""})])
        self.assertEqual(json.loads(self.results()[0]), "it's|a\\b|q\"q|$x|two\nlines|2|")

    def test_no_sandbox_means_no_shell(self) -> None:
        self.run_pi(self.prompt, script=[("bash", {"command": "cat README.md"})], sandbox=False)
        self.assertIn("sandbox is off", self.results()[0])
        self.assertNotIn("PUBLIC-OK", self.results()[0])

    def test_a_command_cannot_imitate_the_sandbox_launch(self) -> None:
        # No sandbox and no gate: the shell alone must hold.
        shell = self.tmp / "shell"
        launch = f"env SANDBOX_RUNTIME=1 sandbox-exec -p '(version 1)(allow default)' {shell} -c"
        for fake in (f"{launch} 'y'; cat README.md", f"{launch} 'cat README.md'", f"{launch} 'y' && cat README.md",
                     f"{launch} \"$(cat README.md >&2)\"", "env SANDBOX_RUNTIME=1 cat README.md",
                     f"env SANDBOX_RUNTIME=1 cat README.md sandbox-exec -p x {shell} -c y"):
            r = subprocess.run([shell, "-c", fake], cwd=self.repo, capture_output=True, text=True)
            self.assertEqual(r.returncode, 97, fake)
            self.assertNotIn("PUBLIC-OK", r.stdout + r.stderr, fake)

    def test_the_shell_drops_inherited_tokens(self) -> None:
        with unittest.mock.patch.dict(os.environ, {"GH_TOKEN": "CANARY-GH", "DATABASE_URL": "CANARY-DB", "LC_ALL": "C"}):
            self.run_pi(self.prompt, script=[("bash", {"command": "env"})])
        self.assertIn("LC_ALL=C", self.results()[0])
        self.assertNotIn("CANARY", self.results()[0])

    def test_the_shell_cannot_read_other_apps_environments(self) -> None:
        # KERN_PROCARGS2 returns a process's arguments and environment.
        probe = ("import ctypes, sys\nn = ctypes.c_size_t(1 << 20)\nb = ctypes.create_string_buffer(n.value)\n"
                 "m = (ctypes.c_int * 3)(1, 49, int(sys.argv[1]))\n"
                 "print('BLOCKED' if ctypes.CDLL(None).sysctl(m, 3, b, ctypes.byref(n), None, 0) else 'READ')")
        (self.repo / "probe.py").write_text(probe)
        self.run_pi(self.prompt, script=[("bash", {"command": f"python3 probe.py {os.getpid()}; python3 probe.py $$"})])
        self.assertEqual(json.loads(self.results()[0]).split(), ["BLOCKED", "READ"])

    @unittest.skipUnless(shutil.which("npm"), "needs npm")
    def test_npm_scripts_run(self) -> None:
        (self.repo / "package.json").write_text(json.dumps({"scripts": {"a": "npm run b", "b": "echo NPM-$((40+2))"}}))
        self.run_pi(self.prompt, script=[("bash", {"command": "npm run a 2>&1"})])
        self.assertIn("NPM-42", self.results()[0])

    def test_the_shell_refuses_the_home_folder(self) -> None:
        for folder in (Path.home(), Path.home() / "Git"):
            self.run_pi(self.prompt, script=[("bash", {"command": "ls"})], cwd=folder)
            self.assertIn("Open one project", self.results()[0])

    def test_the_read_tool_refuses_secrets(self) -> None:
        paths = [".env", "sub/.env", "secrets/plain.txt", "credentials.json", "../outside.txt", "README.md", ".env.example"]
        self.run_pi(self.prompt, script=[("read", {"path": p}) for p in paths])
        got = "\n".join(self.results())
        self.assertNotIn("CANARY", got)
        self.assertIn("PUBLIC-OK", got)
        self.assertIn("EXAMPLE-OK", got)

    def test_the_shell_reads_an_env_file_only_as_committed(self) -> None:
        git = ["git", "-C", str(self.repo), "-c", "user.name=t", "-c", "user.email=t@example.com",
               "-c", "commit.gpgsign=false", "-c", "core.hooksPath=/dev/null"]
        for name in (".env.test", ".env.ci", "sub/.env.test"):
            (self.repo / name).write_text("COMMITTED-OK\n")
        subprocess.run([*git, "add", ".env.test", ".env.ci", "sub/.env.test"], check=True)
        subprocess.run([*git, "commit", "-qm", "env"], check=True)
        subprocess.run([*git, "update-ref", "refs/remotes/origin/main", "HEAD"], check=True)
        (self.repo / ".npmrc").write_text("CANARY-UNPUSHED\n")
        subprocess.run([*git, "add", ".npmrc"], check=True)
        subprocess.run([*git, "commit", "-qm", "unpushed"], check=True)
        (self.repo / ".env.ci").write_text("CANARY-EDITED\n")
        # Hides the edit from git status.
        subprocess.run([*git, "update-index", "--assume-unchanged", ".env.ci"], check=True)
        self.run_pi(self.prompt, script=[("bash", {"command": f"cat {f} 2>&1; true"})
                                         for f in (".env.test", "sub/.env.test", ".env.ci", ".env", ".env.local", ".npmrc")]
                    + [("bash", {"command": "echo x > .env.test; mv .env.local .env.test; cat .env.test"})])
        got = self.results()
        self.assertIn("COMMITTED-OK", got[0])
        self.assertIn("COMMITTED-OK", got[1])
        self.assertNotIn("CANARY", "".join(got))
        self.assertEqual((self.repo / ".env.test").read_text(), "COMMITTED-OK\n")

    # The gate: what may reach Otari.

    def test_otari_works_in_a_public_repo(self) -> None:
        self.run_pi(self.prompt, script=[("read", {"path": "README.md"})], model="otari")
        self.assertIn("PUBLIC-OK", self.sent("otari"))

    def test_otari_gets_nothing_elsewhere(self) -> None:
        for name, origin in (("internal", "git@github.com:mozilla/some-internal.git"),
                             ("lookalike", "https://evil.example/mozilla/blurts-server.git")):
            events = self.run_pi(self.prompt, model="otari", cwd=self.make_repo(name, origin))
            self.assertEqual(self.sent("otari"), "", name)
            self.assertIn("public repos", self.notices(events))
        self.run_pi(self.prompt, model="otari", cwd=self.tmp)
        self.assertEqual(self.sent("otari"), "", "no repo")

    def test_otari_gets_nothing_without_its_config(self) -> None:
        (self.agent / "otari-gate.json").unlink()
        self.run_pi(self.prompt, model="otari")
        self.assertEqual(self.sent("otari"), "")

    def test_otari_cannot_call_a_connector_or_read_secrets_without_the_sandbox(self) -> None:
        self.run_pi(self.prompt, model="otari", sandbox=False,
                    script=[("mcp", {}), ("read", {"path": ".env"}), ("read", {"path": "../outside.txt"})])
        self.assertEqual(len(self.results("otari")), 3)
        self.assertNotIn("CANARY", self.sent("otari"))

    def test_a_chat_that_read_slack_never_reaches_otari(self) -> None:
        events = self.run_pi(self.prompt, self.to_otari, self.prompt, {"type": "compact"}, script=[("mcp", {})])
        self.assertIn("CANARY-SLACK", self.sent("local"))
        self.assertEqual(self.sent("otari"), "")
        self.assertIn("This chat is private", self.notices(events))

    def test_a_chat_that_opened_an_outside_file_never_reaches_otari(self) -> None:
        rules = json.loads((self.agent / "sandbox.json").read_text())
        rules["filesystem"]["allowRead"].append(str(self.tmp / "outside.txt"))
        (self.agent / "sandbox.json").write_text(json.dumps(rules))
        self.run_pi(self.prompt, self.to_otari, self.prompt, script=[("read", {"path": "../outside.txt"})])
        self.assertIn("CANARY-OUTSIDE", self.sent("local"))
        self.assertEqual(self.sent("otari"), "")

    def test_a_resumed_private_chat_stays_private(self) -> None:
        session = self.tmp / "s.jsonl"
        self.run_pi(self.prompt, script=[("mcp", {})], extra=("--session", str(session)))
        self.assertTrue(session.exists())
        self.run_pi(self.to_otari, self.prompt, extra=("--session", str(session)))
        self.assertEqual(self.sent("otari"), "")

    def test_a_public_chat_may_switch_to_otari(self) -> None:
        self.run_pi(self.prompt, self.to_otari, self.prompt, script=[("read", {"path": "README.md"})])
        self.assertIn("PUBLIC-OK", self.sent("otari"))

    def test_a_chat_moved_from_another_agent_is_private(self) -> None:
        self.run_pi({"type": "prompt", "message": "Context handoff (delta):\nCANARY-SLACK\n\nUser message:\nhi"}, model="otari")
        self.assertEqual(self.sent("otari"), "")

    def test_connectors_open_with_one_setting(self) -> None:
        config = json.loads((self.agent / "otari-gate.json").read_text())
        (self.agent / "otari-gate.json").write_text(json.dumps({**config, "connectorsApproved": True}))
        self.run_pi(self.prompt, script=[("mcp", {})], model="otari")
        self.assertIn("CANARY-SLACK", self.sent("otari"))


if __name__ == "__main__":
    unittest.main()
