#!/usr/bin/env bash
# DESTRUCTIVE write-then-read speed test of one SSD: wipes its first 40 GiB.
#
# Usage: ssd-writetest.sh SERIAL   (the drive's full serial, as ssd-check.sh prints it)
# Only a USB disk whose kernel and drive serial both match, typed twice, is touched.
# Reports go to ~/ssd-check-reports/<model>-<serial>-write-<time>/.
set -euo pipefail
IFS=$'\n\t'

if [[ ${1:-} == -h || ${1:-} == --help ]]; then
  sed -n '2,/^set -euo/p' "$0" | sed '$d; s/^# \{0,1\}//'
  exit 0
fi

tools_link=${XDG_CACHE_HOME:-$HOME/.cache}/ssd-check/tools
if [[ $EUID -ne 0 ]]; then
  mkdir -p "${tools_link%/*}"
  # -o roots the paths so auto-GC can't delete them mid-run.
  mapfile -t outs < <(nix build -o "$tools_link" --print-out-paths nixpkgs#smartmontools nixpkgs#fio nixpkgs#jq.bin)
  tools=""
  for o in "${outs[@]}"; do
    if [[ -d $o/bin ]]; then tools+="$o/bin:"; fi
  done
  exec sudo env PATH="${tools}/run/wrappers/bin:/run/current-system/sw/bin" bash "$(readlink -f "$0")" "$@"
fi

die() { echo "ssd-writetest: $*" >&2; exit 1; }
[[ -n ${SUDO_USER:-} ]] || die "run as yourself, not as root"
for c in smartctl fio jq; do
  command -v "$c" >/dev/null || die "$c missing: run as yourself, not under sudo"
done
want=${1:-}
[[ -n $want ]] || die "usage: ssd-writetest.sh SERIAL"
# Awk compares numeric-looking fields as numbers; force strings.

# Only a USB disk whose kernel serial matches; internal pool disks are never USB.
mapfile -t hits < <(lsblk -dnpo NAME,TRAN,SERIAL | awk -v s="$want" '$2=="usb" && $3""==s"" {print $1}')
[[ ${#hits[@]} -eq 1 ]] || die "no single USB disk with serial $want"
dev=${hits[0]}


info=$(smartctl -j -i "$dev" || true)
[[ $(jq -r '.serial_number // ""' <<<"$info") == "$want" ]] || die "drive itself doesn't report serial $want"
[[ $(jq -r '.user_capacity.bytes // 0' <<<"$info") == "$(lsblk -bdno SIZE "$dev")" ]] ||
  die "kernel size is stale: replug the adapter's USB cable"
model=$(jq -r '.model_name // "unknown"' <<<"$info")
# A USB reset mid-run can hand this name to another disk.
verify() {
  local mounts parts holders p
  [[ -b $dev && $(lsblk -dno TRAN,SERIAL "$dev" | tr -s ' ') == "usb $want" &&
    $( { smartctl -j -i "$dev" || true; } | jq -r '.serial_number // ""') == "$want" ]] ||
    die "$dev changed identity; stopped"
  mounts=$(lsblk -nro MOUNTPOINTS "$dev") || die "lsblk failed on $dev"
  [[ -z $mounts ]] || die "$dev has a mounted partition or swap"
  parts=$(lsblk -nrpo NAME "$dev") || die "lsblk failed on $dev"
  for p in $parts; do
    holders=$(ls -A "/sys/class/block/${p##*/}/holders") || die "can't read holders of $p"
    [[ -z $holders ]] || die "$p is held by another device"
  done
}
verify

lsblk -o NAME,SIZE,MODEL,SERIAL,FSTYPE,LABEL "$dev"
read -rp "ERASE $model $want ($dev)? Type the serial again: " again
[[ $again == "$want" ]] || die "stopped"

user_home=$(getent passwd "$SUDO_USER" | cut -d: -f6)
out="$user_home/ssd-check-reports/${model// /_}-${want}-write-$(date +%Y%m%d-%H%M%S)"
mkdir -p "$out"
trap 'chown -R "$SUDO_USER": "$user_home/ssd-check-reports"' EXIT

run() { # name rw bs iodepth extra...
  local name=$1 rw=$2 bs=$3 qd=$4; shift 4
  verify
  fio --name="$name" --filename="$dev" --direct=1 --rw="$rw" --bs="$bs" --iodepth="$qd" \
    --ioengine=libaio --size=40G --allow_file_create=0 "$@" --output-format=json --output="$out/fio-$name.json" || die "fio $name failed; see $out/fio-$name.json"
}
echo "ssd-writetest: sequential write, up to 40 GiB or 150 s, past the SLC cache"
run seqwrite write 1M 8 --runtime=150 --write_bw_log="$out/seqwrite" --log_avg_msec=1000
echo "ssd-writetest: 4K random write QD32, 30 s"
run randwrite randwrite 4k 32 --runtime=30 --time_based
echo "ssd-writetest: 4K random read of written data, QD32 20 s, QD1 10 s"
run randread32 randread 4k 32 --runtime=20 --time_based
run randread1 randread 4k 1 --runtime=10 --time_based

f() { jq -r "$2" "$out/fio-$1.json" 2>/dev/null || echo "-"; }
bw=$(compgen -G "$out/seqwrite_bw*.log" | head -1 || true)
{
  echo "drive         $model $want ($dev)"
  echo "seq write     $(f seqwrite '.jobs[0].write.bw_bytes / 1e6 | floor') MB/s average over $(f seqwrite '.jobs[0].write.io_bytes / 1073741824 | floor') GiB"
  if [[ -n $bw ]]; then
    echo "seq write MB/s per 10 s: $(awk -F, '{s+=$2; n++} n==10 {printf "%d ", s/10*1.024/1000; s=0; n=0}' "$bw")"
  fi
  echo "4K rand write $(f randwrite '.jobs[0].write.iops | floor') IOPS QD32, p99 $(f randwrite '.jobs[0].write.clat_ns.percentile["99.000000"] / 1000 | floor') us"
  echo "4K rand read  $(f randread32 '.jobs[0].read.iops | floor') IOPS QD32"
  echo "4K rand read  $(f randread1 '.jobs[0].read.iops | floor') IOPS QD1, p99 $(f randread1 '.jobs[0].read.clat_ns.percentile["99.000000"] / 1000 | floor') us"
  echo "errors        $(f seqwrite '.jobs[0].error') / $(f randwrite '.jobs[0].error') / $(f randread32 '.jobs[0].error') / $(f randread1 '.jobs[0].error')"
} | tee "$out/summary.txt"
