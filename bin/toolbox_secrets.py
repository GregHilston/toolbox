"""Read one key from nixos/secrets/.env at call time, so no shell exports it.

A long-lived process's env is readable by any same-user process on macOS.
"""

import os
from pathlib import Path


def secret(name: str) -> str:
    """Env first, then the gitignored .env; '' when neither has it."""
    if value := os.environ.get(name):
        return value
    toolbox = Path(os.environ.get("TOOLBOX_HOME") or Path.home() / "Git/toolbox")
    try:
        lines = (toolbox / "nixos/secrets/.env").read_text().splitlines()
    except OSError:
        return ""
    for line in lines:
        key, sep, value = line.removeprefix("export ").partition("=")
        if sep and key.strip() == name:
            return value.strip().strip("'\"")
    return ""
