---
name: yt-ask
description: Answer a question about a YouTube video or podcast and get back only the answer, then ask follow-ups about the same video. Use when the user gives a YouTube URL or id and wants a summary, a quote, or what was said about something.
---

# yt-ask

One command answers a question about a video and prints only the answer. Where
the answer comes from:

1. debrief, Greg's own service on a VPS, when `YT_ASK_DEBRIEF_URL`,
   `YT_ASK_DEBRIEF_TOKEN` and `YT_ASK_DEBRIEF_EMAIL` are set. It fetches the video
   itself, so there is no YouTube traffic from this network and no transcription.
2. Otherwise, or when debrief fails (the reason goes to stderr), the local path:
   captions, or speech-to-text on moria when there are none, then a model. Debrief gets
   150 s; if it fails with under 90 s of the 300 s terminal limit left, the command
   errors instead of falling back.

The transcript never enters your context.

Run it in your shell (the `terminal` tool in Hermes, Bash in Claude Code, `bash`
in pi) exactly as shown: no `python3` in front and no directory.

```bash
yt-ask.py "<youtube_url_or_id>" "<question>"
yt-ask.py "<youtube_url_or_id>" "<follow-up question>"
yt-ask.py --fresh "<youtube_url_or_id>" "<question>"
yt-ask.py --model ALIAS "<youtube_url_or_id>" "<question>"
```

- A second call on the same video is a follow-up: debrief continues the same
  analysis, and the local path reuses the cached transcript and earlier answers. So "summarise" then "what did he say about X?" works.
  `--fresh` ignores the earlier answers.
- `--local` skips debrief. `--model` only affects the local path; the default
  is `cloud`, so use it only if asked.
- Videos with no captions are transcribed on moria and can take minutes. If
  moria is asleep it fails with "no captions and speech-to-text on moria is
  unavailable"; say so and stop.
- Do not use web search, `curl` or `youtube-transcript.py` for this.
