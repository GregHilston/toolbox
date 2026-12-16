#!/usr/bin/env -S uv run
# /// script
# requires-python = ">=3.11"
# dependencies = []
# ///
"""Answer "is it a good moment to start a DeepSeek run" before spending anything.

Two things decide that, and both are invisible until the bill arrives:

**Balance.** A run that starts under-funded does not fail cleanly. It dies
mid-flight on a 402, and pi still emits `agent_settled`, so `pi-workers.py`
reports the worker `done` rather than `dead`. In the run that motivated this
script three workers were killed that way with their work uncommitted — about
$1.45 of real spend that produced nothing committable.

**Peak hours.** DeepSeek repriced on 2026-08-16 and bills peak at double.
Peak is 01:00-04:00 and 06:00-10:00 UTC, Monday-Friday; everything else,
weekends included, is off-peak. That is only 35 of 168 hours, so this is a trap
to avoid rather than a discount to chase - and the trap is that those windows
land on a US Eastern evening, which is exactly when someone kicks off an
overnight run. 01:00 UTC Monday is 21:00 Eastern on *Sunday*.

It also prints OpenCode Go's and ChatGPT Plus's quotas, which never change the exit code:
the gateway's `cloud` overflows by itself, from Go to Luna to DeepSeek.

Fleet switch: the file ~/.config/fleet/no-deepseek (override: $NO_DEEPSEEK_FILE) means
"no DeepSeek": `no_deepseek_refusal` gives the launchers a reason and they exit 76.
Other providers: `switched_off(name)` reads ~/.config/fleet/no-<name>.
Only `local-*` models are exempt.

Exit codes: 0 clear, 1 something wants a human's attention, 2 could not tell
(no key, network down). The launchers import `peak_refusal` and exit 75 at peak. 1 and 2 are deliberately different: "you are nearly out
of money" and "I could not reach the API" call for different reactions.
"""

from __future__ import annotations

import argparse
import datetime as dt
import json
import os
import re
import sys
from pathlib import Path
import urllib.error
import urllib.parse
import urllib.request

sys.path.insert(0, str(Path(__file__).resolve().parent))
from toolbox_secrets import secret  # noqa: E402

BALANCE_URL = "https://api.deepseek.com/user/balance"
# Undocumented; anomalyco/opencode#43983 names it.
GO_USAGE_URL = "https://opencode.ai/zen/go/v1/usage"
GATEWAY = os.environ.get("LITELLM_URL", "https://llm.grehg2.xyz")
PROMETHEUS_URL = os.environ.get("PROMETHEUS_URL", "http://dungeon:9090")

# (start_hour, end_hour) in UTC, Monday-Friday only. End is exclusive.
PEAK_WINDOWS_UTC = ((1, 4), (6, 10))

# Per 1M tokens, from api-docs.deepseek.com/quick_start/pricing/ as of
# 2026-10-14. deepseek-v4-flash is a legacy name now served by V4.1-Flash. pi 0.84.3's built-in catalog predates the 2026-08-16 repricing and
# under-reports by about 3x, so anything that wants a real number prices it here
# rather than reading pi's `cost` object. Keyed cache-hit / input-miss / output.
PRICES = {
    "deepseek-v4-pro": {"off": (0.022, 0.66, 1.98), "peak": (0.044, 1.32, 3.96)},
    "deepseek-flash": {"off": (0.003, 0.15, 0.60), "peak": (0.006, 0.30, 1.20)},
    "deepseek-v4-flash": {"off": (0.003, 0.15, 0.60), "peak": (0.006, 0.30, 1.20)},
    # ChatGPT Plus is a flat fee.
    "cloud-luna": {"off": (0, 0, 0), "peak": (0, 0, 0)},
}


def is_peak(when: dt.datetime) -> bool:
    """Is `when` (an aware datetime) inside a peak window?

    The UTC weekday is what counts, not the local one - which is the whole trap
    for a US caller, since a Sunday evening in Eastern is already Monday in UTC.
    """
    u = when.astimezone(dt.timezone.utc)
    if u.weekday() >= 5:  # Saturday, Sunday
        return False
    return any(start <= u.hour < end for start, end in PEAK_WINDOWS_UTC)


