#!/usr/bin/env python3
"""Run a small hidden-test coding eval against OpenAI-compatible chat endpoints.

Pass@1 at temperature 0: one request per task, the code block of the reply is
written to a temp dir and checked by the task's hidden test under `timeout`
with the network denied (sandbox-exec on macOS, unshare -rn on Linux). Tasks
are synthetic (tasks.py); nothing private is sent. Latency is wall time per
request, so thinking tokens count; tok/s is completion tokens over that time.

  run.py --selftest
  run.py --target 'bree=http://bree:8080/v1|qwen4-35b-a3b' \\
         --target 'cloud=https://llm.example/v1|cloud|key' --key-file ~/k --out r.json
  run.py --summarize r.json

Target syntax is `label=base_url|model[|key]`; a trailing `|key` sends the
--key-file contents as a bearer token. Cost comes from LiteLLM's
`x-litellm-response-cost` header, else from --price label=in,out (USD per 1M tokens).
"""

from __future__ import annotations

import argparse
import json
import os
import re
import signal
import shutil
import statistics
import subprocess
import sys
import tempfile
import time
import http.client
import urllib.error
import urllib.request
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent))
from tasks import EXT, TASKS  # noqa: E402

SYSTEM = (
    "You are a careful programmer. Reply with exactly one fenced code block holding the complete "
    "contents of the requested file, and no other text."
)
STUBS = {"py": "", "bash": "true", "sql": "SELECT 1", "nix": "{ ... }: null"}
CHECK_TIMEOUT = 30


def extract_code(reply: str) -> str:
    """Longest fenced block, else the whole reply."""
    reply = re.sub(r"<think>.*?</think>", "", reply, flags=re.S)
    blocks = re.findall(r"```[^\n]*\n(.*?)```", reply, re.S)
    if not blocks:
        blocks = re.findall(r"```[^\n]*\n(.*)\Z", reply, re.S)  # unterminated fence
    return max(blocks, key=len) if blocks else reply


def sandbox_prefix() -> list[str] | None:
    """A working network-denying wrapper, probed because both can exist yet be refused."""
    cands = []
    if shutil.which("sandbox-exec"):
        cands.append(["sandbox-exec", "-p", "(version 1)(allow default)(deny network*)"])
    if shutil.which("unshare"):
        cands.append(["unshare", "-rn"])
    for c in cands:
        if subprocess.run([*c, "true"], capture_output=True).returncode == 0:
            return c
    return None


def confine(sandbox: list[str], d: str) -> list[str]:
    """On macOS also deny writes outside the temp dir."""
    if sandbox[0] != "sandbox-exec":
        return sandbox
    root = os.path.realpath(d)
    prof = f'(version 1)(allow default)(deny network*)(deny file-write* (require-not (require-any (subpath "{root}") (subpath "/dev"))))'
    return ["sandbox-exec", "-p", prof]


def has_nix() -> bool:
    return shutil.which("nix-instantiate") is not None


def check(task: dict, code: str, sandbox: list[str]) -> tuple[bool, str]:
    """Run the hidden test against `code`; return (passed, short reason)."""
    with tempfile.TemporaryDirectory(prefix="llm-eval-") as d:
        d_ = Path(d)
        (d_ / f"solution.{EXT[task['kind']]}").write_text(code)
        (d_ / "test_hidden.py").write_text(task["test"])
        # Model code gets no secrets: a bare env, HOME in the temp dir.
        env = {"PATH": os.environ.get("PATH", "/usr/bin:/bin"), "HOME": d, "LANG": "C.UTF-8"}
        proc = subprocess.Popen(
            [*confine(sandbox, d), sys.executable, "-B", "test_hidden.py"],
            cwd=d, env=env, stdout=subprocess.PIPE, stderr=subprocess.PIPE, text=True, start_new_session=True,
        )
        try:
            out, err = proc.communicate(timeout=CHECK_TIMEOUT)
        except subprocess.TimeoutExpired:
            os.killpg(proc.pid, signal.SIGKILL)
            proc.communicate()
            return False, "timeout"
        p = subprocess.CompletedProcess(proc.args, proc.returncode, out, err)
    if p.returncode == 0:
        return True, ""
    last = (p.stderr.strip().splitlines() or ["exit %d" % p.returncode])[-1]
    return False, last[:200]


