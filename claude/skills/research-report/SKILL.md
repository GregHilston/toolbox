---
name: research-report
description: Research a life or product question and write a cited report for Greg's notes vault, then reply with its executive summary. Two kinds, product (garage door openers, a heat pump) and topic (plug-in solar). Use when Greg says "research X", "look into X" or asks "X or Y?" about something to buy or understand. Complements the `research` skill, which digs into docs and code for a repo.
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

Name: `<YYYY-MM-DD>-<slug>.md`, slug in kebab-case. Today's date. Greg reads it on
his phone: under 100 lines, tables at most three narrow columns.

```markdown
---
topics:
  - "[[llm]]"
tags: [research, product]   # or topic
question: "<Greg's question, in his words>"
model: <the model name you were given, or unknown>
---
# <Title>

## Executive summary
## Before you buy
## Options
## What matters
## Who to call
## What would change this
## Not confirmed
## Sources
```

A topic uses, in order: `Executive summary`, `What it is`, `State of play`,
`Options`, `Open questions`, `Not confirmed`, `Sources`.

- **Executive summary**: 3 to 5 one-line bullets: the answer, the pick, the all-in
  cost, the one caveat, then the next step as `- [ ] <step>`. Use one price, the
  same one used further down.
- **Before you buy**: checks Greg can make himself and questions to ask the
  installer, as checkboxes.
- **Options**: a table of option, best for, and price (installed, for a product),
  then one bullet of pros and cons per option.
- **What matters**, **State of play**: bullets, the deciding fact first. Leave
  section numbers of standards to the link.
- **Who to call**: name, town, phone and why. Say if a phone is unconfirmed.
- **Not confirmed**: what you could not check, and where sources disagree.
- Link each claim to its source where it is made. **Sources** lists them as
  `- [title](url), dated YYYY-MM-DD, primary` (or `secondary`); an undated page
  says `undated, read YYYY-MM-DD`.
- `topics:` lists only notes that exist in the vault (`_vault-index.md`). `[[llm]]`
  is always safe; add a better fit when one exists and you can read the index.

## Where it goes

- **Hermes (researcher)**: write `/outbox/research-<YYYY-MM-DD>-<slug>.md`, top level,
  with the file tool. The vault is out of your reach by design: a cron job files it
  as `llm/research/<YYYY-MM-DD>-<slug>.md` on the vault's `research` branch within 15
  minutes, and Greg merges it to approve. You cannot read `_vault-index.md`, so set
  `topics:` to `[[llm]]` only, and `model: cloud`. Write the full draft as soon as
  the Options table can be filled, then refine it in place if turns remain: a run
  that hits the turn limit before writing loses the report. If that path already
  exists (a re-run), `read_file` all of it first, paging with `offset` if truncated:
  the file tool refuses to overwrite a file you have not read. Quote the exact path,
  with its leading `/outbox/` and a hyphen after `research`, in your reply, and end
  it with
  `MEDIA:/outbox/research-<date>-<slug>.md` on its own line.
- **Claude Code or pi**: write `~/Git/notes/llm/research/<YYYY-MM-DD>-<slug>.md`
  (create the folder if missing). Do not commit: Greg approves a note by reading the
  diff and committing it.

## Reply

The executive summary's bullets, then the note's path.
