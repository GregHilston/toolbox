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
WORK = "citadel"
# About 20k tokens; the Otari gate refuses them anyway.
WORK_ARGS = "--exclude-tools mcp__t3-code__*,mcp__t3_code__*"
HOMES = {"desktop": ".t3", "server": ".t3-server"}


def work_models(target, binary, providers, scope):
    """Pi's own shortlist on the work laptop, which never reaches the home lab."""
    if target != "desktop" or Path(binary).name != "pi":
        raise SystemExit(f"{WORK} takes only: desktop --binary pi")
    if set(providers) != {"omlx"}:
        raise SystemExit("Pi must offer only this laptop's oMLX. Deploy first.")
    otari = [m for m in scope if m.startswith("otari/")]
    if not otari:
        raise SystemExit("Missing otari in Pi. Deploy first.")
    return otari + [f"omlx/{m['id']}" for m in providers["omlx"]["models"]]


def configure(home, host, target, binary, apply):
    if host not in MACHINES | {WORK}:
        raise SystemExit(f"Pi for T3 is not configured on {host}")
    agent = home / ".pi/agent"
    providers = json.loads((agent / "models.json").read_text())["providers"]
    scope = json.loads((agent / "settings.json").read_text())["enabledModels"]
    favorites = work_models(target, binary, providers, scope) if host == WORK else []
    for name in () if host == WORK else MACHINES | {"litellm"}:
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
    # T3 lists all of Otari; favorites come first.
    if favorites:
        config.setdefault("launchArgs", WORK_ARGS)
        kept = settings.get("favorites") or []
        new = [{"provider": "pi", "model": m} for m in favorites]
        settings["favorites"] = kept + [f for f in new if f not in kept]
    print(f"{path} → Pi via {binary}")
    for model in favorites:
        print(f"  favorite: {model}")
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
