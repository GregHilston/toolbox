#!/usr/bin/env -S uv run
# /// script
# requires-python = ">=3.11"
# dependencies = []
# ///
"""Answer a question about a YouTube video; print only the answer.

With YT_ASK_DEBRIEF_URL, YT_ASK_DEBRIEF_TOKEN and YT_ASK_DEBRIEF_EMAIL set, the
question goes to debrief (the backend behind Old Gregg's `yt`), which fetches the
video from its VPS, so no YouTube traffic leaves this network. Any debrief
failure, or --local, uses the local path below.

Local transcript order: creator subtitles, auto-captions (youtube-transcript.py, at
any length), then speech-to-text on moria through the LiteLLM `transcribe`
alias. oMLX does not chunk, so audio is split into overlapping pieces first.
Transcript and Q&A are cached per video so a later call can ask a follow-up.
"""
from __future__ import annotations

import argparse
import json
import os
import re
import shutil
import signal
import subprocess
import sys
import tempfile
import time
import urllib.error
import urllib.parse
import urllib.request
import uuid
from http.client import HTTPException
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent))
from toolbox_secrets import secret  # noqa: E402

BASE_URL = os.environ.get("YT_ASK_BASE_URL", "https://llm.grehg2.xyz/v1")
CACHE_DIR = Path("~/.cache/yt-ask").expanduser()
CHUNK_SECONDS = 300
OVERLAP_SECONDS = 2
STT_UNAVAILABLE = "no captions and speech-to-text on moria is unavailable"

SYSTEM_PROMPT = """\
You answer questions about a transcript of a YouTube video or podcast.

Answer from the transcript. Be concise and direct, and quote the relevant
parts when that helps. If the transcript does not say, say so; do not guess.
When the transcript has [MM:SS] timestamps, cite them in that format, and only
ones that appear in it.

Reply in plain text: dash bullets, no headings, no tables."""


def log(msg: str) -> None:
    print(f"yt-ask: {msg}", file=sys.stderr)


def parse_video_id(arg: str) -> str:
    if re.fullmatch(r"[A-Za-z0-9_-]{11}", arg):
        return arg
    m = re.search(r"(?:[?&]v=|youtu\.be/|/(?:shorts|embed|live|v)/)([A-Za-z0-9_-]{11})", arg)
    if not m:
        raise ValueError(f"not a YouTube URL or video id: {arg}")
    return m[1]


def plan_chunks(duration: float, chunk: int = CHUNK_SECONDS, overlap: int = OVERLAP_SECONDS) -> list[tuple[float, float]]:
    """(start, length) pairs; each chunk after the first reaches `overlap` s back."""
    chunks: list[tuple[float, float]] = []
    start = 0.0
    while start < duration:
        s = max(0.0, start - overlap)
        end = min(duration, start + chunk)
        chunks.append((s, end - s))
        start += chunk
    return chunks


def fmt_ts(seconds: float) -> str:
    s = int(seconds)
    h, rem = divmod(s, 3600)
    m, sec = divmod(rem, 60)
    return f"[{h}:{m:02d}:{sec:02d}]" if h else f"[{m:02d}:{sec:02d}]"


def stitch(chunks: list[tuple[float, list[dict]]], overlap: int = OVERLAP_SECONDS) -> str:
    """Join per-chunk verbose_json segments; the overlap belongs to the earlier chunk."""
    lines = []
    for i, (offset, segments) in enumerate(chunks):
        for seg in segments:
            text = seg.get("text", "").strip()
            start = offset + float(seg.get("start", 0))
            if not text or (i > 0 and float(seg.get("end", 0)) <= overlap):
                continue
            lines.append(f"{fmt_ts(start)} {text}")
    return "\n".join(lines)


def run(cmd: list[str], what: str) -> subprocess.CompletedProcess:
    try:
        return subprocess.run(cmd, capture_output=True, text=True, check=True)
    except FileNotFoundError:
        raise RuntimeError(f"{cmd[0]} is not installed ({what})") from None
    except subprocess.CalledProcessError as e:
        raise RuntimeError(f"{what} failed: {e.stderr.strip()[-500:]}") from None


