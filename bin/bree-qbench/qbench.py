#!/usr/bin/env python3
"""Benchmark one llama-server config on bree. Usage: qbench.py LABEL TESTS -- extra flags...
TESTS: comma list of dec,pp8k,pp32k,cache
Base flags mirror the llama-cpp service; extra flags append (later wins).
The llama-cpp service must be stopped first (bree-qbench.sh does that).
The prompts are 8 files from the host Python's stdlib, so a rerun measures the same input.
`qbench.py --summary PREFIX` prints per-label means from results.jsonl."""
import glob, json, os, random, re, subprocess, sys, sysconfig, time, urllib.request

WORK = os.environ.get("QBENCH_DIR", "/tmp/qbench")
CORPUS = ["argparse.py", "dataclasses.py", "logging/__init__.py", "pathlib/__init__.py",
          "subprocess.py", "tarfile.py", "typing.py", "zipfile/__init__.py"]


def service_bin():
    """llama-server path of the running service, so the bench uses the deployed build."""
    unit = subprocess.run(["systemctl", "cat", "llama-cpp"], capture_output=True, text=True).stdout
    m = re.search(r"^ExecStart=[-@+!]*(\S*/llama-server)(?=\s|$)", unit, re.M)
    if not m:
        sys.exit("cannot find llama-server in the llama-cpp unit; set QBIN")
    return m.group(1)


def ensure_corpus():
    os.makedirs(f"{WORK}/corpus", exist_ok=True)
    std = sysconfig.get_paths()["stdlib"]
    for rel in CORPUS:
        dst = f"{WORK}/corpus/{rel.replace('/', '___')}"
        if not os.path.exists(dst):
            open(dst, "w").write(open(f"{std}/{rel}", errors="ignore").read())


MODEL = os.environ.get("QMODEL", "/var/lib/llama-models/qwen4/Qwen4-35B-A3B-UD-Q4_K_M-00001-of-00002.gguf")
PORT = 8081
URL = f"http://127.0.0.1:{PORT}"
RUNS = int(os.environ.get("QRUNS", "3"))
OUT = f"{WORK}/results.jsonl"

BASE = ["--alias", "q", "--cache-type-k", "q8_0", "--cache-type-v", "q8_0",
        "--ctx-size", "131072", "--flash-attn", "on", "--host", "127.0.0.1",
        "--port", str(PORT), "--jinja", "--lazy-mode", "on", "--load-mode", "mmap",
        "--min-p", "0", "--model", MODEL, "--no-mmproj", "--parallel", "1",
        "--spec-draft-n-max", "1", "--spec-type", "draft-mtp", "--temp", "1.0",
        "--threads", "8", "--top-k", "20", "--top-p", "0.95"]


def post(path, body, timeout=1800):
    req = urllib.request.Request(URL + path, json.dumps(body).encode(),
                                 {"Content-Type": "application/json"})
    with urllib.request.urlopen(req, timeout=timeout) as r:
        return json.load(r)


def corpus_tokens():
    files = sorted(glob.glob(f"{WORK}/corpus/*.py"))
    text = "".join(open(f, errors="ignore").read() for f in files)
    return post("/tokenize", {"content": text})["tokens"]


def code(toks, n, offset=0):
    return post("/detokenize", {"tokens": toks[offset:offset + n]})["content"]


def chat(messages, max_tokens, cache):
    t0 = time.time()
    r = post("/v1/chat/completions", {"messages": messages, "max_tokens": max_tokens,
                                     "seed": 42, "cache_prompt": cache})
    r["wall"] = time.time() - t0
    return r


def rec(label, test, run, r, extra=None):
    t = r["timings"]
    row = {"label": label, "test": test, "run": run, "prompt_n": t["prompt_n"],
           "pp": round(t["prompt_per_second"], 1), "prompt_ms": round(t["prompt_ms"]),
           "tg": round(t["predicted_per_second"], 2), "tg_n": t["predicted_n"],
           "draft_n": t.get("draft_n"), "draft_acc": t.get("draft_n_accepted"),
           "wall": round(r["wall"], 1)}
    if extra:
        row.update(extra)
    print(json.dumps(row), flush=True)
    with open(OUT, "a") as f:
        f.write(json.dumps(row) + "\n")


