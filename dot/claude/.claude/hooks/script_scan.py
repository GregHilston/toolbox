"""Shared by the Bash hooks: a command that runs a script is judged by the script.

Not covered: executable-path runs (./f, /abs/f), variable or $(...) paths,
stdin scripts (`bash -s < f`, `cat f | bash`), python, a script's own
source/bash lines, `cd` across script lines, files over 64KB.
Each line is checked alone, so a delete-looking line in a multi-line string
is refused (accepted). A heredoc fed to a shell (`sh <<EOF`) isn't scanned.
"""
import os
import re
from pathlib import Path

CAP = 64 * 1024
RUNNERS = {"bash", "sh", "zsh", "dash"}
SOURCERS = {"source", "."}
HEREDOC = re.compile(r"<<-?\s*([\x27\"]?)(\w+)\1[^\n]*\n.*?\n[ \t]*\2[ \t]*(?:\n|$)", re.S)
HEREDOC_WRITE = re.compile(
    r"^([^\n]*?)<<-?\s*([\x27\"]?)(\w+)\2([^\n]*)\n(.*?)\n[ \t]*\3[ \t]*(?:\n|$)", re.S | re.M
)
# One level deep only.
_active = []


def _script_path(word, args):
    base = word.rsplit("/", 1)[-1]
    if base in RUNNERS:
        rest = iter(args)
        for a in rest:
            if a in ("-o", "-O", "+o", "+O", "--rcfile", "--init-file"):
                next(rest, None)
            elif a.startswith("+"):
                continue
            elif not a.startswith("-"):
                return a
            elif "c" in a and not a.startswith("--"):
                return None
        return None
    if base in SOURCERS:
        return args[0] if args else None
    return None


def _strip_comment(line):
    quote, ansi, escaped, i = None, False, False, 0
    while i < len(line):
        c = line[i]
        if c == "\\" and (quote != "'" or ansi):
            i += 2
            escaped = True
            continue
        if quote:
            quote = None if c == quote else quote
        elif c in "'\"":
            quote, ansi = c, c == "'" and line[i - 1 : i] == "$"
        elif c == "#" and not escaped and (i == 0 or line[i - 1] in " \t;&|("):
            return line[:i]
        escaped = False
        i += 1
    return line


def scan_text(text, check):
    """`check` over each line: one bad quote can't hide the rest."""
    text = HEREDOC.sub("\n", text).replace("\\\n", "")
    for line in text.splitlines():
        found = check(_strip_comment(line))
        if found:
            return found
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
    text = data.decode(errors="replace")
    _active.append(real)
    try:
        return scan_text(text, check)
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
            found = scan_text(match.group(5), check)
            if found:
                return found
    return None
