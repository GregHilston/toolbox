"""Shared Jira auth and HTTP for jira-rank.py and jira-forecast.py.

Auth: JIRA_EMAIL and JIRA_API_TOKEN from the environment, else resolved at run
time with `op read` from JIRA_EMAIL_REF and JIRA_API_TOKEN_REF. Those refs live
in the env or nixos/secrets/work.env (`just secrets`), written without the
op:// prefix because `op inject` resolves bare refs too. The token never touches
disk, and 1Password's Touch ID prompt gates every run. Scoped API tokens only
work through the api.atlassian.com gateway, the default base URL here. For a
classic token set JIRA_BASE_URL=https://mozilla-hub.atlassian.net.
"""

from __future__ import annotations

import base64
import functools
import json
import os
import re
import subprocess
import sys
import urllib.error
import urllib.request
from collections.abc import Callable
from pathlib import Path

CLOUD_ID = "d8febd08-c6e9-4c03-9c13-db37c2369ce5"  # mozilla-hub.atlassian.net
DEFAULT_BASE_URL = f"https://api.atlassian.com/ex/jira/{CLOUD_ID}"
TIMEOUT_S = 30
SECRETS = ("JIRA_EMAIL", "JIRA_API_TOKEN")


class JiraError(Exception):
    """A failed Jira call, with method, path and status."""


def work_env_path() -> Path:
    """Locate the `just secrets` work file."""
    toolbox = Path(os.environ.get("TOOLBOX_HOME", Path.home() / "Git" / "toolbox"))
    return toolbox / "nixos" / "secrets" / "work.env"


def work_env_value(name: str) -> str | None:
    """Read one plain value from work.env."""
    try:
        lines = work_env_path().read_text().splitlines()
    except OSError:
        return None
    for line in lines:
        if m := re.fullmatch(rf"(?:export )?{name}=(['\"]?)(.+)\1", line.strip()):
            return m.group(2)
    return None


def op_read(ref: str) -> str | None:
    """Resolve a 1Password ref; None on failure."""
    try:
        out = subprocess.run(["op", "read", ref], capture_output=True, text=True,
                             check=True, timeout=120, env={**os.environ, "OP_CACHE": "false"})
    except (OSError, subprocess.SubprocessError) as e:
        print(f"op read failed for {ref}: {e}", file=sys.stderr)
        return None
    return out.stdout.strip() or None


def as_op_ref(ref: str) -> str:
    """Add the op:// prefix if missing."""
    return ref if ref.startswith("op://") else f"op://{ref}"


@functools.cache
def secret(name: str) -> str | None:
    """Get a value from env, else its 1Password ref."""
    if value := os.environ.get(name):
        return value
    ref = os.environ.get(f"{name}_REF") or work_env_value(f"{name}_REF")
    return op_read(as_op_ref(ref)) if ref else None


def missing_secrets() -> list[str]:
    """Names of auth secrets that resolve to nothing."""
    return [name for name in SECRETS if not secret(name)]


def auth_header() -> str:
    """Build the basic auth header from secrets."""
    creds = f"{secret('JIRA_EMAIL')}:{secret('JIRA_API_TOKEN')}".encode()
    return "Basic " + base64.b64encode(creds).decode()


def request(method: str, path: str, body: dict | None = None,
            hint: Callable[[int, str], str] = lambda status, path: "") -> tuple[int, dict]:
    """Send a Jira request, return status and JSON body.

    `hint` adds a likely cause to the error for a status and path.
    Raises JiraError on HTTP or network failure.
    """
    headers = {"Authorization": auth_header(), "Accept": "application/json"}
    data = None
    if body is not None:
        data = json.dumps(body).encode()
        headers["Content-Type"] = "application/json"
    req = urllib.request.Request(os.environ.get("JIRA_BASE_URL", DEFAULT_BASE_URL) + path,
                                 data=data, method=method, headers=headers)
    try:
        with urllib.request.urlopen(req, timeout=TIMEOUT_S) as resp:
            raw = resp.read()
            return resp.status, json.loads(raw) if raw else {}
    except urllib.error.HTTPError as e:
        detail = e.read().decode(errors="replace")[:300]
        raise JiraError(f"{method} {path} {e.code}{hint(e.code, path)}: {detail}") from e
    except urllib.error.URLError as e:
        raise JiraError(f"{method} {path} unreachable: {e.reason}") from e