def turn_cost(model: str | None, usage: dict, when: dt.datetime) -> float:
    """What one pi turn cost, at the rate in force when it ran.

    `usage` is pi's per-message usage. Pass pi's `responseModel` first: the gateway
    names the alias that answered, so a `cloud` turn Luna served costs nothing. A
    model missing from PRICES, such as `cloud` itself, is priced as Flash.
    """
    rates = PRICES.get(model or "", PRICES["deepseek-flash"])
    hit, miss, output = rates["peak" if is_peak(when) else "off"]
    return (usage.get("cacheRead", 0) * hit + usage.get("input", 0) * miss
            + usage.get("output", 0) * output) / 1e6


def minutes_until_peak(when: dt.datetime) -> int | None:
    """Minutes until the next peak window opens, or None if none within a week.

    Returns 0 when already inside one. Walks forward in whole minutes rather
    than doing calendar arithmetic, because the windows are few and the search
    is bounded by a week - clarity is worth more here than cleverness.
    """
    if is_peak(when):
        return 0
    step = dt.timedelta(minutes=1)
    cursor = when.astimezone(dt.timezone.utc).replace(second=0, microsecond=0)
    for minute in range(1, 7 * 24 * 60 + 1):
        if is_peak(cursor + step * minute):
            return minute
    return None


EX_TEMPFAIL = 75  # "wait and retry", not a failure
EX_NO_DEEPSEEK = 76  # the fleet switch is on: do not retry
# Flat-fee, so peak costs nothing extra.
PEAK_EXEMPT = ("cloud-luna",)


def now() -> dt.datetime:
    return dt.datetime.now(dt.timezone.utc)


def next_off_peak(when: dt.datetime) -> dt.datetime:
    """When the current peak window ends; `when` itself if not at peak."""
    if not is_peak(when):
        return when
    cursor = when.astimezone(dt.timezone.utc).replace(second=0, microsecond=0)
    while is_peak(cursor):
        cursor += dt.timedelta(minutes=1)
    return cursor


def countdown(seconds: float) -> str:
    d, rest = divmod(max(int(seconds), 0), 86400)
    h, rest = divmod(rest, 3600)
    m, s = divmod(rest, 60)
    return f"{d}d {h}h {m}m {s}s"


def provider_switch_file(provider: str) -> Path:
    if not re.fullmatch(r"[a-z0-9-]+", provider):
        raise ValueError(f"bad provider name: {provider!r}")
    if provider == "deepseek" and os.environ.get("NO_DEEPSEEK_FILE"):
        return Path(os.environ["NO_DEEPSEEK_FILE"])
    return Path.home() / ".config" / "fleet" / f"no-{provider}"


def provider_refusal(provider: str, subject: str | None = None) -> str | None:
    """The refusal text while the provider's switch file exists, else None."""
    f = provider_switch_file(provider)
    try:
        reason = f.read_text().strip()
    except FileNotFoundError:
        return None
    except OSError:
        reason = ""
    return f"NO {provider.upper()}: refused ({subject or provider}) by {f}: {reason or 'no reason given'}"


def switched_off(provider: str) -> bool:
    return provider_refusal(provider) is not None


def no_deepseek_file() -> Path:
    return provider_switch_file("deepseek")


def no_deepseek_refusal(model: str | None = None) -> str | None:
    """The refusal text while the fleet switch file exists, else None."""
    alias = (model or "cloud").rsplit("/", 1)[-1]
    if alias.startswith("local-"):
        return None
    return provider_refusal("deepseek", model or "cloud")


def peak_refusal(model: str | None, when: dt.datetime, allow: bool) -> str | None:
    """The refusal text for a launch at peak, or None to go ahead.

    An unknown model is gated: it may well bill double.
    """
    alias = (model or "cloud").rsplit("/", 1)[-1]
    if allow or not is_peak(when) or alias.startswith("local-") or alias in PEAK_EXEMPT:
        return None
    end = next_off_peak(when)
    return (f"PEAK: refused ({model or 'cloud'}). Off-peak starts {end:%Y-%m-%dT%H:%M:%SZ}, "
            f"in {countdown((end - when).total_seconds())}. "
            "Rerun with --allow-peak to run at peak anyway.")


def fetch_balance(key: str, timeout: float = 10.0) -> tuple[float, str]:
    """Return (total_balance, currency). Raises on transport or shape trouble."""
    req = urllib.request.Request(
        BALANCE_URL, headers={"Authorization": f"Bearer {key}", "Accept": "application/json"}
    )
    with urllib.request.urlopen(req, timeout=timeout) as resp:
        payload = json.load(resp)
    infos = payload.get("balance_infos") or []
    if not infos:
        raise ValueError("no balance_infos in the response")
    info = infos[0]
    return float(info["total_balance"]), str(info.get("currency", "USD"))


