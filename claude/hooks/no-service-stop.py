#!/usr/bin/env python3
"""PreToolUse hook: an agent's Bash command may not stop OrbStack, Docker or oMLX.

On 2026-12-10 a review subagent stopped OrbStack on moria mid-deploy; on dungeon the
same command stops every home-lab service. Reads the command the way a shell splits
it (see shell_words.py), so a quoted "orb stop" in a commit message passes, and looks
through `ssh <host> '...'`. `# allow-service-stop` in the command overrides it.
Exit 2 blocks the call and sends stderr to the model. See tests/test_no_service_stop.py.
"""

import json
import re
import sys
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent))
from shell_words import commands  # noqa: E402

OVERRIDE = "# allow-service-stop"
SERVICE = re.compile(r"orbstack|omlx|com\.docker|^docker$", re.I)
STOPS = {"stop", "quit", "restart", "shutdown", "kill"}
PROCESSES = {"omlx-server", "orbstack", "docker"}
ORB_VALUE_FLAGS = {"-m", "--machine", "-u", "--user", "-w", "--workdir"}
SUBSTITUTION = re.compile(r"\\?\$\(([^()]*)\)|`([^`]*)`")
RAW_STOP = re.compile(
    r"\borb(ctl)?\s+(stop|quit|restart|shutdown|kill)\b|kickstart.*omlx|bootout.*omlx", re.I
)
LAUNCHD_STOPS = {"bootout", "kickstart", "stop", "kill", "unload", "remove"}
SSH_VALUE_FLAGS = set("-b -c -D -E -e -F -I -i -J -L -l -m -O -o -p -Q -R -S -W -w".split())
TARGETS = {"orb", "orbctl", "osascript", "killall", "pkill", "launchctl", "brew", "ssh"}


def _stops(words):
    name, args = Path(words[0]).name, words[1:]
    if name in ("orb", "orbctl"):
        i = 0
        while i < len(args) and args[i].startswith("-"):
            i += 2 if args[i] in ORB_VALUE_FLAGS else 1
        rest = args[i:]
        # `orb stop <machine>` stops one machine, not OrbStack.
        return len(rest) == 1 and rest[0] in STOPS
    if name == "osascript":
        text = " ".join(args)
        return bool(re.search(r"\bquit\b", text, re.I) and re.search(r"orbstack|docker", text, re.I))
    if name in ("killall", "pkill"):
        return any(a.lower() in PROCESSES for a in args if not a.startswith("-"))
    if name == "launchctl":
        return bool(LAUNCHD_STOPS & set(args)) and any(SERVICE.search(a) for a in args)
    if name == "brew":
        return args[:1] == ["services"] and bool(STOPS & set(args[1:2]))
    return False


def refusal(command):
    """The part of `command` that stops a service, or None."""
    if OVERRIDE in command:
        return None
    # Parsing splits `$(...)` into separate commands, which hides `gui/$(id -u)/...`.
    for match in SUBSTITUTION.finditer(command):
        found = refusal(match.group(1) or match.group(2) or "")
        if found:
            return found
    simple, ok = commands(SUBSTITUTION.sub("SUBST", command), TARGETS)
    if not ok:
        raw = RAW_STOP.search(command)
        if raw:
            return raw.group(0)
    for words in simple:
        if Path(words[0]).name == "ssh":
            i, args = 0, words[1:]
            while i < len(args) and args[i].startswith("-"):
                i += 2 if args[i] in SSH_VALUE_FLAGS else 1
            i += 1
            if args[i : i + 1] == ["--"]:
                i += 1
            found = refusal(" ".join(args[i:]))
            if found:
                return found
        elif _stops(words):
            return " ".join(words)
    return None


def main():
    event = json.load(sys.stdin)
    found = refusal((event.get("tool_input") or {}).get("command") or "")
    if found:
        print(
            f"Blocked: `{found}` stops OrbStack, Docker or oMLX, which other work and "
            "the home lab's services depend on. Ask the user first. If they agreed, "
            f"re-run the command with `{OVERRIDE}` appended.",
            file=sys.stderr,
        )
        return 2
    return 0


if __name__ == "__main__":
    try:
        sys.exit(main())
    except (json.JSONDecodeError, AttributeError):
        sys.exit(0)
