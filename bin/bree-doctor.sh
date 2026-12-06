#!/usr/bin/env bash
# Post-switch health check for bree: read-only, no sudo, prints a PASS/FAIL/N/A table.
#
# A check is FAIL only when the state is certainly wrong; a missing precondition
# (no graphical session, unit not deployed yet) is N/A. Never restarts anything.
set -euo pipefail
IFS=$'\n\t'

if [ "$(hostname)" != bree ]; then
  echo "bree-doctor: run this on bree" >&2
  exit 2
fi

# Non-interactive ssh has a short PATH.
PATH="$PATH:/run/current-system/sw/bin:/run/wrappers/bin:/etc/profiles/per-user/$USER/bin"

rows=()
steps=()
fails=0

# add STATUS NAME DETAIL [NEXT STEP]
add() {
  rows+=("$1|$2|$3")
  if [ "$1" = FAIL ]; then
    fails=$((fails + 1))
    if [ -n "${4:-}" ]; then steps+=("$2: $4"); fi
  fi
}

active() { systemctl --user is-active --quiet "$1" 2>/dev/null; }
http_code() { curl -s -o /dev/null -m 5 -w '%{http_code}' "$@" 2>/dev/null || true; }

# --- system -----------------------------------------------------------------
gen=$(readlink -f /run/current-system)
gen_date="date unknown"
for l in /nix/var/nix/profiles/system-*-link; do
  if [ "$(readlink -f "$l")" = "$gen" ]; then
    gen_date="built $(stat -c %y "$l" | cut -c1-16), ${l##*/profiles/}"
  fi
done
staged=$(readlink -f /nix/var/nix/profiles/system)
if [ "$gen" = "$staged" ]; then
  add PASS "generation" "running the latest staged generation ($gen_date)"
else
  add N/A "generation" "a newer one is staged; reboot to run it (running: $gen_date)"
fi

failed=$(systemctl --failed --no-legend --plain 2>/dev/null | awk '{print $1}' | paste -sd' ' -)
if [ -z "$failed" ]; then
  add PASS "failed units (system)" "none"
else
  add FAIL "failed units (system)" "$failed" "systemctl status $failed"
fi

if systemctl --user show-environment >/dev/null 2>&1; then
  failed=$(systemctl --user --failed --no-legend --plain 2>/dev/null | awk '{print $1}' | paste -sd' ' -)
  if [ -z "$failed" ]; then
    add PASS "failed units (user)" "none"
  else
    add FAIL "failed units (user)" "$failed" "systemctl --user status $failed"
  fi
else
  add N/A "failed units (user)" "no user manager reachable"
fi

avail_kb=$(df -Pk / | awk 'NR==2 {print $4}')
used_pct=$(df -P / | awk 'NR==2 {print $5}')
min_free=$(nix show-config 2>/dev/null | awk '$1=="min-free" {print $3}')
avail_gb=$((avail_kb / 1024 / 1024))
if [ -z "$min_free" ] || [ "$min_free" = 0 ]; then
  add FAIL "disk / min-free" "$used_pct used, ${avail_gb} GB free, min-free unset" "min-free should be 20 GB (upkeep.nix); switch to main"
elif [ "$avail_gb" -lt 5 ]; then
  add FAIL "disk / min-free" "$used_pct used, only ${avail_gb} GB free (min-free $((min_free / 1073741824)) GB)" "nh clean --keep 3 --keep-since 3d (or delete old games/models)"
else
  add PASS "disk / min-free" "$used_pct used, ${avail_gb} GB free, min-free $((min_free / 1073741824)) GB"
fi

res=$(systemctl show nh-clean.service -p Result --value 2>/dev/null || true)
ran=$(systemctl show nh-clean.service -p ExecMainExitTimestamp --value 2>/dev/null || true)
if [ -z "$ran" ]; then
  add N/A "nh clean" "has not run since boot (weekly, Sun 03:30)"
elif [ "$res" = success ]; then
  add PASS "nh clean" "last run $ran"
else
  add FAIL "nh clean" "last run $ran: $res" "journalctl -u nh-clean -e"
fi