def cap_from_budgets(payload: dict) -> tuple[float, float]:
    """(limit, spend) of the gateway's DeepSeek cap from a /provider/budgets body."""
    ds = payload["providers"]["deepseek"]
    return float(ds["budget_limit"]), float(ds["spend"])


def fetch_cap(timeout: float = 10.0) -> tuple[float, float]:
    """The gateway's DeepSeek cap. Raises on transport or shape trouble."""
    key = os.environ.get("LITELLM_API_KEY")
    if not key:  # pi's config already holds the gateway key
        models = json.loads((Path.home() / ".pi/agent/models.json").read_text())
        key = models["providers"]["litellm"]["apiKey"]
    req = urllib.request.Request(GATEWAY + "/provider/budgets", headers={"Authorization": f"Bearer {key}"})
    with urllib.request.urlopen(req, timeout=timeout) as resp:
        return cap_from_budgets(json.load(resp))


def fetch_go_usage(key: str, timeout: float = 10.0) -> dict:
    """Return Go's rolling, weekly and monthly windows. Raises on transport or shape trouble."""
    req = urllib.request.Request(
        GO_USAGE_URL,
        # Cloudflare answers 403 to urllib's default agent.
        headers={"Authorization": f"Bearer {key}", "Accept": "application/json", "User-Agent": "toolbox-preflight/1.0"},
    )
    with urllib.request.urlopen(req, timeout=timeout) as resp:
        return json.load(resp)["usage"]


def fetch_luna_usage(timeout: float = 10.0) -> dict[str, float]:
    """Luna's gauges as home-lab's gateway publishes them; the login lives there, not here."""
    query = "{__name__=~'homelab_chatgpt_usage_(up|percent)'}"
    url = PROMETHEUS_URL + "/api/v1/query?" + urllib.parse.urlencode({"query": query})
    with urllib.request.urlopen(url, timeout=timeout) as resp:
        result = json.load(resp)["data"]["result"]
    return {r["metric"].get("window", "up"): float(r["value"][1]) for r in result}


def luna_summary(gauges: dict[str, float]) -> str:
    """Each window's percent used, or why Luna cannot answer."""
    if not gauges:
        return "unknown - no gauges yet (the gateway publishes them after its first request)"
    if gauges.get("up") != 1:
        return "LOGIN LOST - cloud skips Luna; home-lab runbook llm-chatgpt-login"
    return ", ".join(f"{w} {gauges[w]:g}%" for w in ("5h", "weekly") if w in gauges)


def go_summary(usage: dict) -> str:
    """One line per window's percent used, naming any window that is not ok."""
    parts = []
    for name in ("rolling", "weekly", "monthly"):
        window = usage[name]
        status = window.get("status", "ok")
        parts.append(f"{name} {window['percent']:g}%" + ("" if status == "ok" else f" ({status})"))
    return ", ".join(parts)


def _eastern(when: dt.datetime) -> str:
    """Render `when` in US Eastern without depending on tzdata being present."""
    try:
        from zoneinfo import ZoneInfo

        return when.astimezone(ZoneInfo("America/New_York")).strftime("%a %H:%M %Z")
    except Exception:
        return "(Eastern unavailable: no tzdata)"


def evaluate(balance: float | None, when: dt.datetime, min_balance: float, warn_minutes: int,
             cap: tuple[float, float] | None = None):
    """Decide what to say. Pure, so the tests never touch the network or a clock."""
    peak_now = is_peak(when)
    until = minutes_until_peak(when)
    soon = not peak_now and until is not None and until <= warn_minutes

    problems: list[str] = []
    if balance is not None and balance < min_balance:
        problems.append(
            f"balance ${balance:.2f} is under the ${min_balance:.2f} floor - "
            "top up, or a worker will die mid-flight on a 402 with its work uncommitted"
        )
    if cap is not None and balance is not None and cap[0] - cap[1] < balance:
        problems.append(
            f"gateway cap leaves ${cap[0] - cap[1]:.2f} (${cap[1]:.2f} of ${cap[0]:.2f} spent) "
            f"but the balance is ${balance:.2f} - builders stop at the cap; "
            "raise CLOUD_BUDGET_USD (home-lab runbook llm-cloud-budget)"
        )
    if peak_now:
        problems.append(
            "it is PEAK now (01:00-04:00 / 06:00-10:00 UTC, Mon-Fri) - "
            "every token costs double; wait, or accept 2x"
        )
    elif soon:
        problems.append(
            f"peak opens in {until} min - a run started now crosses into it and "
            "the second half bills at double"
        )
    return {
        "balance": balance,
        "min_balance": min_balance,
        "utc": when.astimezone(dt.timezone.utc).strftime("%a %Y-%m-%d %H:%M UTC"),
        "eastern": _eastern(when),
        "cap": None if cap is None else {"limit": cap[0], "spend": cap[1]},
        "peak_now": peak_now,
        "minutes_until_peak": until,
        "peak_soon": soon,
        "problems": problems,
        "ok": not problems,
    }


