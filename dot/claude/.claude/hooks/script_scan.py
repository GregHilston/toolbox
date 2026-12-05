"""Shared by the Bash hooks: a command that runs a script is judged by the script.

Not covered: executable-path runs (./f, /abs/f), variable or $(...) paths,
stdin scripts (`bash -s < f`, `cat f | bash`), python, a script's own
source/bash lines, files over 64KB.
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
_active = []


def _script_path(word, args):
    base = word.rsplit("/", 1)[-1]
    if base in RUNNERS:
        rest = iter(args)
        for a in rest:
            if a in ("-o", "-O"):
                next(rest, None)
            elif not a.startswith("-"):
                return a
            elif "c" in a and not a.startswith("--"):
                return None
        return None
    if base in SOURCERS:
        return args[0] if args else None
    return None


def _strip_comments(text):
    """Drop comments the way a shell reads them; an apostrophe there breaks the parser."""
    out, quote, i = [], None, 0
    while i < len(text):
        c = text[i]
        if c == "\\" and quote != "'" and i + 1 < len(text):
            out.append(text[i : i + 2])
            i += 2
            continue
        if quote:
            quote = None if c == quote else quote
        elif c in "'\"":
            quote = c
        elif c == "#" and (not out or out[-1][-1] in " \t\n;&|("):
            while i < len(text) and text[i] != "\n":
                i += 1
            continue
        out.append(c)
        i += 1
    return "".join(out)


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
    code = _strip_comments(data.decode(errors="replace"))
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
