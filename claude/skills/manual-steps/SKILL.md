---
name: manual-steps
description: Ask every live Claude chat in Herdr, on every connected machine, which steps Greg must still do by hand, and write them to ~/Git/notes/llm/manual-steps.md with a section and a resume command per chat. Use for /manual-steps, or when Greg asks what his chats are waiting on him to do.
license: MIT
---

# Manual steps

One command, already on `PATH`. Run it in your shell (the `terminal` tool in
Hermes, Bash in Claude Code, `bash` in pi) exactly as shown, with no `python3` in
front and no directory, in the background: a busy chat can hold it for 30 minutes.

```bash
manual-steps.py                 # every live chat
manual-steps.py t1v moriats/t5  # only these hc terminals
```

It asks each chat through `hc`, waits for busy ones, and overwrites
`~/Git/notes/llm/manual-steps.md`. It leaves out steps that a ticket already
holds, since `/greg-queue` serves those. Read `hc ls` yourself only to pick
terminals for the second form. Never send the question by hand with `hc send`.

When it ends, read the note and reply with:

- counts first: chats answered, chats with nothing left, chats that didn't answer;
- any step that is urgent or about security, quoted;
- the note's path.

Leave the note uncommitted: Greg approves a vault note by committing it.