def main() -> int:
    ap = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    ap.add_argument("--min-balance", type=float, default=2.0,
                    help="warn below this many USD (default: 2)")
    ap.add_argument("--warn-minutes", type=int, default=90,
                    help="warn if peak opens within this many minutes (default: 90)")
    ap.add_argument("--json", action="store_true", help="machine-readable output")
    ap.add_argument("--skip-balance", action="store_true",
                    help="check the clock only; makes no network call")
    ap.add_argument("--gate", metavar="MODEL",
                    help="only check the peak gate for MODEL: exit 75 with the refusal, else 0")
    args = ap.parse_args()
    if args.gate is not None:
        if refusal := peak_refusal(args.gate, now(), False):
            print(refusal, file=sys.stderr)
            return EX_TEMPFAIL
        return 0
    now_utc = now()
    balance: float | None = None
    currency = "USD"
    unreachable: str | None = None

    if not args.skip_balance:
        key = secret("DEEPSEEK_API_KEY")
        if not key:
            unreachable = ("DEEPSEEK_API_KEY is not in the env or nixos/secrets/.env; "
                           "run `just secrets` in ~/Git/toolbox/nixos")
        else:
            try:
                balance, currency = fetch_balance(key)
            except urllib.error.HTTPError as exc:
                unreachable = f"balance endpoint returned HTTP {exc.code}"
            except Exception as exc:  # noqa: BLE001 - any failure means "cannot tell"
                unreachable = f"could not reach the balance endpoint: {exc}"

    go: str | None = None
    if not args.skip_balance:
        go_key = secret("OPENCODE_API_KEY")
        if not go_key:
            go = "unknown - OPENCODE_API_KEY is not set"
        else:
            try:
                go = go_summary(fetch_go_usage(go_key))
            except Exception as exc:  # noqa: BLE001 - it never decides the verdict
                go = f"unknown - {exc}"

    luna: str | None = None
    if not args.skip_balance:
        try:
            luna = luna_summary(fetch_luna_usage())
        except Exception as exc:  # noqa: BLE001 - it never decides the verdict
            luna = f"unknown - {exc}"

    cap: tuple[float, float] | None = None
    cap_note: str | None = None
    if not args.skip_balance:
        try:
            cap = fetch_cap()
        except Exception as exc:  # noqa: BLE001 - it never blocks, only warns
            cap_note = f"unknown - {exc}"

    verdict = evaluate(balance, now_utc, args.min_balance, args.warn_minutes, cap)
    verdict["currency"] = currency
    verdict["unreachable"] = unreachable
    verdict["go"] = go
    verdict["luna"] = luna

    if args.json:
        print(json.dumps(verdict, indent=2))
    else:
        print(f"  when     {verdict['utc']}   /   {verdict['eastern']}")
        if verdict["peak_now"]:
            rate = "PEAK - 2x rates"
        elif verdict["minutes_until_peak"] is None:
            rate = "off-peak"
        else:
            rate = f"off-peak (peak opens in {verdict['minutes_until_peak']} min)"
        print(f"  rate     {rate}")
        if balance is None:
            print(f"  balance  unknown - {unreachable}")
        else:
            print(f"  balance  ${balance:.2f} {currency}   (floor ${args.min_balance:.2f})")
        if cap:
            print(f"  cap      ${cap[1]:.2f} of ${cap[0]:.2f} spent this window")
        elif cap_note:
            print(f"  cap      {cap_note}")
        if go:
            print(f"  go       {go}")
        if luna:
            print(f"  luna     {luna}")
        print()
        if verdict["problems"]:
            for p in verdict["problems"]:
                print(f"  ! {p}")
        else:
            print("  clear to orchestrate.")

    if unreachable and balance is None and not args.skip_balance:
        return 2
    return 0 if verdict["ok"] else 1


if __name__ == "__main__":
    sys.exit(main())
