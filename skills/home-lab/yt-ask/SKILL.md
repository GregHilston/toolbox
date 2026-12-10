---
name: yt-ask
description: Answer a question about a YouTube video or podcast and get back only the answer, then ask follow-ups about the same video. Use when the user gives a YouTube URL or id and wants a summary, a quote, or what was said about something.
---

# yt-ask

One command fetches the transcript (captions, or speech-to-text on moria when
there are none), asks a model the question, and prints only the answer. The
transcript never enters your context.

Run it in your shell (the `terminal` tool in Hermes, Bash in Claude Code, `bash`
in pi) exactly as shown: no `python3` in front and no directory.

```bash
yt-ask.py "<youtube_url_or_id>" "<question>"
yt-ask.py "<youtube_url_or_id>" "<follow-up question>"
yt-ask.py --fresh "<youtube_url_or_id>" "<question>"
yt-ask.py --model ALIAS "<youtube_url_or_id>" "<question>"
```

- A second call on the same video reuses the cached transcript and sees the
  earlier answers, so "summarise" then "what did he say about X?" works.
  `--fresh` ignores the earlier answers.
- The default model is `cloud`; use `--model` only if asked.
- Videos with no captions are transcribed on moria and can take minutes. If
  moria is asleep it fails with "no captions and speech-to-text on moria is
  unavailable"; say so and stop.
- Do not use web search, `curl` or `youtube-transcript.py` for this.
