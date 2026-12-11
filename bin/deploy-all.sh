#!/usr/bin/env bash
# Pull main and `just deploy` on each host in turn, then print one line per host.
# One at a time, so each sudo prompt has the terminal to itself.
# Usage: deploy-all.sh host...
set -uo pipefail

logs=/tmp/deploy-all-logs
mkdir -p "$logs"
cmd='cd ~/Git/toolbox && git pull --ff-only origin main && cd nixos && just deploy'
results=()

for host in "$@"; do
  echo
  echo "=== $host ==="
  if [ "$host" = "$(hostname -s)" ]; then
    bash -c "$cmd" 2>&1 | tee "$logs/$host.log"
  else
    # A dropped session also exits 255: probe first.
    if ! ssh -o ConnectTimeout=5 "$host" true; then
      results+=("UNREACHABLE $host")
      continue
    fi
    # -t: sudo needs a terminal.
    ssh -t -o ConnectTimeout=5 "$host" "$cmd" 2>&1 | tee "$logs/$host.log"
  fi
  case ${PIPESTATUS[0]} in
    0) results+=("OK          $host") ;;
    *) results+=("FAILED      $host   (log: $logs/$host.log)") ;;
  esac
done

echo
echo "=== Summary ==="
printf '%s\n' "${results[@]}"
[[ "${results[*]}" != *FAILED* ]]
