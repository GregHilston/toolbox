# Obsidian Web Clipper settings

`settings.json` is the whole [Obsidian Web Clipper](https://obsidian.md/clipper) setup in
the extension's **Export all settings** format: the vault name (`notes`), the templates,
property types and the Interpreter, minus its API key. The templates write clips to
`clippings/` and recipes to `recipes/` in the shape the notes vault expects, with an empty
`topics` and `tags` to fill in (the vault's `CLAUDE.md`, Topics and tags). Each template
picks itself through its triggers, so no manual choice is needed when you clip.

Nix installs the extension in Firefox on every Mac (an enterprise policy in
`nixos/modules/darwin/homebrew-base.nix`; quit and reopen Firefox after the deploy) and on
every NixOS desktop (`nixos/modules/programs/gui/firefox/`). The templates and the
settings still go in by hand, once per browser profile: see below.

## Why the settings cannot be automated

The extension keeps its settings in `browser.storage.sync` and its source never reads
`storage.managed`, so a Firefox enterprise policy can install it but cannot configure it.
Settings that live anywhere else are an open upstream request
([obsidian-clipper#174](https://github.com/obsidianmd/obsidian-clipper/issues/174)).
With Firefox Sync's **Add-ons** on, they follow you to your other desktop Firefoxes,
sometimes an hour later. Firefox for Android never syncs extension data
([bug 1625257](https://bugzilla.mozilla.org/show_bug.cgi?id=1625257)).

## Import the settings

On each browser (bree, moria, the Pixel's Firefox): open the extension, click the cog,
**General**, **Import all settings**, and pick `settings.json`. It replaces everything,
history included. Then under **Interpreter**, paste the DeepSeek API key into the `Flash`
provider: the file never holds it.

On the Pixel, copy the file over first, for example `scp settings.json pixel:storage/downloads/`
(after `git pull` on the machine you copy from).

After editing `settings.json`, import it in Firefox before pushing: the template parser
rejects things the Interpreter accepts, such as a double quote inside a prompt. Edit this
file rather than the extension, or the next import undoes the change; if you change
something in the extension, **Export all settings**, copy the template back, and blank
`apiKey`.

`template_list` sets the order, and the first template is the fallback for any page no
trigger matches. `article` has no triggers and stays first.

`property_types` fixes each property's type: `author` must be Text, or clips write it as
a list; `topics` and `tags` are multitext; `dinner` and `leftovers` are checkboxes.

## Saying why

Every clip template has an empty `note` property at the top of the popup. Type why you
are saving the page there. The vault's `/triage unfiled` turns it into the clip's why
line, picks `topics` and drops `note`. On Firefox for Android, wait for the page to
finish loading before opening the clipper: a late refresh of the popup can wipe what
you typed, most often on Reddit
([obsidian-clipper#1008](https://github.com/obsidianmd/obsidian-clipper/issues/1008)).

## Vault

`vaults` and every template's `vault` name the vault `notes`. Without a name, clips go to
whichever vault Obsidian opened last. Each machine's vault must be called `notes`, which
is the checkout's folder name.

## Interpreter (the recipe template only)

The recipe template asks a model for `protein`, `dinner`, `leftovers` and the
`## At a Glance` table (the vault's `docs/recipe-notes.md`), with weights in grams. `settings.json`
turns the Interpreter on with **Automatically run**, a Custom provider named `Flash`
(Base URL `https://api.deepseek.com/v1/chat/completions`) and model `deepseek-v4-flash`
as the default. Add the API key after each import. The key lives only in the browser's
storage; never commit it.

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
- **`topics:` and `tags:` are written empty (null), not `[]`.** Recipes start with
  `topics: [[index-recipes]]`. The vault's Unfiled view
  counts both as unfiled.
- **Reddit's `published`** falls back to an attribute on new Reddit's post element when
  the page has no published date. Check it on a real clip.