def main():
    global BIN
    BIN = os.environ.get("QBIN") or service_bin()
    ensure_corpus()
    label, tests = sys.argv[1], sys.argv[2].split(",")
    extra = sys.argv[sys.argv.index("--") + 1:] if "--" in sys.argv else []
    log = open(f"{WORK}/{label}.log", "w")
    proc = subprocess.Popen([BIN] + BASE + extra, stdout=log, stderr=subprocess.STDOUT)
    try:
        for _ in range(600):
            if proc.poll() is not None:
                sys.exit(f"{label}: server exited, see {WORK}/{label}.log")
            try:
                if json.load(urllib.request.urlopen(URL + "/health", timeout=2)).get("status") == "ok":
                    break
            except Exception:
                pass
            time.sleep(1)
        else:
            sys.exit(f"{label}: server not healthy after 600 s")
        vram = subprocess.run(["nvidia-smi", "--query-gpu=memory.used", "--format=csv,noheader,nounits"],
                              capture_output=True, text=True).stdout.strip()
        print(json.dumps({"label": label, "vram_mib": vram, "flags": extra}), flush=True)
        with open(OUT, "a") as f:
            f.write(json.dumps({"label": label, "vram_mib": vram, "flags": extra}) + "\n")
        toks = corpus_tokens()
        rnd = random.Random(7)
        # warm up page cache and CUDA graphs
        chat([{"role": "user", "content": "Say hi."}], 16, False)
        q = "\n\nExplain briefly what this code does."
        for test in tests:
            for run in range(RUNS):
                nonce = f"[run {label} {test} {run} {rnd.random()}]\n"
                if test == "dec":
                    msg = nonce + "Write a Python function that parses an ISO 8601 duration string like P3DT4H12M into seconds, with tests."
                    rec(label, test, run, chat([{"role": "user", "content": msg}], 512, False))
                elif test.startswith("pp"):
                    n = {"pp8k": 8000, "pp32k": 32000}[test]
                    msg = nonce + "```python\n" + code(toks, n) + "\n```" + q
                    rec(label, test, run, chat([{"role": "user", "content": msg}], 64, False))
                elif test == "cache":
                    sysm = {"role": "system", "content": nonce + "You are a coding agent. Files in the repo:\n```python\n" + code(toks, 16000, 1000) + "\n```"}
                    u1 = {"role": "user", "content": "List the public classes defined above."}
                    r1 = chat([sysm, u1], 128, True)
                    rec(label, "cache1", run, r1)
                    a1 = {"role": "assistant", "content": r1["choices"][0]["message"].get("content") or ""}
                    u2 = {"role": "user", "content": "Now list three functions that could use type hints."}
                    rec(label, "cache2", run, chat([sysm, u1, a1, u2], 128, True))
    finally:
        proc.terminate()
        try:
            proc.wait(timeout=60)
        except subprocess.TimeoutExpired:
            proc.kill()


def summary(prefix):
    rows = [json.loads(line) for line in open(OUT)]
    print("| label | vram MiB | test | runs | decode tok/s | prefill tok/s |\n|---|---|---|---|---|---|")
    vram = {r["label"]: r["vram_mib"] for r in rows if "vram_mib" in r}
    seen = {}
    for r in rows:
        if r["label"].startswith(prefix) and "test" in r:
            seen.setdefault((r["label"], r["test"]), []).append(r)
    mean = lambda xs: sum(xs) / len(xs)
    for (label, test), rs in seen.items():
        print(f"| {label} | {vram.get(label, '?')} | {test} | {len(rs)} | {mean([r['tg'] for r in rs]):.1f} | {mean([r['pp'] for r in rs]):.0f} |")


if sys.argv[1:2] == ["--summary"]:
    summary(sys.argv[2])
else:
    main()
