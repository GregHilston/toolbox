#!/usr/bin/env bash
# Writes macOS memory-pressure metrics for the node_exporter textfile collector.
# node_exporter's darwin "swapped_in" counter is really page-ins (file reads, such as
# oMLX mmapping model weights), so it reads high even when nothing swaps. The true
# swap traffic comes from vm_stat, and the kernel's own verdict from sysctl. Also counts
# oMLX's prefill throttling, its first reaction to a full machine, and each app's
# footprint, with and without compressed pages. Run every 60s.
set -euo pipefail
IFS=$'\n\t'

TEXTFILE_DIR="${NODE_EXPORTER_TEXTFILE_DIR:-$HOME/.local/state/node_exporter}"
OMLX_LOG="${OMLX_LOG:-$HOME/Library/Logs/omlx.log}"
PYTHON="${MAC_MEMORY_PYTHON:-/usr/bin/python3}"
mkdir -p "$TEXTFILE_DIR"
OUT="$TEXTFILE_DIR/memory.prom"
TMP="$OUT.$$"
trap 'rm -f "$TMP"' EXIT

# A hung step must not hold the counters.
bounded() { perl -e 'alarm shift; exec @ARGV or exit 127' "${MAC_MEMORY_STEP_TIMEOUT:-5}" "$@"; }

vm="$(vm_stat)"
page="$(printf '%s\n' "$vm" | sed -n 's/.*page size of \([0-9]*\) bytes.*/\1/p')"
count() { printf '%s\n' "$vm" | awk -v k="$1" '$0 ~ "^"k":" {gsub(/\./, "", $NF); print $NF}'; }
swapins=$(( $(count Swapins) * page ))
swapouts=$(( $(count Swapouts) * page ))
level="$(bounded sysctl -n kern.memorystatus_vm_pressure_level || true)"
free_pct="$(bounded memory_pressure -Q 2>/dev/null | sed -n 's/.*percentage: \([0-9]*\)%.*/\1/p' || true)"
throttled=0
[ -f "$OMLX_LOG" ] && throttled="$(bounded grep -c adaptive_prefill_throttle "$OMLX_LOG" || true)"

# top's MEM is the phys footprint: it counts Metal buffers and the
# OrbStack VM, which RSS misses. Grouped by app, so a pid's restart keeps its series.
# Listed first: a later exit keeps its name.
# A cut-off list would give wrong totals.
job_list="$(bounded launchctl list 2>/dev/null)" || job_list=""
procs="$(bounded ps -axo pid=,ppid=,comm= 2>/dev/null)" || procs=""
top_out="$(bounded top -l 1 -stats pid,mem,cmprs 2>/dev/null)" || top_out=""

# top rounds big sizes to whole GiB.
exact="$(printf '%s\n' "$top_out" | awk '$1 ~ /^[0-9]+$/ && $2 ~ /G/ {print $1}' |
  bounded "$PYTHON" -I -S -c '
import ctypes, sys

libproc = ctypes.CDLL("/usr/lib/libproc.dylib")
buf = ctypes.create_string_buffer(96)  # rusage_info_v0
for pid in map(int, sys.stdin):
    if libproc.proc_pid_rusage(pid, 0, buf) == 0:
        print(pid, ctypes.c_uint64.from_buffer(buf, 72).value)  # ri_phys_footprint
' 2>/dev/null || true)"

by_app="$(awk '
  function bytes(s,   u) {
    sub(/[+-]$/, "", s); u = substr(s, length(s))
    return substr(s, 1, length(s) - 1) * (u == "G" ? 1073741824 : u == "M" ? 1048576 : u == "K" ? 1024 : 1)
  }
  src == "launchd" {
    # application.* labels change on every launch.
    label = $0; sub(/^[^\t]*\t[^\t]*\t/, "", label)
    if ($1 ~ /^[0-9]+$/ && label !~ /^application\./) { sub(/^org\.nixos\./, "", label); job[$1] = label }
    next
  }
  src == "ps" && NF {
    pid = $1; parent = $2; sub(/^ *[0-9]+ +[0-9]+ /, ""); c = $0
    if (c ~ /\/claude\/versions\//) g = "claude"
    else if (match(c, /[^\/]+\.app\//)) g = substr(c, RSTART, RLENGTH - 5)
    else { n = split(c, p, "/"); g = p[n] }
    if (g ~ /^(python.*|Python|node|-?(ba|z|da|k|c|tc|fi)?sh)$/)
      g = pid in job ? job[pid] : parent in job ? job[parent] : g
    gsub(/["\\]/, "", g); app[pid] = g; next
  }
  src == "exact" { exact[$1] = $2; next }
  $1 in app {
    m = $1 in exact ? exact[$1] : bytes($2)
    u = m - bytes($3)
    mem[app[$1]] += m
    uncompressed[app[$1]] += u > 0 ? u : 0
  }
  function family(name, help, v,   k) {
    printf "# HELP %s %s\n# TYPE %s gauge\n", name, help, name
    for (k in v) printf "%s{app=\"%s\"} %.0f\n", name, k, v[k]
  }
  END {
    if (!length(mem)) exit
    all["other"] = 0; live["other"] = 0
    for (g in mem) {
      k = mem[g] >= 52428800 ? g : "other"
      all[k] += mem[g]; live[k] += uncompressed[g]
    }
    family("mac_process_memory_bytes", "Phys footprint (top MEM) summed per app; apps under 50 MB are other.", all)
    family("mac_process_uncompressed_bytes", "Estimated footprint without compressed pages (MEM minus CMPRS), not an exact resident size.", live)
  }' src=launchd <(printf '%s\n' "$job_list") \
     src=ps <(printf '%s\n' "$procs") \
     src=exact <(printf '%s\n' "$exact") \
     src=top <(printf '%s\n' "$top_out") || true)"

{
  [ -n "$level" ] && {
    echo "# HELP mac_memory_pressure_level Kernel memory pressure: 1 normal, 2 warning, 4 critical."
    echo "# TYPE mac_memory_pressure_level gauge"
    echo "mac_memory_pressure_level ${level}"
  }
  echo "# HELP mac_memory_swapins_bytes_total Bytes swapped in since boot (vm_stat Swapins)."
  echo "# TYPE mac_memory_swapins_bytes_total counter"
  echo "mac_memory_swapins_bytes_total ${swapins}"
  echo "# HELP mac_memory_swapouts_bytes_total Bytes swapped out since boot (vm_stat Swapouts)."
  echo "# TYPE mac_memory_swapouts_bytes_total counter"
  echo "mac_memory_swapouts_bytes_total ${swapouts}"
  [ -n "$free_pct" ] && {
    echo "# HELP mac_memory_free_percent System-wide free memory percentage (memory_pressure)."
    echo "# TYPE mac_memory_free_percent gauge"
    echo "mac_memory_free_percent ${free_pct}"
  }
  [ -n "$throttled" ] && {
    echo "# HELP omlx_prefill_throttled_total Prefill throttle lines in oMLX's log; resets when the log does."
    echo "# TYPE omlx_prefill_throttled_total counter"
    echo "omlx_prefill_throttled_total ${throttled}"
  }
  [ -n "$by_app" ] && printf '%s\n' "$by_app"
} > "$TMP"
mv -f "$TMP" "$OUT"