def fetch_captions(video_id: str) -> tuple[str, str]:
    """(title, transcript) from subtitles or auto-captions; raises RuntimeError."""
    script = Path(__file__).resolve().with_name("youtube-transcript.py")
    r = run([str(script), f"https://www.youtube.com/watch?v={video_id}"], "youtube-transcript.py")
    data = json.loads(r.stdout)
    if not data.get("transcript", "").strip():
        raise RuntimeError("captions were empty")
    return data["title"], data["transcript"]


def multipart(fields: dict[str, str], filename: str, payload: bytes) -> tuple[bytes, str]:
    boundary = uuid.uuid4().hex
    parts = [
        f'--{boundary}\r\nContent-Disposition: form-data; name="{k}"\r\n\r\n{v}\r\n'.encode()
        for k, v in fields.items()
    ]
    parts.append(
        f'--{boundary}\r\nContent-Disposition: form-data; name="file"; filename="{filename}"\r\n'
        "Content-Type: audio/wav\r\n\r\n".encode() + payload + b"\r\n"
    )
    parts.append(f"--{boundary}--\r\n".encode())
    return b"".join(parts), f"multipart/form-data; boundary={boundary}"


def gateway_key() -> str:
    key = os.environ.get("YT_ASK_API_KEY") or secret("LITELLM_API_KEY")
    if not key:
        raise RuntimeError("YT_ASK_API_KEY or LITELLM_API_KEY is not set; run `just secrets` in ~/Git/toolbox/nixos and open a new shell")
    return key


def post_audio(wav: bytes, name: str) -> list[dict]:
    body, ctype = multipart({"model": "transcribe", "response_format": "verbose_json"}, name, wav)
    req = urllib.request.Request(
        f"{BASE_URL}/audio/transcriptions",
        data=body,
        headers={"Content-Type": ctype, "Authorization": f"Bearer {gateway_key()}"},
    )
    try:
        with urllib.request.urlopen(req, timeout=600) as resp:
            return json.load(resp).get("segments") or []
    except urllib.error.HTTPError as e:
        raise RuntimeError(f"gateway refused transcribe ({e.code}): {e.read().decode(errors='replace')[:300]}") from None
    except (urllib.error.URLError, TimeoutError, OSError) as e:
        raise RuntimeError(f"gateway unreachable: {e}") from None


def fetch_stt(video_id: str) -> tuple[str, str]:
    """(title, transcript) from moria speech-to-text; raises RuntimeError."""
    url = f"https://www.youtube.com/watch?v={video_id}"
    work = tempfile.mkdtemp(prefix="yt-ask-")
    try:
        title = run(["yt-dlp", "--no-warnings", "--print", "title", "--skip-download", url], "yt-dlp title").stdout.strip()
        log("downloading audio")
        run(["yt-dlp", "--no-warnings", "-x", "-o", f"{work}/audio.%(ext)s", url], "yt-dlp audio download")
        src = next(Path(work).glob("audio.*"))
        out = run(["ffprobe", "-v", "error", "-show_entries", "format=duration", "-of", "csv=p=0", str(src)], "ffprobe")
        plan = plan_chunks(float(out.stdout.strip()))
        results = []
        for i, (start, length) in enumerate(plan, 1):
            log(f"speech-to-text chunk {i}/{len(plan)}")
            wav = Path(work) / f"chunk{i}.wav"
            run(["ffmpeg", "-v", "error", "-ss", str(start), "-t", str(length), "-i", str(src),
                 "-ar", "16000", "-ac", "1", str(wav)], "ffmpeg chunk")
            results.append((start, post_audio(wav.read_bytes(), wav.name)))
        return title, stitch(results)
    finally:
        shutil.rmtree(work, ignore_errors=True)


def get_transcript(video_id: str, captions=fetch_captions, stt=fetch_stt) -> tuple[str, str]:
    try:
        return captions(video_id)
    except RuntimeError as e:
        log(f"captions unavailable: {e}")
    try:
        return stt(video_id)
    except RuntimeError as e:
        raise RuntimeError(f"{STT_UNAVAILABLE} ({e})") from None


def cache_path(video_id: str) -> Path:
    return CACHE_DIR / f"{video_id}.json"


def load_cache(video_id: str) -> dict | None:
    try:
        return json.loads(cache_path(video_id).read_text())
    except (OSError, ValueError):
        return None


def save_cache(entry: dict) -> None:
    path = cache_path(entry["video_id"])
    path.parent.mkdir(parents=True, exist_ok=True)
    tmp = path.with_suffix(f".{os.getpid()}.tmp")
    tmp.write_text(json.dumps(entry, indent=2))
    os.replace(tmp, path)