# --- llama-cpp --------------------------------------------------------------
if systemctl is-active --quiet llama-cpp; then
  code=$(http_code localhost:8080/health)
  if [ "$code" = 200 ]; then
    add PASS "llama-cpp" "active, /health 200"
  elif [ "$code" = 503 ]; then
    add N/A "llama-cpp" "still loading the model; rerun in a minute"
  else
    add FAIL "llama-cpp" "active, /health ${code:-none}" "journalctl -u llama-cpp -e (it loads for a minute after start)"
  fi
  if systemctl cat llama-cpp 2>/dev/null | grep -q -- 'api-key'; then
    code=$(http_code localhost:8080/v1/models)
    if [ "$code" = 401 ]; then
      add PASS "llama-cpp api key" "/v1/models 401 without key"
    else
      add FAIL "llama-cpp api key" "/v1/models ${code:-none} without key, want 401" "check the unit's api-key flag"
    fi
  else
    add N/A "llama-cpp api key" "unit takes no key yet (#202)"
  fi
elif systemctl is-failed --quiet llama-cpp; then
  add FAIL "llama-cpp" "failed" "journalctl -u llama-cpp -e; llm on"
elif [ -e /var/lib/llm/hold ]; then
  add N/A "llama-cpp" "held off (llm off) until the next 20:00"
else
  add N/A "llama-cpp" "stopped; llm-auto starts it hourly outside 20:00-23:00 (journalctl -u llm-auto | grep llm:)"
fi
if systemctl is-active --quiet llm-auto.timer && systemctl is-active --quiet llm-evening.timer; then
  add PASS "llm timers" "llm-auto and llm-evening active"
else
  add FAIL "llm timers" "llm-auto or llm-evening inactive" "systemctl list-timers 'llm-*'"
fi

# --- gamemode ---------------------------------------------------------------
if id -nG | tr ' ' '\n' | grep -qx gamemode; then
  add PASS "gamemode group" "$USER is a member"
else
  add FAIL "gamemode group" "$USER is not in gamemode" "switch to main, then log out and in"
fi
if ! command -v gamemoded >/dev/null; then
  add FAIL "gamemoded" "not installed" "programs.gamemode.enable"
elif active gamemoded; then
  add PASS "gamemoded" "user service active"
else
  add PASS "gamemoded" "installed, starts on D-Bus demand"
fi
if systemctl --user cat steam-gamemode >/dev/null 2>&1; then
  if active steam-gamemode; then
    add PASS "steam-gamemode" "user service active"
  else
    add N/A "steam-gamemode" "unit present, no graphical session"
  fi
else
  add FAIL "steam-gamemode" "user unit missing" "switch to main (llm.nix)"
fi

# --- sunshine, sddm ---------------------------------------------------------
if active plasma-workspace.target; then
  if active sunshine; then
    add PASS "sunshine" "user service active in Plasma"
  else
    add FAIL "sunshine" "inactive in a Plasma session" "systemctl --user status sunshine"
  fi
else
  add N/A "sunshine" "no Plasma session"
fi

# --- keyd, handy ------------------------------------------------------------
if ! systemctl is-active --quiet keyd; then
  add FAIL "keyd" "$(systemctl is-active keyd || true)" "systemctl status keyd"
elif grep -qE '^capslock *= *f18$' /etc/keyd/*.conf 2>/dev/null; then
  add PASS "keyd" "active, Caps Lock -> F18"
else
  add FAIL "keyd" "active, Caps Lock mapping missing" "check /etc/keyd/default.conf"
fi

if ! active graphical-session.target; then
  add N/A "handy" "no graphical session"
elif ! active handy && ! pgrep -f '/bin/handy$' >/dev/null; then
  add FAIL "handy" "not running" "systemctl --user status handy"
else
  add PASS "handy" "running"
  settings=$HOME/.local/share/com.pais.handy/settings_store.json
  base=""
  if [ -f "$settings" ] && command -v python3 >/dev/null; then
    base=$(python3 - "$settings" <<'PY' 2>/dev/null || true
import json, sys
d = json.load(open(sys.argv[1]))
s = d.get("settings", d)
pid = s.get("post_process_provider_id")
if s.get("post_process_enabled"):
    for p in s.get("post_process_providers", []):
        if p.get("id") == pid:
            print(p.get("base_url", ""))
PY
)
  fi
  if [ -z "$base" ]; then
    add N/A "handy llm endpoint" "post-processing off or no base URL found"
  else
    code=$(http_code "${base%/}/models")
    # 401 still proves the server answers; only no answer is a failure.
    if [ -n "$code" ] && [ "$code" != 000 ]; then
      add PASS "handy llm endpoint" "$base answers ($code)"
    elif ! systemctl is-active --quiet llama-cpp; then
      add N/A "handy llm endpoint" "llama-cpp stopped (llm off or evening); Handy types raw text"
    else
      add FAIL "handy llm endpoint" "$base unreachable" "llm on, or fix Handy's base URL"
    fi
  fi
fi

# --- xpadneo ----------------------------------------------------------------
if ! modinfo hid_xpadneo >/dev/null 2>&1; then
  # modprobe reads the booted system's modules.
  if compgen -G "/run/current-system/kernel-modules/lib/modules/*/updates/hid-xpadneo.ko*" >/dev/null; then
    add FAIL "xpadneo" "in the new system, not the booted one" "reboot"
  else
    add FAIL "xpadneo" "module not available" "switch to main (hardware.xpadneo)"
  fi
