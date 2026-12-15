#!/usr/bin/env python3
"""Restart Remote Control servers whose login died; alert if that fails."""

import os
import re
import socket
import subprocess
import sys
from datetime import datetime, timezone
from pathlib import Path

HOME = Path.home()
LIST = Path(os.environ.get("CLAUDE_RC_REPOS") or HOME / "Git/home-lab/claude-rc-repos")
LOGS = Path(os.environ["CLAUDE_RC_LOGS"])
STATE = HOME / ".local/state/claude-rc"
HOST = socket.gethostname().split(".")[0]
KEYCHAIN_ITEM = "Claude Code-credentials"
MAX_LOG = 5_000_000

# What dungeon logged when its login died.
STATUS = re.compile(rb"must be logged in|\(code 401\)|Ready|Connected|Reconnected")


def repos() -> list[str]:
    lines = (line.strip() for line in LIST.read_text().splitlines())
    return [line for line in lines if line and not line.startswith("#")]


def tail(path: Path, size: int = 65536) -> bytes:
    try:
        with path.open("rb") as f:
            f.seek(max(0, path.stat().st_size - size))
            return f.read()
    except OSError:
        return b""


def login_dead(text: bytes) -> bool:
    found = STATUS.findall(text)
    return bool(found) and found[-1] in (b"must be logged in", b"(code 401)")


def run(*cmd: str) -> str:
    return subprocess.run(cmd, capture_output=True, text=True).stdout


def server_pattern(repo: str) -> str:
    return re.escape(f"--name {HOST}/{repo} --spawn")


def restart(repo: str) -> None:
    # claude-rc-all.sh starts it again.
    run("pkill", "-f", server_pattern(repo))
    (LOGS / f"{repo}.log").open("wb").close()


def drop_stale_keychain_token() -> None:
    # SSH and launchd refresh different copies (claude-code#99314).
    found = re.search(r'"mdat"<timedate>=\S+\s+"(\d{14})Z', run("security", "find-generic-password", "-s", KEYCHAIN_ITEM))
    creds = HOME / ".claude/.credentials.json"
    if not found or not creds.exists():
        return
    keychain_time = datetime.strptime(found[1], "%Y%m%d%H%M%S").replace(tzinfo=timezone.utc).timestamp()
    if creds.stat().st_mtime > keychain_time:
        run("security", "delete-generic-password", "-s", KEYCHAIN_ITEM)


def alert(message: str) -> None:
    subprocess.run([str(HOME / "Git/toolbox/bin/pushover.py"), "-m", message], capture_output=True)


def check(repo: str) -> None:
    log = LOGS / f"{repo}.log"
    mark = STATE / f"{repo}.healing"
    text = tail(log)

    if not login_dead(text):
        mark.unlink(missing_ok=True)
        if log.exists() and log.stat().st_size > MAX_LOG:
            log.open("wb").close()
        return

    if not mark.exists():
        if sys.platform == "darwin":
            drop_stale_keychain_token()
        restart(repo)
        mark.write_text("restarted")
    elif mark.read_text() == "restarted":
        alert(f"Claude Remote Control on {HOST} can't log in for {repo}, even after a restart. Run `claude` there and /login.")
        mark.write_text("alerted")


def main() -> None:
    STATE.mkdir(parents=True, exist_ok=True)
    for repo in repos():
        check(repo)


if __name__ == "__main__":
    main()
