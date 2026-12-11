# zellij reminders, until the keys stick. `zjhelp` prints the sheet on demand,
# `touch ~/.hide-zj-motd` silences the automatic ones, deleting this block ends
# it for good.
#
# Above p10k's preamble on purpose: instant prompt redirects stdout until the
# first prompt expansion, so anything printed below there is swallowed and
# reported back as "console output during zsh initialization".
zjhelp() {
  print -- "
  \e[1mzellij\e[0m — prefix is \e[1mCtrl-b\e[0m, same as tmux

  \e[2msessions, from the shell\e[0m
    zj <name>       start or resume        zj          list
    zjk <name>      kill                   Ctrl-b d    detach

  \e[2mCtrl-b, then\e[0m
    c  new tab        &  close tab       n / p  next / prev tab
    1-9 go to tab     Tab  last tab      ,  rename tab
    %  split right    \"  split down      x  close pane
    z  zoom           o  cycle pane      {  }  rotate pane
    [  scroll back    s  session picker  !  break pane out

  \e[2mno prefix\e[0m
    Alt-hjkl  focus pane / tab    Alt-n  new pane    Alt-f  floating
    Alt-+ -   resize              Alt-i o  move tab

  \e[2mclipboard\e[0m
    drag to select — copy_command puts it on the clipboard

  \e[2minside nvim, git, fzf\e[0m \e[2m— autolock parks you in Locked mode\e[0m
    Ctrl-b and the Alt keys still reach zellij.
    \e[1mAlt-z\e[0m unlocks for real; Ctrl-g re-locks 0.3s later.
"
}

# FluidVoice keys; before zellij's seen-marker exists.
if [[ -o interactive && -d /Applications/FluidVoice.app && ! -f ~/.hide-fv-motd ]]; then
  [[ -n $ZELLIJ && -f ${TMPDIR:-/tmp}/.zj-motd-$ZELLIJ_SESSION_NAME ]] ||
    print -- "  \e[2mvoice\e[0m   \e[1mCaps\e[0m dictate (tap = hands-free) · \e[1m⇧Caps\e[0m command · \e[1m⌥Caps\e[0m write · \e[1mEsc\e[0m cancel"
fi

if [[ -o interactive && ! -f ~/.hide-zj-motd ]]; then
  if [[ -z $ZELLIJ ]]; then
    print -- "  \e[2mzellij\e[0m  \e[1mzj <name>\e[0m start or resume · \e[1mzj\e[0m list · \e[1mzjk <name>\e[0m kill"
  elif [[ -n $ZELLIJ ]]; then
    # Every pane is a new shell.
    _zj_seen=${TMPDIR:-/tmp}/.zj-motd-$ZELLIJ_SESSION_NAME
    [[ -f $_zj_seen ]] || { : > $_zj_seen; zjhelp; }
    unset _zj_seen
  fi
fi

# Enable Powerlevel10k instant prompt. Should stay close to the top of ~/.zshrc.
# Initialization code that may require console input (password prompts, [y/n]
# confirmations, etc.) must go above this block; everything else may go below.
if [[ -r "${XDG_CACHE_HOME:-$HOME/.cache}/p10k-instant-prompt-${(%):-%n}.zsh" ]]; then
  source "${XDG_CACHE_HOME:-$HOME/.cache}/p10k-instant-prompt-${(%):-%n}.zsh"
fi

# Path to your oh-my-zsh installation.
export ZSH=~/.oh-my-zsh

# Theme
ZSH_THEME="powerlevel10k/powerlevel10k"

# Uncomment the following line to use case-sensitive completion.
# CASE_SENSITIVE="true"

# Uncomment the following line to use hyphen-insensitive completion. Case
# sensitive completion must be off. _ and - will be interchangeable.
# HYPHEN_INSENSITIVE="true"

# Auto-correction
ENABLE_CORRECTION="true"
# Glob pattern of words to skip correction for; extend with (pi|other|words).
# CORRECT_IGNORE covers command-word correction (`correct`); CORRECT_IGNORE_ALL
# covers `correct_all` (every word), which is what ENABLE_CORRECTION turns on —
# without the _ALL variant, `claude` still gets "corrected" to a nearby .claude dir.
CORRECT_IGNORE="(pi|claude)"
CORRECT_IGNORE_ALL="(pi|claude)"

# Show dots while waiting for completion
COMPLETION_WAITING_DOTS="true"

# History settings
# https://unix.stackexchange.com/a/273863/180341
HISTFILE="$HOME/.zsh_history"
HISTSIZE=100000
SAVEHIST=100000
setopt BANG_HIST                 # Treat the '!' character specially during expansion.
setopt EXTENDED_HISTORY          # Write the history file in the ":start:elapsed;command" format.
setopt INC_APPEND_HISTORY        # Write to the history file immediately, not when the shell exits.
setopt SHARE_HISTORY             # Share history between all sessions.
setopt HIST_EXPIRE_DUPS_FIRST    # Expire duplicate entries first when trimming history.
setopt HIST_IGNORE_DUPS          # Don't record an entry that was just recorded again.
setopt HIST_IGNORE_ALL_DUPS      # Delete old recorded entry if new entry is a duplicate.
setopt HIST_FIND_NO_DUPS         # Do not display a line previously found.
setopt HIST_IGNORE_SPACE         # Don't record an entry starting with a space.
setopt HIST_SAVE_NO_DUPS         # Don't write duplicate entries in the history file.
setopt HIST_REDUCE_BLANKS        # Remove superfluous blanks before recording entry.
setopt HIST_VERIFY               # Don't execute immediately upon history expansion.
setopt HIST_BEEP                 # Beep when accessing nonexistent history.

# Plugins
plugins=(git
  docker
  colored-man-pages
  colorize
  gh
  virtualenv
  pip
  python
  brew
  macos
  # zsh-syntax-highlighting: sourced directly in ~/.zshrc.local on nix machines
  # (nix pkg uses .zsh not .plugin.zsh, so oh-my-zsh plugin loader can't find it)
  zsh-autosuggestions
  web-search
  jsontools
  # dotenv: intentionally NOT loaded. It auto-sources a repo's .env on `cd` and
  # exports it, which shadows tool-loaded .env files (Next.js .env.local, Vite,
  # python-dotenv, `docker --env-file`) since shell env wins. Use direnv (.envrc)
  # per-project for opt-in, auto-unloading dir env instead.
)

source $ZSH/oh-my-zsh.sh

# oh-my-zsh misses these on bree's terminfo.
bindkey '^[[H' beginning-of-line '^[OH' beginning-of-line
bindkey '^[[F' end-of-line '^[OF' end-of-line

# VS Code shell integration (remote SSH and native terminal)
if [[ -n "$VSCODE_IPC_HOOK_CLI" ]] || [[ "$TERM_PROGRAM" == "vscode" ]]; then
  if command -v code &>/dev/null; then
    . "$(code --locate-shell-integration-path zsh 2>/dev/null)" 2>/dev/null || true
  fi
fi

# ── Environment ──────────────────────────────────────────────────────

HOSTNAME=$(hostname)

# npm global prefix used by nix activation (ccstatusline lives here)
path+=($HOME/.npm-global/bin(/N))

# Load toolbox secrets (generated by `just secrets` from 1Password)
# set -a auto-exports every variable so child processes (uv run, python, etc.) inherit them
if [[ -f "$TOOLBOX_HOME/nixos/secrets/.env" ]]; then
  set -a
  source "$TOOLBOX_HOME/nixos/secrets/.env"
  set +a
fi

# Editor
export VISUAL=nvim
export EDITOR="$VISUAL"

# Displays which virtual environment you're working on
export VIRTUAL_ENV_DISABLE_PROMPT=

# ── PATH additions ──────────────────────────────────────────────────

export PATH="$HOME/Apps:$PATH"

# NVM
export NVM_DIR="$HOME/.nvm"
[ -s "$NVM_DIR/nvm.sh" ] && \. "$NVM_DIR/nvm.sh"
[ -s "$NVM_DIR/bash_completion" ] && \. "$NVM_DIR/bash_completion"
# Also try brew-installed nvm (macOS)
if command -v brew &>/dev/null && [ -s "$(brew --prefix nvm)/nvm.sh" ]; then
  source "$(brew --prefix nvm)/nvm.sh"
fi

# Go
export PATH=$PATH:/usr/local/go/bin
export PATH=$PATH:$GOPATH/bin

# Poetry
export PATH="$PATH:$HOME/.poetry/bin"
export PATH="$PATH:$HOME/.local/share/pypoetry/venv/bin"

# pyenv
if command -v pyenv >/dev/null 2>&1; then
    export PYENV_ROOT="$HOME/.pyenv"
    if [[ ":$PATH:" != *":$PYENV_ROOT/bin:"* ]]; then
        export PATH="$PYENV_ROOT/bin:$PATH"
    fi
    eval "$(pyenv init --path)"
    if command -v pyenv virtualenv-init >/dev/null 2>&1; then
        eval "$(pyenv virtualenv-init -)"
    fi
fi

# direnv
# direnv-instant replaces the stock hook; loading both double-fires.
if command -v direnv-instant &>/dev/null; then
  eval "$(direnv-instant hook zsh)"
elif command -v direnv &>/dev/null; then
  eval "$(direnv hook zsh)"
fi

# uv / rustup — added by their installers, loads cargo/uv onto PATH
[ -f "$HOME/.local/bin/env" ] && . "$HOME/.local/bin/env"

# cargo install binaries (Homebrew Rust doesn't add this automatically)
export PATH="$HOME/.cargo/bin:$PATH"

# libpq (Postgres CLI tools)
if [ -d "/opt/homebrew/opt/libpq/bin" ]; then
  export PATH="/opt/homebrew/opt/libpq/bin:$PATH"
fi

# Screenlayout (xrandr scripts on Linux)
if [ -d "$HOME/.screenlayout" ]; then
  export PATH="$HOME/.screenlayout:$PATH"
fi

# ── Aliases ──────────────────────────────────────────────────────────

alias vim="nvim"
alias vi="nvim"
alias v="nvim"
alias e="exit"
alias c="clear"
alias lg="lazygit"
alias cat="bat"
alias htop="btop"
alias neofetch="neowofetch"
alias python='/usr/bin/python3'
alias audio="pavucontrol"

# pi against DeepSeek instead of the gateway's `local-small` default. Flash goes
# through the gateway, which tracks its spend; Pro is direct, since the gateway
# does not serve it, and needs DEEPSEEK_API_KEY, which `just secrets` injects
# everywhere except citadel.
# zsh aliases pass args through, so `pid -p 'hi'` and `pid @file.ts` both work.
# In-session you do not need them: Ctrl+P cycles models, /model picks.
alias pid='pi --provider deepseek --model deepseek-v4-pro'
alias pidf='pi --provider litellm --model cloud'
# subagent_* tools cost 2,691 tokens/request and are not in the default load
# (nixos/modules/programs/tui/pi.nix); this is how a session that wants them starts.
alias pi-subagents='pi -e ~/.pi/agent/npm/node_modules/pi-agent-suite/extensions/run-subagent/index.ts'

# zellij with tmux's muscle memory. `zj foo` attaches to session foo, creating
# it if it does not exist, so one verb covers both `tmux new -s foo` and
# `tmux a -t foo`. Bare `zj` lists sessions.
#
# tmux's verbs and target flags are stripped rather than rejected, so `zj new
# -s foo` and `zj a -t foo` land on the same place. (`${arr:#pat}` is zsh's
# "drop elements matching pat"; arrays are 1-indexed, unlike Python.)
zj() {
  emulate -L zsh
  local -a words=("$@")
  words=(${words:#(new|new-session|a|at|attach|-s|-t)})
  local name=$words[1]

  if [[ -z $name ]]; then
    zellij list-sessions
  elif [[ -n $ZELLIJ ]]; then
    # Already in a session: hand this client over. zellij refuses to nest, and
    # switch-session creates or resurrects the target the same way attach -c
    # does (it is what the session-manager's own new-session flow calls).
    zellij action switch-session "$name"
  else
    zellij attach --create "$name"
  fi
}

alias zjk='zellij kill-session'

# Serve ~/Git's repos to the Claude app from a background zellij session
# (bin/claude-rc.sh). `zj claude-rc` to watch, `zjk claude-rc` to stop.
# dungeon doesn't need this: launchd serves its repos all the time.
rc() {
  # A dead session resurrects its old layout. Refuses a running one.
  zellij delete-session claude-rc >/dev/null 2>&1
  # Inside zellij, --layout would add a tab to this session.
  env -u ZELLIJ -u ZELLIJ_SESSION_NAME -u ZELLIJ_PANE_ID \
    zellij --layout claude-rc attach --create-background claude-rc &&
    print "Claude Remote Control is serving. Stop it with: zjk claude-rc"
}

# Clipboard (pbcopy on macOS, xclip on Linux)
if [[ "$OSTYPE" == "darwin"* ]]; then
  alias clip="pbcopy <"
else
  alias clip="xclip -sel clip <"
fi

# ── Script aliases ───────────────────────────────────────────────────
# All scripts live in $TOOLBOX_HOME/bin (on PATH). These are convenience aliases.

alias git-all-history="git-all-history.sh"
alias git-commit-undo="git-commit-undo.sh"
alias youtube-to-audio="youtube-to-audio.sh"
alias search-string="search-string.sh"
alias search-file="search-file.sh"
alias docker-clear-containers="docker-clear-containers.sh"
alias docker-clear-images="docker-clear-images.sh"
alias docker-clear-volumes="docker-clear-volumes.sh"
alias docker-clear-networks="docker-clear-networks.sh"
alias localclaude="localclaude.sh"
alias difit="difit.sh"
alias gpr="git-pr.sh"
alias forecast='jira-forecast.py @$HOME/Git/notes/llm/forecast/q4.args'
alias forecast-diff='jira-forecast.py --diff $HOME/Git/notes/llm/forecast/snapshots'

# Claude Code in Docker with shared host auth and session history
# Bind-mounts the real ~/.claude (no named volume) and mounts ~/Git at its
# actual host path so project IDs match; builds the image on first run.
# Based on: https://code.claude.com/docs/en/devcontainer
# Reference: https://github.com/anthropics/claude-code/tree/main/.devcontainer
unalias claude-docker 2>/dev/null || true
claude-docker() {
  local image_name="my-claude-code:latest"
  local dockerfile_dir="$TOOLBOX_HOME/claude-code"
  local host_uid=$(id -u)
  local host_gid=$(id -g)

  # Build image if it doesn't exist
  if ! docker image ls | grep -q "$image_name"; then
    echo "Building Docker image: $image_name"
    docker build -t "$image_name" "$dockerfile_dir" || return 1
  fi

  # Claude Code encodes the working directory path into project identifiers.
  # To share sessions between host and container, they must see the SAME absolute path.
  # Mount ~/Git at its actual host location instead of /workspace so paths match.
  local host_pwd="$PWD"
  local git_home="$(cd "$HOME/Git" 2>/dev/null && pwd)"

  # Run Claude Code in container with shared history and host user
  # -v ~/.claude:/home/node/.claude: Bind mount host's ~/.claude (shared session history)
  # -v $git_home:$git_home: Mount ~/Git at its actual absolute path (preserves project ID)
  # -w $host_pwd: Set same working directory as host (ensures same project in Claude)
  # -u host_uid:host_gid: Run as host user (files created are owned by you)
  # -e HOME=/home/node: Set home directory (required when running with custom UID)
  docker run --rm -it \
    -v ~/.claude:/home/node/.claude \
    -v "$git_home:$git_home" \
    -w "$host_pwd" \
    -u "$host_uid:$host_gid" \
    -e HOME=/home/node \
    -e CLAUDE_CONFIG_DIR=/home/node/.claude \
    "$image_name" \
    code --dangerously-skip-permissions "$@"
}

# ── GitHub CLI ───────────────────────────────────────────────────────

alias ghpr="gh pr view --web"
alias ghprc="gh pr create --web"
alias ghprl="gh pr list"
alias ghis="gh issue view --web"
alias ghisc="gh issue create --web"
alias ghisl="gh issue list"
alias ghrepo="gh repo view --web"

# ── Git ──────────────────────────────────────────────────────────────

alias gdiff="git diff"
alias gshow="git show --ext-diff"
alias glog="git log --ext-diff -p"
alias dhtml="git diff --no-ext-diff HEAD | diff2html -i stdin"
alias dhtmls="git diff --no-ext-diff --cached | diff2html -i stdin"        # staged only
alias dhtmlside="git diff --no-ext-diff HEAD | diff2html -s side -i stdin" # side-by-side

# Capture the output of a command so it can be retrieved with ret
# https://stackoverflow.com/a/58598185/1983957
cap() {
    tee /tmp/capture.out
}

# Return the output of the most recent command that was captured by cap
ret() {
    command cat /tmp/capture.out
}

# ── Completions ──────────────────────────────────────────────────────

autoload bashcompinit && bashcompinit

# fzf
[ -f ~/.fzf.zsh ] && source ~/.fzf.zsh

# ngrok
# NOTE: do NOT `eval "$(ngrok completion)"` at interactive startup. A wedged
# ngrok binary (seen on dungeon) makes that call block forever, which hangs the
# whole shell mid-init so the prompt never finishes rendering. The completion is
# a nice-to-have; if you want it back, generate it once to a file and source
# that instead of invoking ngrok on every shell launch:
#   ngrok completion zsh > ~/.cache/ngrok-completion.zsh   # run manually, once
[ -f ~/.cache/ngrok-completion.zsh ] && source ~/.cache/ngrok-completion.zsh

# ── Powerlevel10k ────────────────────────────────────────────────────

# To customize prompt, run `p10k configure` or edit ~/.p10k.zsh.
[[ ! -f ~/.p10k.zsh ]] || source ~/.p10k.zsh

# ── Machine-local ────────────────────────────────────────────────────
# ~/.zshrc.local is generated by nix (nixos/modules/programs/tui/zsh/default.nix)
# and sourced here for nix-only additions. Safe no-op on non-nix machines.
[ -f ~/.zshrc.local ] && source ~/.zshrc.local
