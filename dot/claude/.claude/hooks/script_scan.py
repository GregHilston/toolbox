"""Shared by the Bash hooks: a command that runs a script is judged by the script.

Not covered: relative paths after `cd`, piped or stdin scripts, wrappers
(nohup, time), nested scripts, executable paths, python, files over 64KB.
"""
import os
import re
from pathlib import Path

CAP = 64 * 1024
RUNNERS = {"bash", "sh", "zsh", "dash"}
SOURCERS = {"source", "."}
HEREDOC_WRITE = re.compile(
    r"^([^\n]*?)<<-?\s*([\x27\"]?)(\w+)\2([^\n]*)\n(.*?)\n[ \t]*\3[ \t]*(?:\n|$)", re.S | re.M
)
TRAILING_COMMENT = re.compile(r"\s#(\s.*)?$")
_active = []


def _script_path(word, args):
    base = word.rsplit("/", 1)[-1]
    if base in RUNNERS:
        if any(a.startswith("-") and "c" in a and not a.startswith("--") for a in args):
            return None
        rest = iter(args)
        for a in rest:
            if a in ("-o", "-O"):
                next(rest, None)
            elif not a.startswith("-"):
                return a
        return None
    if base in SOURCERS:
        return args[0] if args else None
    return None


def script_refusal(word, args, check, cwd=None):
    """`check` run over the script this command executes, or None."""
    path = _script_path(word, args)
    if not path:
        return None
    path = (Path(cwd) if cwd else Path.cwd()) / os.path.expanduser(path)
    try:
        real = path.resolve()
        if not real.is_file() or _active:
            return None
        with real.open("rb") as f:
            data = f.read(CAP)
    except OSError:
        return None
    if b"\0" in data:
        return None
    lines = data.decode(errors="replace").splitlines()
    # An apostrophe in a comment would break the parser.
    code = "\n".join(TRAILING_COMMENT.sub("", line) for line in lines if not line.lstrip().startswith("#"))
    _active.append(real)
    try:
        return check(code)
    finally:
        _active.pop()


def heredoc_script_refusal(command, check):
    """`check` over a heredoc body written to a file this same command runs."""
    for match in HEREDOC_WRITE.finditer(command):
        target = re.search(r">\s*[\x27\"]?([^\s\x27\"<>;&|]+)", match.group(1) + match.group(4))
        if not target:
            continue
        path = re.escape(target.group(1))
        if re.search(rf"(?:\b(?:bash|sh|zsh|dash|source)|\s\.)\s+(?:-\S+\s+)*[\x27\"]?{path}\b", command):
            found = check(match.group(5))
            if found:
                return found
    return None
