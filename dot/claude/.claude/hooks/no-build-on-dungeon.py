#!/usr/bin/env python3
"""PreToolUse hook: on dungeon, an agent's Bash command may not build or test.

dungeon is the home lab and runs services that must not stall; moria builds. On
2026-11-06 a session that took itself for moria ran `just validate`, `nix build` and
`nix flake check` on dungeon all afternoon. A command sent to moria with `ssh` passes.

Reads the command the way a shell splits it, with no-delete.py's heredoc and
substitution handling, so a quoted "nix build" in a commit message or a heredoc
body passes and `bash -c 'nix build'` doesn't. The git hooks' own
`nix flake check` on push runs inside git, out of this hook's sight.
Exit 2 blocks the call and sends stderr to the model. See
tests/test_no_build_on_dungeon.py.
"""

import json
import re
import socket
import sys
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent))
from shell_words import SHELLS, WRAPPERS, name_of as _name, split_commands  # noqa: E402

HOST = "dungeon"
SELF = {HOST, "localhost", "127.0.0.1"}
BUILDERS = {"nix-build", "nix-shell", "nom", "nh", "nixos-rebuild", "darwin-rebuild"}
NIX_BUILDS = {"build", "develop"}
JUST_RECIPES = {"validate", "diff", "test", "deploy"}
COMMANDS = BUILDERS | WRAPPERS | SHELLS | {"nix", "just", "ssh"}
JUST_VALUE_FLAGS = {"-f", "--justfile", "-d", "--working-directory"}
SSH_VALUE_FLAGS = set("-b -c -D -E -e -F -I -i -J -L -l -m -O -o -p -Q -R -S -W -w".split())
BUILD_WORDS = re.compile(r"\b(nix (build|develop|flake check)|just (validate|diff|test|deploy))\b")


def _simple(words):
    """The build this one command runs, looking through wrappers."""
    while words and re.fullmatch(r"\w+=.*", words[0]):
        words = words[1:]
    if not words:
        return None
    name, args = _name(words[0]), words[1:]
    if name == "ssh":
        i = 0
        while i < len(args) and args[i].startswith("-"):
            i += 2 if args[i] in SSH_VALUE_FLAGS else 1
        if i < len(args) and args[i].split("@")[-1] in SELF:
            return refusal(" ".join(args[i + 1 :]))
        return None
    if name in WRAPPERS:
        for i, arg in enumerate(args):
            if _name(arg) in COMMANDS:
                return _simple(args[i:])
        return None
    if name in SHELLS:
        if name == "eval":
            return refusal(" ".join(args))
        for i, arg in enumerate(args):
            if arg.startswith("-") and "c" in arg and not arg.startswith("--"):
                return refusal(" ".join(a for a in args[i + 1 :] if a != "--"))
        return None
    if name in BUILDERS:
        return name
    plain, inner, i = [], [], 0
    while i < len(args):
        if name == "just" and args[i] in JUST_VALUE_FLAGS:
            i += 2
            continue
        if name == "nix" and args[i] in ("-c", "--command"):
            inner = args[i + 1 :]
            break
        if not args[i].startswith("-"):
            plain.append(args[i])
        i += 1
    if name == "nix" and plain:
        # A flag's value can precede the subcommand.
        for word in plain[:3]:
            if word in NIX_BUILDS:
                return f"nix {word}"
        if "flake" in plain[:2] and "check" in plain[:3]:
            return "nix flake check"
        if inner:
            return _simple(inner)
    if name == "just" and plain and plain[0] in JUST_RECIPES:
        return f"just {plain[0]}"
    return None


def refusal(command):
    """The build `command` would run, or None."""
    simple, ok = split_commands(command)
    for words in simple:
        found = _simple(words)
        if found:
            return found
    if not ok:
        # Unparsable: fail closed only on a build.
        found = BUILD_WORDS.search(command)
        return found.group(0) if found else None
    return None


def main():
    if socket.gethostname().split(".")[0].lower() != HOST:
        return 0
    event = json.load(sys.stdin)
    found = refusal((event.get("tool_input") or {}).get("command") or "")
    if found:
        print(
            f"Blocked: this is dungeon, and `{found}` builds or tests. dungeon runs the "
            "home lab's services; build on moria instead: `ssh moria '<command>'` against "
            "a fresh clone of the branch.",
            file=sys.stderr,
        )
        return 2
    return 0


if __name__ == "__main__":
    try:
        sys.exit(main())
    except (json.JSONDecodeError, AttributeError):
        sys.exit(0)
