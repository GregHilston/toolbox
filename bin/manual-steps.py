#!/usr/bin/env python3
"""Ask every live Claude chat in Herdr what Greg must still do by hand, and write the note.

    manual-steps.py                # every live chat, on every connected machine
    manual-steps.py t1v moriats/t5 # only these terminals

Reaches chats through `hc`, so moria and dungeon chats count too. Each chat
writes its bullets to /tmp/manual-steps/<run>/<terminal>.md on its own host,
a fresh folder per run so no chat trusts an old answer; this
reads them back with `hc exec`. A chat that is working gets asked once it
stops, for up to 30 minutes. The note is overwritten, never committed: Greg
approves a vault note by committing it.
"""
from __future__ import annotations

import argparse
import json
import os
import socket
import subprocess
import sys
import time
from concurrent.futures import ThreadPoolExecutor
from datetime import datetime
from pathlib import Path

NOTE = Path.home() / "Git" / "notes" / "llm" / "manual-steps.md"
BUSY_LIMIT_S = 30 * 60
ANSWER_LIMIT_S = 15 * 60
ASK = (
    "Manual-steps sweep from Greg's collector session ({me}). Don't start or change any "
    "work. List every step Greg must still do himself for the work in this chat: his "
    "hands, sudo, phone, money, a GUI, a sign-in, or a decision only he can make. Leave "
    "out anything already done, and anything a GitHub ticket already captures. For each "
    "step write one imperative line with the host it runs on, what must be done first, "
    "and the exact command if there is one. Write them as Markdown bullets to {path} "
    "(just the bullets, no heading), or write the single word None there if nothing is "
    "left. Leave out /tmp/agent scratch and agent-* Docker stacks: they clean "
    "themselves. Then reply: written."
)


def hc(*args: str, check: bool = True) -> str:
    out = subprocess.run(["hc", *args], capture_output=True, text=True)
    if check and out.returncode != 0:
        raise RuntimeError(f"hc {args[0]} failed: {(out.stderr or out.stdout).strip()}")
    return out.stdout


def on(machine: str | None, script: str) -> str:
    where = ["--on", machine] if machine else []
    return hc("exec", *where, "--", "sh", "-c", script)


def machine_of(address: str) -> str | None:
    return address.split("/")[0] if "/" in address else None


def busy(address: str) -> bool:
    st = json.loads(hc("get", address, "--json"))["status"]
    # A background shell reads as working; its prompt is free.
    return st["state"] == "working" and not st.get("msg", "").endswith("still running")


def chats(only: list[str]) -> list[dict]:
    me = os.environ.get("HC_TERMINAL_ID")
    found = [
        t
        for t in json.loads(hc("ls", "--json"))["terminals"]
        if t.get("agent") == "claude-code" and t.get("turn", 0) > 0 and t["address"] != me
    ]
    return [t for t in found if t["address"] in only] if only else found


def hosts() -> dict[str | None, str]:
    named = {m["name"]: m["host"] for m in json.loads(hc("machine", "ls", "--json"))["machines"]}
    return {None: socket.gethostname().split(".")[0], **named}


def session(address: str) -> dict:
    """The Claude session under the terminal's shell, however deep (`just commander` wraps one)."""
    machine = machine_of(address)
    parent = dict(
        map(int, line.split()) for line in on(machine, "ps -A -o pid= -o ppid=").splitlines()
    )
    root = json.loads(hc("get", address, "--json"))["pid"]
    for name in on(machine, "ls ~/.claude/sessions").split():
        pid = int(name.split(".")[0]) if name.endswith(".json") else 0
        p = pid
        while p > 1 and p != root:
            p = parent.get(p, 0)
        if pid and p == root:
            return json.loads(on(machine, f"cat ~/.claude/sessions/{name}"))
    raise RuntimeError("no Claude session file under this terminal")


def ask(term: dict, run: str) -> dict:
    address = term["address"]
    path = f"/tmp/manual-steps/{run}/{address.split('/')[-1]}.md"
    chat = {"address": address, "where": term.get("where") or address}
    try:
        chat.update(session(address))
        deadline = time.monotonic() + BUSY_LIMIT_S
        while busy(address):
            if time.monotonic() > deadline:
                return chat | {"error": "still working after 30 minutes"}
            hc("wait", address, "--timeout", "120", check=False)
        on(machine_of(address), f"mkdir -p /tmp/manual-steps/{run}")
        me = os.environ.get("HC_TERMINAL_ID", "a collector")
        hc("send", "--wait", "--timeout", str(ANSWER_LIMIT_S), address, ASK.format(me=me, path=path))
        chat["steps"] = on(machine_of(address), f"cat {path}").strip()
    except (RuntimeError, KeyError, json.JSONDecodeError) as err:
        chat["error"] = str(err)
    return chat


def render(chats: list[dict], host_of: dict[str | None, str], now: datetime) -> str:
    lines = [
        "---",
        "topics: [manual-steps, herdr]",
        "---",
        "",
        "# Manual steps",
        "",
        f"Swept {now:%Y-%m-%d %H:%M} from {host_of[None]} by `manual-steps.py`. Steps a ticket "
        "already holds are left out: `/greg-queue` serves those.",
    ]
    quiet, failed = [], []
    for c in chats:
        host = host_of.get(machine_of(c["address"]), "?")
        title = c.get("name") or c["where"]
        if "error" in c:
            failed.append(f"- {title} ({host} `{c['address']}`): {c['error']}")
            continue
        if c["steps"].lower().rstrip(".") == "none":
            quiet.append(f"{title} ({host})")
            continue
        lines += [
            "",
            f"## {title}",
            "",
            f"{host}, terminal `{c['address']}`. Attach: `hc attach {c['address']}`. "
            "Resume after it closes:",
            "",
            "```bash",
            f"cd {c['cwd']} && claude --resume {c['sessionId']}",
            "```",
            "",
            c["steps"],
        ]
    if quiet:
        lines += ["", "## Nothing left", "", ", ".join(quiet)]
    if failed:
        lines += ["", "## Didn't answer", "", *failed]
    return "\n".join(lines) + "\n"


def main() -> int:
    p = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    p.add_argument("terminals", nargs="*", help="hc addresses to ask (default: every live chat)")
    args = p.parse_args()
    terms = chats(args.terminals)
    if not terms:
        print("no live Claude chats to ask", file=sys.stderr)
        return 1
    now = datetime.now()
    with ThreadPoolExecutor(len(terms)) as pool:
        answers = list(pool.map(lambda t: ask(t, f"{now:%Y%m%d-%H%M%S}"), terms))
    NOTE.write_text(render(answers, hosts(), now))
    for c in answers:
        print(f"{c['address']}: {c.get('error') or 'answered'}")
    print(f"wrote {NOTE}")
    return 0


if __name__ == "__main__":
    sys.exit(main())