def call(url: str, model: str, key: str | None, prompt: str, max_tokens: int, timeout: int) -> dict:
    body = json.dumps({
        "model": model,
        "messages": [{"role": "system", "content": SYSTEM}, {"role": "user", "content": prompt}],
        "temperature": 0,
        "max_tokens": max_tokens,
    }).encode()
    headers = {"content-type": "application/json"}
    if key:
        headers["authorization"] = f"Bearer {key}"
    req = urllib.request.Request(url.rstrip("/") + "/chat/completions", body, headers)
    t0 = time.monotonic()
    with urllib.request.urlopen(req, timeout=timeout) as r:
        data = json.load(r)
        cost = r.headers.get("x-litellm-response-cost")
    wall = time.monotonic() - t0
    msg = data["choices"][0]["message"]
    usage = data.get("usage") or {}
    return {
        "reply": msg.get("content") or "",
        "finish": data["choices"][0].get("finish_reason"),
        "wall_s": wall,
        "prompt_tokens": usage.get("prompt_tokens"),
        "completion_tokens": usage.get("completion_tokens"),
        "header_cost": float(cost) if cost else None,
    }


def parse_target(spec: str) -> dict:
    label, _, rest = spec.partition("=")
    parts = rest.split("|")
    if not label or len(parts) not in (2, 3) or (len(parts) == 3 and parts[2] != "key"):
        sys.exit(f"bad --target {spec!r}; want label=base_url|model[|key]")
    return {"label": label, "url": parts[0], "model": parts[1], "key": len(parts) == 3}


def run_target(t: dict, tasks: list[dict], key: str | None, args, sandbox: list[str]) -> list[dict]:
    results, streak = [], 0
    for task in tasks:
        res = {"target": t["label"], "task": task["id"], "kind": task["kind"]}
        for attempt in range(3):
            try:
                out = call(t["url"], t["model"], key if t["key"] else None, task["prompt"], args.max_tokens, args.timeout)
                streak = 0
                break
            except (urllib.error.URLError, http.client.HTTPException, TimeoutError, ConnectionError, KeyError, IndexError,
                    ValueError, json.JSONDecodeError) as e:
                out = {"error": f"{type(e).__name__}: {e}"[:200]}
                if isinstance(e, urllib.error.HTTPError) and e.code < 500 and e.code != 429:
                    break
                if attempt < 2:
                    time.sleep(2 * (attempt + 1))
        if "error" in out:
            streak += 1
            res.update(out, passed=False, reason="request error")
            results.append(res)
            print(f"[{t['label']}] {task['id']}: ERROR {out['error']}", file=sys.stderr)
            if streak >= 3:
                print(f"[{t['label']}] 3 tasks in a row failed to get a reply; stopping this target", file=sys.stderr)
                for rest in tasks[len(results):]:
                    results.append({"target": t["label"], "task": rest["id"], "kind": rest["kind"],
                                    "passed": False, "reason": "not run"})
                break
            continue
        ok, why = check(task, extract_code(out["reply"]), sandbox)
        if not out["reply"]:
            why = f"empty reply (finish={out['finish']})"
        res.update(out, passed=ok, reason=why)
        results.append(res)
        print(f"[{t['label']}] {task['id']}: {'pass' if ok else 'FAIL'} {out['wall_s']:.1f}s {why}", file=sys.stderr)
        if args.dump:
            Path(args.dump).mkdir(parents=True, exist_ok=True)
            (Path(args.dump) / f"{t['label']}-{task['id']}.txt").write_text(out["reply"])
    return results


def price_cost(res: dict, prices: dict) -> float | None:
    if res.get("header_cost") is not None:
        return res["header_cost"]
    p = prices.get(res["target"])
    if p and res.get("prompt_tokens") is not None:
        return (res["prompt_tokens"] * p[0] + (res.get("completion_tokens") or 0) * p[1]) / 1e6
    return None


