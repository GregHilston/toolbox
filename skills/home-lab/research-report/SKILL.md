---
name: research-report
description: Research a life or product question and write a cited report for Greg's notes vault, then reply with a 5-line summary. Two kinds, product (garage door openers, a heat pump) and topic (plug-in solar). Use when Greg says "research X", "look into X" or asks "X or Y?" about something to buy or understand. Complements the `research` skill, which digs into docs and code for a repo.
license: MIT
---

# Research report

One question in, one cited note out. Not for repo, API or code questions: use `research`.

## Pick the kind

- **Product**: Greg may buy something. Options, price ranges, what matters when
  choosing, and who sells or installs it near Sheldon / St. Albans, Vermont.
- **Topic**: Greg wants to understand something. What it is, the state of play,
  the options, and the open questions.

If unclear, pick the likelier kind and say so in the note. Do not ask.

## Method

1. Split the question into at most 4 sub-questions. For a product: the types and
   how they differ, the failure modes, price, installation, and local sellers.
   Budget about 3 fetches per sub-question; turns are limited.
2. Search each one. Use the web search your harness has (Hermes `web_search`,
   Claude Code WebSearch, pi `web_search`). Do not mix in private notes or mail.
3. Fetch the primary source behind each claim: a maker's spec, a regulator, a
   standard, a test report. A review site or forum only backs a claim about
   experience.
4. Every claim carries a source link and the page's own date. Read the date off
   the page, never from memory. A price or rule over a year old says so.
5. Say what you could not confirm. Two sources that disagree both go in.

## The note

Name: `<YYYY-MM-DD>-<slug>.md`, slug in kebab-case. Today's date.

```markdown
---
topics:
  - "[[llm]]"
tags: [research, product]   # or topic
model: <the model name you were given>
cost: unknown   # a number only if told
---
# <Title>

## Question
## Short answer
## Options
## Details
## Recommendation
## Sources
```

- `topics:` lists only notes that exist in the vault (`_vault-index.md`). `[[llm]]`
  is always safe; add a better fit when one exists and you can read the index.
- **Options** is a table: option, pros, cons and, for a product, a price range.
- **Details** for a product: what matters when choosing, and local sellers or
  installers with how to reach them. For a topic: state of play and open questions.
- **Recommendation** is one pick and why. For a product, say what would change it.
- **Sources** lists each link with its date, as `- [title](url), dated YYYY-MM-DD`.

## Where it goes

- **Hermes (researcher)**: write `/outbox/research-<YYYY-MM-DD>-<slug>.md`, top level,
  with the file tool. The vault is out of your reach by design: a cron job files it
  as `llm/research/<YYYY-MM-DD>-<slug>.md` on the vault's `research` branch within 15
  minutes, and Greg merges it to approve. You cannot read `_vault-index.md`, so set
  `topics:` to `[[llm]]` only. Write the full draft as soon as the Options table can
  be filled, then refine it in place if turns remain: a run that hits the turn limit
  before writing loses the report. Quote the exact path, with its leading `/outbox/`
  and a hyphen after `research`, in your reply, and end it with
  `MEDIA:/outbox/research-<date>-<slug>.md` on its own line.
- **Claude Code or pi**: write `~/Git/notes/llm/research/<YYYY-MM-DD>-<slug>.md`
  (create the folder if missing). Do not commit: Greg approves a note by reading the
  diff and committing it.

## Reply

Five lines at most: the question, the short answer, the pick, one caveat, then the
note's path.