def build_messages(transcript: str, qa: list[dict], question: str) -> list[dict]:
    parts = [f"Transcript:\n{transcript}"]
    if qa:
        parts.append("Earlier questions and answers about this video:")
        parts += [f"Q: {x['q']}\nA: {x['a']}" for x in qa]
    parts.append(f"Question: {question}")
    return [
        {"role": "system", "content": SYSTEM_PROMPT},
        {"role": "user", "content": "\n\n".join(parts)},
    ]


def chat(messages: list[dict], model: str) -> str:
    body = json.dumps({"model": model, "messages": messages}).encode()
    req = urllib.request.Request(
        f"{BASE_URL}/chat/completions",
        data=body,
        headers={
            "Content-Type": "application/json",
            "Authorization": f"Bearer {gateway_key()}",
            "x-litellm-end-user-id": "yt-ask",
        },
    )
    try:
        with urllib.request.urlopen(req, timeout=600) as resp:
            return json.load(resp)["choices"][0]["message"]["content"].strip()
    except urllib.error.HTTPError as e:
        raise RuntimeError(f"gateway chat failed ({e.code}): {e.read().decode(errors='replace')[:300]}") from None
    except (urllib.error.URLError, TimeoutError, OSError) as e:
        raise RuntimeError(f"gateway unreachable: {e}") from None


# Hermes kills a terminal command at 300 s; debrief gets half, local keeps the rest.
TERMINAL_LIMIT = 300.0
DEBRIEF_DEADLINE = 150.0
MIN_FALLBACK_BUDGET = 90.0
DEBRIEF_POLL_ERRORS = 5
DEBRIEF_NOTICE_EVERY = 30.0


class DebriefError(RuntimeError):
    pass


class DebriefRefused(DebriefError):
    """A 4xx: a real answer about this request, never retried."""


def http_json(method: str, url: str, body: dict | None, token: str, timeout: float) -> tuple[int, object]:
    """(status, parsed json); transport and parse failures raise."""
    req = urllib.request.Request(
        url,
        method=method,
        data=json.dumps(body).encode() if body is not None else None,
        headers={"Content-Type": "application/json", "Authorization": f"Bearer {token}"},
    )
    try:
        with urllib.request.urlopen(req, timeout=timeout) as resp:
            return resp.status, json.load(resp)
    except urllib.error.HTTPError as e:
        try:
            return e.code, json.loads(e.read().decode(errors="replace"))
        except ValueError:
            return e.code, {}


def debrief_call(http, method: str, url: str, body: dict | None, token: str, cap: float, deadline: float,
                 clock) -> dict:
    """One attempt, bounded by the time left; any failure is a DebriefError."""
    left = deadline - clock()
    if left <= 0:
        raise DebriefError(f"timed out after {DEBRIEF_DEADLINE:.0f}s")
    try:
        status, data = http(method, url, body, token, min(cap, left))
    except (OSError, ValueError, HTTPException) as e:
        raise DebriefError(f"unreachable or malformed reply: {e!r}") from None
    if not isinstance(data, dict):
        data = {}
        if status < 400:
            raise DebriefError("malformed reply: not a JSON object")
    if status >= 500:
        raise DebriefError(f"server error {status}")
    if status >= 400:
        raise DebriefRefused(f"refused ({status}): {data.get('message') or data.get('error') or ''}".rstrip(": "))
    return data