def summarize(results: list[dict], prices: dict) -> str:
    rows = ["| Target | Pass | Pass % | Median latency s | Median tok/s | Mean out tokens | Cost USD |", "|---|---|---|---|---|---|---|"]
    for label in dict.fromkeys(r["target"] for r in results):
        rs = [r for r in results if r["target"] == label]
        ans = [r for r in rs if "wall_s" in r]
        npass = sum(r["passed"] for r in rs)
        lat = statistics.median(r["wall_s"] for r in ans) if ans else float("nan")
        tps = [r["completion_tokens"] / r["wall_s"] for r in ans if r.get("completion_tokens")]
        toks = [r["completion_tokens"] for r in ans if r.get("completion_tokens")]
        costs = [price_cost(r, prices) for r in ans]
        cost = "n/a" if not ans or any(c is None for c in costs) else f"{sum(costs):.4f}"
        rows.append(
            f"| {label} | {npass}/{len(rs)} | {100 * npass / len(rs):.0f} | {lat:.1f} | "
            f"{statistics.median(tps) if tps else float('nan'):.1f} | {statistics.mean(toks) if toks else float('nan'):.0f} | {cost} |"
        )
    return "\n".join(rows)


def selftest(tasks: list[dict], sandbox: list[str]) -> int:
    bad = 0
    for t in tasks:
        ok, why = check(t, t["ref"], sandbox)
        stub_ok, _ = check(t, STUBS[t["kind"]], sandbox)
        if not ok or stub_ok:
            bad += 1
            print(f"{t['id']}: ref {'pass' if ok else 'FAIL ' + why}, stub {'PASSES (vacuous test)' if stub_ok else 'fails'}")
    print(f"selftest: {len(tasks) - bad}/{len(tasks)} tasks sound")
    return 1 if bad else 0


def main() -> int:
    ap = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    ap.add_argument("--target", action="append", default=[], help="label=base_url|model[|key]")
    ap.add_argument("--key-file", help="file holding the bearer token for |key targets")
    ap.add_argument("--price", action="append", default=[], help="label=in,out USD per 1M tokens")
    ap.add_argument("--only", help="comma-separated task ids")
    ap.add_argument("--max-tokens", type=int, default=8192)
    ap.add_argument("--timeout", type=int, default=600, help="seconds per request")
    ap.add_argument("--out", help="write raw results JSON here")
    ap.add_argument("--dump", help="directory for raw replies")
    ap.add_argument("--selftest", action="store_true", help="check every task's reference and stub")
    ap.add_argument("--summarize", metavar="FILE", help="print the table for a results file")
    args = ap.parse_args()

    prices = {}
    for p in args.price:
        label, _, v = p.partition("=")
        i, o = v.split(",")
        prices[label] = (float(i), float(o))
    if args.summarize:
        print(summarize(json.loads(Path(args.summarize).read_text()), prices))
        return 0

    tasks = [t for t in TASKS if t["kind"] != "nix" or has_nix()]
    if args.only:
        want = set(args.only.split(","))
        tasks = [t for t in tasks if t["id"] in want]
    if len(tasks) < len(TASKS) and not args.only:
        print("nix-instantiate not found: skipping nix tasks", file=sys.stderr)
    sandbox = sandbox_prefix()
    if sandbox is None:
        sys.exit("no sandbox-exec or unshare: refusing to run model code without a network sandbox")
    if args.selftest:
        return selftest(tasks, sandbox)

    if not args.target:
        ap.error("need --target (or --selftest / --summarize)")
    key = Path(args.key_file).expanduser().read_text().strip() if args.key_file else None
    results = []
    for spec in args.target:
        t = parse_target(spec)
        if t["key"] and not key:
            sys.exit(f"target {t['label']} needs --key-file")
        results += run_target(t, tasks, key, args, sandbox)
        if args.out:
            Path(args.out).write_text(json.dumps(results, indent=1))
    print(summarize(results, prices))
    return 0


if __name__ == "__main__":
    sys.exit(main())
