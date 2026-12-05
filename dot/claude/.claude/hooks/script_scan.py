"""Shared by the Bash hooks: a command that runs a script is judged by the script."""
import os
import re
from pathlib import Path

CAP = 64 * 1024
RUNNERS = {"bash", "sh", "zsh", "dash"}
SOURCERS = {"source", "."}
HEREDOC_WRITE = re.compile(
    r"^([^\n]*?)<<-?\s*([\x27\"]?)(\w+)\2([^\n]*)\n(.*?)\n[ \t]*\3[ \t]*(?:\n|$)", re.S | re.M
)
_active = set()


def _script_path(word, args):
    base = word.rsplit("/", 1)[-1]
    if base in RUNNERS:
        if any(a.startswith("-") and "c" in a and not a.startswith("--") for a in args):
            return None
        return next((a for a in args if not a.startswith("-")), None)
    if base in SOURCERS:
        return args[0] if args else None
    return word if "/" in word else None


def script_refusal(word, args, check, cwd=None):
    """`check` run over the script this command executes, or None."""
    path = _script_path(word, args)
    if not path:
        return None
    path = Path(os.path.expanduser(path))
    path = (Path(cwd) if cwd else Path.cwd()) / path
    try:
        real = path.resolve()
        if not real.is_file() or real in _active:
            return None
        if "/" in word and word.rsplit("/", 1)[-1] not in RUNNERS | SOURCERS and not os.access(real, os.X_OK):
            return None
        data = real.read_bytes()[:CAP]
    except OSError:
        return None
    if b"\0" in data:
        return None
    _active.add(real)
    try:
        return check(data.decode(errors="replace"))
    finally:
        _active.discard(real)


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