def debrief_ask(video_id: str, question: str, entry: dict, fresh: bool, env=os.environ, http=http_json,
                sleep=time.sleep, clock=time.monotonic) -> str:
    """Answer via debrief; sets entry['analysis_id']. Raises DebriefError."""
    base = env["YT_ASK_DEBRIEF_URL"].strip().rstrip("/")
    token = env["YT_ASK_DEBRIEF_TOKEN"].strip()
    email = env.get("YT_ASK_DEBRIEF_EMAIL", "").strip()
    if not email:
        raise DebriefError("YT_ASK_DEBRIEF_EMAIL is not set")
    deadline = clock() + DEBRIEF_DEADLINE
    api = f"{base}/api/v1/bot/analyses"

    def call(method, url, body, cap):
        return debrief_call(http, method, url, body, token, cap, deadline, clock)

    analysis_id = None if fresh else entry.get("analysis_id")
    if analysis_id:
        try:
            data = call("POST", f"{api}/{analysis_id}/follow-up", {"email": email, "content": question}, 120.0)
            return str(data.get("content", "")).strip() or _empty()
        except DebriefRefused as e:
            log(f"debrief follow-up refused, starting a new analysis: {e}")
            entry.pop("analysis_id", None)
    url = f"https://www.youtube.com/watch?v={video_id}"
    created = call("POST", api, {"email": email, "sourceUrl": url, "userPrompt": question}, 30.0)
    try:
        new_id = int(created["id"])
    except (KeyError, TypeError, ValueError):
        raise DebriefError("malformed reply: no analysis id") from None
    entry["analysis_id"] = new_id
    save_cache(entry)
    interval, errors, noticed = 2.0, 0, clock()
    while clock() < deadline:
        try:
            data = call("GET", f"{api}/{new_id}?email={urllib.parse.quote(email)}", None, 30.0)
        except DebriefRefused:
            raise
        except DebriefError as e:
            errors += 1
            if errors >= DEBRIEF_POLL_ERRORS:
                raise DebriefError(f"lost contact while polling: {e}") from None
        else:
            errors = 0
            if data.get("status") == "done":
                return str(data.get("result") or "").strip() or _empty()
            if data.get("status") == "error":
                raise DebriefError(f"analysis failed: {data.get('errorMessage') or 'unknown error'}")
        if clock() - noticed >= DEBRIEF_NOTICE_EVERY:
            log("still working on debrief")
            noticed = clock()
        sleep(max(0.0, min(interval, deadline - clock())))
        interval = min(interval * 1.5, 10.0)
    raise DebriefError(f"timed out after {DEBRIEF_DEADLINE:.0f}s")


def _empty() -> str:
    raise DebriefError("empty answer")


def debrief_configured(env=os.environ) -> bool:
    return bool(env.get("YT_ASK_DEBRIEF_URL", "").strip() and env.get("YT_ASK_DEBRIEF_TOKEN", "").strip())


def ask(video_id: str, question: str, model: str, fresh: bool, get=get_transcript, llm=chat,
        debrief=None, clock=time.monotonic) -> str:
    started = clock()
    entry = load_cache(video_id) or {"video_id": video_id, "qa": []}
    # debrief has not seen answers the local path gave, so that video stays local.
    if debrief is not None and (fresh or not entry["qa"] or entry.get("analysis_id")):
        try:
            answer = debrief(video_id, question, entry, fresh)
        except DebriefError as e:
            log(f"debrief failed, answering locally: {e}")
            if TERMINAL_LIMIT - (clock() - started) < MIN_FALLBACK_BUDGET:
                raise RuntimeError(f"debrief failed ({e}) and too little time is left for the local fallback") from None
        else:
            entry["qa"] = ([] if fresh else entry["qa"]) + [{"q": question, "a": answer}]
            save_cache(entry)
            return answer
    entry.pop("analysis_id", None)
    if "transcript" not in entry:
        title, transcript = get(video_id)
        entry.update(title=title, transcript=transcript)
        save_cache(entry)
    prior = [] if fresh else entry["qa"]
    answer = llm(build_messages(entry["transcript"], prior, question), model)
    entry["qa"] = prior + [{"q": question, "a": answer}]
    save_cache(entry)
    return answer


def main(argv: list[str] | None = None) -> int:
    ap = argparse.ArgumentParser(description="Ask a question about a YouTube video; prints only the answer.")
    ap.add_argument("video", help="YouTube URL or video id")
    ap.add_argument("question", help="what to ask; repeat on the same video for follow-ups")
    ap.add_argument("--model", default="cloud", help="LiteLLM alias (default: %(default)s)")
    ap.add_argument("--fresh", action="store_true", help="ignore earlier questions and answers")
    ap.add_argument("--local", action="store_true", help="skip debrief; use captions or speech-to-text")
    args = ap.parse_args(argv)
    signal.signal(signal.SIGTERM, lambda *_: sys.exit(1))
    try:
        use_debrief = debrief_ask if debrief_configured() and not args.local else None
        print(ask(parse_video_id(args.video), args.question, args.model, args.fresh, debrief=use_debrief))
    except (ValueError, RuntimeError) as e:
        print(f"yt-ask.py: {e}", file=sys.stderr)
        return 1
    return 0


if __name__ == "__main__":
    sys.exit(main())