elif grep -qiE 'xbox|x-box' /proc/bus/input/devices 2>/dev/null; then
  if lsmod | grep -q '^hid_xpadneo'; then
    add PASS "xpadneo" "available, loaded for the connected pad"
  else
    add FAIL "xpadneo" "pad connected but module not loaded" "reconnect the pad; dmesg | grep xpadneo"
  fi
else
  add PASS "xpadneo" "module available (no Xbox pad connected)"
fi

# --- tools, ssh, network ----------------------------------------------------
missing=""
for t in hyperfine watchexec glow xh jless nvtop nix-tree duf gping trip localsend_app; do
  command -v "$t" >/dev/null || missing="$missing $t"
done
if [ -z "$missing" ]; then
  add PASS "tools (#208)" "all 11 on PATH"
else
  add FAIL "tools (#208)" "missing:$missing" "switch to main"
fi

if [ -S "$HOME/.1password/agent.sock" ]; then
  add PASS "1Password ssh agent" "socket present"
else
  add FAIL "1Password ssh agent" "no socket" "1Password > Settings > Developer > Use the SSH agent"
fi

if command -v mosh-server >/dev/null; then
  add PASS "mosh-server" "on PATH"
else
  add FAIL "mosh-server" "not on PATH" "programs.mosh.enable"
fi
if tailscale ip -4 >/dev/null 2>&1; then
  add PASS "tailscale" "up ($(tailscale ip -4 | head -n1))"
else
  add FAIL "tailscale" "not up" "tailscale up"
fi

# --- specialisations, hyprland ----------------------------------------------
specs=$(find /run/current-system/specialisation -mindepth 1 -maxdepth 1 -printf '%f ' 2>/dev/null | sed 's/ $//' || true)
if [ -n "$specs" ]; then
  add PASS "specialisations" "$(echo "$specs" | wc -w) ($(echo "$specs" | tr ' ' ','))"
else
  add FAIL "specialisations" "none in this generation" "switch to main (rices.nix)"
fi
if [ -e /run/current-system/sw/share/wayland-sessions/hyprland.desktop ]; then
  add PASS "hyprland session" "hyprland.desktop present"
else
  add FAIL "hyprland session" "no hyprland.desktop" "switch to main (hyprland.nix)"
fi

# --- restic -----------------------------------------------------------------
unit=$(systemctl list-unit-files 'restic-backups-*.service' --no-legend --plain 2>/dev/null | awk 'NR==1 {print $1}' || true)
if [ -z "$unit" ]; then
  add N/A "restic backup" "no restic unit yet (#200)"
else
  res=$(systemctl show "$unit" -p Result --value)
  ran=$(systemctl show "$unit" -p ExecMainExitTimestamp --value)
  if [ -z "$ran" ]; then
    add N/A "restic backup" "$unit has not run since boot"
  elif [ "$res" = success ]; then
    add PASS "restic backup" "last run $ran"
  else
    add FAIL "restic backup" "last run $ran: $res" "journalctl -u $unit -e"
  fi
fi

# --- report -----------------------------------------------------------------
pass=0 na=0
for r in "${rows[@]}"; do
  case "${r%%|*}" in PASS) pass=$((pass + 1)) ;; N/A) na=$((na + 1)) ;; esac
done

printf '%-5s  %-22s  %s\n' STATE CHECK DETAIL
for r in "${rows[@]}"; do
  IFS='|' read -r s n d <<<"$r"
  printf '%-5s  %-22s  %s\n' "$s" "$n" "$d"
done
printf '\n%d pass, %d fail, %d n/a\n' "$pass" "$fails" "$na"

if [ "${#steps[@]}" -gt 0 ]; then
  printf '\nNext steps:\n'
  for s in "${steps[@]}"; do printf '  - %s\n' "$s"; done
fi

[ "$fails" -eq 0 ]
