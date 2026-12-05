#!/usr/bin/env bash
# Rerun the llama.cpp ubatch benchmark on bree: ub 4096 vs ub 2048 vs the service's flags.
# Run with sudo after enabling XMP: it stops llama-cpp (the bench needs the GPU) and
# restarts it on exit. Method and 2133 MT/s baseline: notes `qwen4-llama-cpp-tuning-bree`.
set -euo pipefail
IFS=$'\n\t'

[ "$(id -u)" = 0 ] || { echo "run with sudo" >&2; exit 1; }
here=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)
tag="${TAG:-xmp-$(date +%m%d-%H%M)}"
tests="${TESTS:-dec,pp8k,pp32k}"
export QBENCH_DIR="${QBENCH_DIR:-/tmp/qbench}"
mkdir -p "$QBENCH_DIR"

echo "== RAM speed (baseline before XMP: 2133 MT/s) =="
if command -v dmidecode >/dev/null; then dmi=(dmidecode)
else dmi=(nix shell nixpkgs#dmidecode -c dmidecode); fi
"${dmi[@]}" -t memory 2>/dev/null | grep -E "^\s+(Speed|Configured Memory Speed):" | sort | uniq -c \
  || echo "dmidecode unavailable; check the BIOS or 'sudo dmidecode -t memory'"

command -v python3 >/dev/null || { echo "python3 not on root's PATH; try sudo env PATH=\"\$PATH\" $0" >&2; exit 1; }
was_active=0
systemctl is-active --quiet llama-cpp && was_active=1
restart() { if [ "$was_active" = 1 ]; then systemctl start --no-block llama-cpp; fi; }
trap restart EXIT
trap 'exit 130' INT TERM
systemctl stop llama-cpp

# Flags after -- append to the service's base flags; later wins.
python3 "$here/qbench.py" "$tag-current" "$tests" -- -b 4096 -ub 4096 --spec-draft-n-ubatch 512
python3 "$here/qbench.py" "$tag-ub2048" "$tests" -- -b 2048 -ub 2048 --spec-draft-n-ubatch 512
python3 "$here/qbench.py" "$tag-ub4096-nodraft" "$tests" -- -b 4096 -ub 4096

echo "== Results (3 runs each, means); 2133 MT/s reference: current 34.5 decode / 1208 pp8k =="
python3 "$here/qbench.py" --summary "$tag"
