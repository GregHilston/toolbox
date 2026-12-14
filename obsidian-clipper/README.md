# Obsidian Web Clipper templates

`templates/` holds one [Obsidian Web Clipper](https://obsidian.md/clipper) template per
file, in the extension's own export format. They write clips to `clippings/` and recipes
to `recipes/` in the shape the notes vault expects. Each template
picks itself through its triggers, so no manual choice is needed when you clip.

Nix installs the extension in Firefox on every Mac (an enterprise policy in
`nixos/modules/darwin/homebrew-base.nix`; quit and reopen Firefox after the deploy) and on
every NixOS desktop (`nixos/modules/programs/gui/firefox/`). The templates and the
settings below still go in by hand, once per browser profile.

## Why the settings cannot be automated

The extension keeps its settings in `browser.storage.sync` and its source never reads
`storage.managed`, so a Firefox enterprise policy can install it but cannot configure it.
Settings that live anywhere else are an open upstream request
([obsidian-clipper#174](https://github.com/obsidianmd/obsidian-clipper/issues/174)).
With Firefox Sync's **Add-ons** on, they follow you to your other desktop Firefoxes,
sometimes an hour later. Firefox for Android never syncs extension data
([bug 1625257](https://bugzilla.mozilla.org/show_bug.cgi?id=1625257)), so set up on a
desktop, then under **General** use **Export all settings** and on the phone **Import
all settings**, which replaces everything there. The file holds API keys in plain text:
delete it after the import.

## Import the templates

After editing a template, import it in Firefox before pushing: the template parser
rejects things the Interpreter accepts, such as a double quote inside a prompt.

Open the extension, click the cog, select any template, then **Import** (top right) and
pick a file from `templates/`. Repeat for each file. Re-importing a template whose name
already exists adds a copy named `recipe (1)` and so on; delete the old one.

An import lands at the top of the list, and the top template is the fallback for any page
no trigger matches. `article` has no triggers and is that fallback: drag it back to the
top after every import, or unmatched pages get whichever template you imported last.

A property that already exists in **Properties** keeps the type it has there, not the one
in the file. If `dinner` or `leftovers` imports as text instead of a checkbox, fix its type
in that list. `author` must be Text: the stock Default template makes it multitext, and
clips then write it as a list.

## Saying why

Every clip template has an empty `note` property at the top of the popup. Type why you
are saving the page there. The vault's `/triage unfiled` turns it into the clip's why
line, picks `topics` and drops `note`. On Firefox for Android, wait for the page to
finish loading before opening the clipper: a late refresh of the popup can wipe what
you typed, most often on Reddit
([obsidian-clipper#1008](https://github.com/obsidianmd/obsidian-clipper/issues/1008)).

## Vault

Under **General**, the vault name must match the notes vault exactly, or clips go to
whichever vault Obsidian opened last.

## Interpreter (the recipe template only)

The recipe template asks a model for `protein`, `dinner`, `leftovers` and the
`## At a Glance` table (the vault's `docs/recipe-notes.md`), with weights in grams. Under
**Interpreter**, turn it on, turn on **Automatically run**, and add:

- a provider: Custom, named `Flash`, Base URL
  `https://api.deepseek.com/v1/chat/completions`, your DeepSeek API key. The key lives
  only in the browser's storage; never commit it.
- a model: that provider, model ID `deepseek-v4-flash`, set as the default.

The name must not contain "deepseek": the clipper turns DeepSeek's thinking off for any
provider so named, and without thinking Flash got the table's spans right on 2 of 14
pages, against 13 of 13 with it. Thinking makes a recipe clip take 30-40 seconds. Keep the
popup open until it finishes; on Android, closing it loses the run.

The template's context is the recipe's name, description, category, yield, ingredients
and instructions. A table can still come out ragged: run `notes-audit-recipe-tables.py`
after clipping recipes, and re-clip any it flags.

Wait for the run to finish before **Add to Obsidian**. A clip saved before it answers
gets the prompt's own text as `protein`, and `dinner` and `leftovers` silently become
`false`.

## Empty files on bree

On bree (Hyprland) every clip arrives as an empty file. Firefox puts the note on the
clipboard, but Obsidian creates the file before it can read the clipboard, under both
Wayland and XWayland. Paste the clip into the empty note by hand. **Legacy mode** sends
the note in the link instead and works there, but very long pages then fail silently.

## What a live clip captures

- **Only what the page has loaded.** Reddit and Hacker News collapse and lazy-load
  comments, and the clip holds only the ones in the page when you click. Expand what you
  want first.
- **A link to one comment** shows that comment and its replies, not the comments above
  it. The clip therefore has no parent chain, unlike the vault's bulk conversion. If the
  context matters, open the parent first ("context" on Reddit, "parent" on HN) and clip
  that.
- **YouTube** transcripts and dates come from the page's metadata, which YouTube drops
  when you reach a video by clicking inside the site. Reload the video page before
  clipping if they come out empty.
- **Recipes** need schema.org `Recipe` data on the page. A page without it gets the top
  template in the list instead.
- **`topics:` is written empty (null), not `topics: []`.** The vault's Unfiled view
  counts both as unfiled.
- **Reddit's `published`** falls back to an attribute on new Reddit's post element when
  the page has no published date. Check it on a real clip.
