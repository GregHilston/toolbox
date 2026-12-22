#!/usr/bin/env python3
"""Enable native Pi in one stopped T3 Code installation."""

import argparse
import json
import os
import shutil
import socket
import tempfile
from pathlib import Path

MACHINES = {"bree", "moria", "dungeon"}
HOMES = {"desktop": ".t3", "server": ".t3-server"}


def configure(home, host, target, binary, apply):
    if host not in MACHINES:
        raise SystemExit(f"Pi for T3 is not configured on {host}")
    agent = home / ".pi/agent"
    providers = json.loads((agent / "models.json").read_text())["providers"]
    scope = json.loads((agent / "settings.json").read_text())["enabledModels"]
    for name in MACHINES | {"litellm"}:
        models = providers.get(name, {}).get("models", [])
        if not any(f"{name}/{m['id']}" in scope for m in models):
            raise SystemExit(f"Missing {name} in Pi. Deploy the machine profile first.")

    path = home / HOMES[target] / "userdata/settings.json"
    original = path.read_bytes() if path.exists() else b"{}"
    settings = json.loads(original)
    pi = settings.setdefault("providerInstances", {}).setdefault("pi", {"driver": "pi"})
    if pi["driver"] != "pi":
        raise SystemExit("Another driver owns the pi instance")
    pi["enabled"] = True
    config = pi.setdefault("config", {})
    config.pop("enabled", None)
    config["binaryPath"] = str(binary)
    print(f"{path} → Pi via {binary}")
    if not apply or settings == json.loads(original):
        return

    path.parent.mkdir(mode=0o700, parents=True, exist_ok=True)
    with tempfile.NamedTemporaryFile(dir=path.parent, delete=False, mode="w") as tmp:
        json.dump(settings, tmp, indent=2)
        tmp.write("\n")
    os.replace(tmp.name, path)


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("target", choices=HOMES)
    parser.add_argument("--binary", required=True, choices=["pi", "pi-with-secrets"],
                        help="pi-with-secrets also passes LiteLLM and DeepSeek credentials")
    parser.add_argument("--apply", action="store_true", help="write settings after stopping T3")
    args = parser.parse_args()
    binary = (Path(__file__).resolve().with_name("pi-with-secrets")
              if args.binary == "pi-with-secrets" else shutil.which("pi"))
    if not binary or not os.access(binary, os.X_OK):
        parser.error(f"Cannot execute {args.binary}")
    try:
        configure(Path.home(), socket.gethostname().split(".")[0], args.target, binary, args.apply)
    except (OSError, ValueError, KeyError) as error:
        parser.error(str(error))


if __name__ == "__main__":
    main()
