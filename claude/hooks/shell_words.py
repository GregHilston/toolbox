"""Split a Bash command into its simple commands, for hooks that match a command.

Reads it the way a shell does: a heredoc body or a single-quoted string is not a
command, `$(...)` and backticks are. `commands` also looks through wrappers, `bash -c`
and `eval`. See tests/test_no_build_on_dungeon.py and tests/test_no_merge_unbuilt_bree.py.
"""

import re
import shlex

WRAPPERS = {
    "sudo", "env", "command", "builtin", "exec", "nohup", "time", "timeout", "nice",
    "caffeinate", "xargs", "watch",
}  # fmt: skip
SHELLS = {"bash", "sh", "zsh", "dash", "eval"}
SEPARATORS = set(";&|()\n")
HEREDOC = re.compile(r"<<-?\s*(['\"]?)([\w.-]+)\1([^\n]*)\n.*?\n[ \t]*\2[ \t]*(?:\n|$)", re.S)
SINGLE_QUOTED = re.compile(r"'[^']*'")
SUBSTITUTION = re.compile(r"\$\(([^()]*)\)|`([^`]*)`")


def name_of(word):
    return word.rsplit("/", 1)[-1]


def split_commands(command):
    """(simple commands as word lists, False if the shell syntax did not parse)."""
    # Commands can follow the delimiter.
    command = HEREDOC.sub(r"\3\n", command)
    found, ok = [], True
    for match in SUBSTITUTION.finditer(SINGLE_QUOTED.sub("''", command)):
        inner, inner_ok = split_commands(match.group(1) or match.group(2) or "")
        found += inner
        ok = ok and inner_ok
    lexer = shlex.shlex(command, posix=True, punctuation_chars=";&|()\n")
    lexer.commenters = ""
    lexer.whitespace = " \t\r"
    lexer.whitespace_split = True
    try:
        tokens = list(lexer)
    except ValueError:
        return found, False
    words = []
    for token in [*tokens, ";"]:
        if token and set(token) <= SEPARATORS:
            if words:
                found.append(words)
            words = []
        else:
            words.append(token)
    return found, ok


def commands(command, targets):
    """Like split_commands, unwrapping wrappers, `bash -c` and `eval` down to `targets`."""
    simple, ok = split_commands(command)
    found = []
    for words in simple:
        inner, inner_ok = _unwrap(words, targets)
        found += inner
        ok = ok and inner_ok
    return found, ok


def _unwrap(words, targets):
    while words and re.fullmatch(r"\w+=.*", words[0]):
        words = words[1:]
    if not words:
        return [], True
    name, args = name_of(words[0]), words[1:]
    if name in WRAPPERS:
        for i, arg in enumerate(args):
            if name_of(arg) in targets | WRAPPERS | SHELLS:
                return _unwrap(args[i:], targets)
        return [], True
    if name in SHELLS:
        if name == "eval":
            return commands(" ".join(args), targets)
        for i, arg in enumerate(args):
            if arg.startswith("-") and "c" in arg and not arg.startswith("--"):
                return commands(" ".join(a for a in args[i + 1 :] if a != "--"), targets)
        return [], True
    return [words], True
