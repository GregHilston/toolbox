#!/usr/bin/env bash
# Read-only health and speed survey of one SATA SSD, internal or behind a USB adapter.
#
# Usage: ssd-check.sh [--force] [/dev/sdX]   (no device: offers the only USB disk)
# Run as yourself: it fetches smartmontools, fio and jq from nixpkgs, then re-runs
# itself under sudo. Reports go to ~/ssd-check-reports/<model>-<serial>-<time>/.
# Swap drives by unplugging the adapter's USB cable: a drive swapped behind a powered
# adapter keeps the old drive's size in the kernel, and the script refuses to run.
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

die() { echo "ssd-check: $*" >&2; exit 1; }
for c in smartctl fio jq; do
  command -v "$c" >/dev/null || die "$c missing: run as yourself, not under sudo"
done
[[ -n ${SUDO_USER:-} ]] || die "run as yourself, not as root"

force=0
[[ ${1:-} == --force ]] && { force=1; shift; }
dev=${1:-}
start=$(date +%s)

if [[ -z $dev ]]; then
  mapfile -t usb < <(lsblk -dnbpo NAME,TRAN,SIZE | awk '$2=="usb" && $3>0 {print $1}')
  if [[ ${#usb[@]} -eq 0 ]] && lsblk -dnbo TRAN,SIZE | grep -qE '^usb +0$'; then
    die "a USB adapter is attached but reports 0 bytes: it can't reach the drive (reseat it, or the adapter is failing)"
  fi
  [[ ${#usb[@]} -eq 1 ]] || die "found ${#usb[@]} USB disks; name one: ssd-check.sh /dev/sdX"
  dev=${usb[0]}
  ask=1
fi
dev=$(readlink -f "$dev")
[[ -b $dev && $(lsblk -dno TYPE "$dev") == disk ]] || die "$dev is not a whole disk"

# Refuse anything in use; pool members show no mountpoint, so check FSTYPE too.
mounts=$(lsblk -nro MOUNTPOINTS "$dev") || die "lsblk failed on $dev"
[[ -z $mounts ]] || die "$dev has a mounted partition or swap"
parts=$(lsblk -nrpo NAME "$dev") || die "lsblk failed on $dev"
for p in $parts; do
  holders=$(ls -A "/sys/class/block/${p##*/}/holders") || die "can't read holders of $p"
  [[ -z $holders ]] || die "$p is held by another device"
done
root_disk=$( { lsblk -nrpo PKNAME "$(findmnt -nro SOURCE /)" 2>/dev/null || true; } | head -1)
[[ $dev != "$root_disk" ]] || die "$dev holds /"
busy=$(lsblk -nro FSTYPE "$dev" | grep -xE 'zfs_member|linux_raid_member|LVM2_member|crypto_LUKS|ntfs' || true)
[[ -z $busy || $force -eq 1 ]] || die "$dev has a $(echo "$busy" | head -1) partition; --force if it's a spare"

# Only SAT: the older vendor passthroughs can disconnect or upset unknown bridges.
dtype=""
for t in auto sat sat,12; do
  if { timeout 20 smartctl -j -d "$t" -i "$dev" 2>/dev/null || true; } | jq -e '.smart_support.available' >/dev/null; then
    dtype=$t; break
  fi
done
[[ -n $dtype ]] || die "no SMART passthrough on $dev; try an internal SATA port"
sc() { smartctl -d "$dtype" "$@" "$dev" || true; }

info=$(sc -j -i)
model=$(jq -r '.model_name // "unknown"' <<<"$info")
serial=$(jq -r '.serial_number // "unknown"' <<<"$info")
# A drive swapped behind a powered bridge keeps the old disk's kernel size.
k_serial=$(lsblk -dno SERIAL "$dev" | tr -d ' ')
k_bytes=$(lsblk -bdno SIZE "$dev")
d_bytes=$(jq -r '.user_capacity.bytes // 0' <<<"$info")
[[ $k_serial == "$serial" && $k_bytes == "$d_bytes" ]] ||
  die "kernel sees $k_serial ($k_bytes B), drive is $serial ($d_bytes B): unplug the adapter's USB cable, wait 5 s, plug it back in"
if [[ ${ask:-0} -eq 1 ]]; then
  echo "drive: $model, serial $serial, $((d_bytes / 1000000000)) GB"
  lsblk -o NAME,SIZE,FSTYPE,LABEL "$dev"
  read -rp "Test this disk? [y/N] " ok
  [[ $ok == [yY] ]] || die "stopped"
fi
user_home=$(getent passwd "$SUDO_USER" | cut -d: -f6)
[[ -n $user_home ]] || die "no home for $SUDO_USER"
out="$user_home/ssd-check-reports/${model// /_}-${serial}-$(date +%Y%m%d-%H%M%S)"
mkdir -p "$out"
trap 'chown -R "$SUDO_USER": "$user_home/ssd-check-reports"' EXIT
echo "ssd-check: $dev ($model $serial) via -d $dtype -> $out"

lsblk -o NAME,SIZE,MODEL,SERIAL,TRAN,FSTYPE,LABEL "$dev" >"$out/lsblk.txt"
udevadm info -q property -n "$dev" | grep -E 'ID_BUS|ID_USB_DRIVER|ID_VENDOR_ID|ID_MODEL_ID|ID_PATH=' >"$out/udev.txt" || true
sc -x >"$out/smart-before.txt"
sc -j -x >"$out/smart-before.json"

fio_read() { # name rw bs iodepth seconds
  fio --name="$1" --filename="$dev" --readonly --direct=1 --rw="$2" --bs="$3" --iodepth="$4" \
    --offset=10% --ioengine=libaio --runtime="$5" --time_based --continue_on_error=read \
    --output-format=json --output="$out/fio-$1.json" || true
}
echo "ssd-check: sequential read, 20 s"; fio_read seq read 1M 8 20
echo "ssd-check: 4K random read QD32, 20 s"; fio_read rand32 randread 4k 32 20
echo "ssd-check: 4K random read QD1, 10 s"; fio_read rand1 randread 4k 1 10

[[ $(jq -r '.serial_number // ""' <<<"$(sc -j -i)") == "$serial" ]] || die "device renamed mid-run; rerun"
poll_min=$(sc -j -c | jq -r '.ata_smart_data.self_test.polling_minutes.short // 2')
echo "ssd-check: SMART short self-test (about $poll_min min)"
sc -t short >"$out/selftest-start.txt" 2>&1
for _ in $(seq $(( (poll_min + 1) * 12 ))); do
  sleep 5
  sc -j -c | jq -e '.ata_smart_data.self_test.status.value // 0 | . >= 240 and . < 256' >/dev/null || break
done

sc -x >"$out/smart-after.txt"
sc -j -x >"$out/smart-after.json"
journalctl -k --since "@$start" --no-pager -o short-monotonic >"$out/kernel.txt" 2>/dev/null || true

f="$out/smart-after.json"
attr() { jq -r --argjson id "$1" '[.ata_smart_attributes.table[]? | select(.id==$id) | .raw.value][0] // "-"' "$f"; }
norm() { jq -r --argjson id "$1" '[.ata_smart_attributes.table[]? | select(.id==$id) | .value][0] // "-"' "$f"; }
stat() { jq -r --arg n "$1" '[.ata_device_statistics.pages[]?.table[]? | select(.name==$n) | .value][0] // "-"' "$f"; }
j() { jq -r "$1" "$f"; }
fio_get() { jq -r "$2" "$out/fio-$1.json" 2>/dev/null || echo "-"; }
waf() {
  local nand host; nand=$(attr 233); host=$(attr 241)
  [[ $model == *Samsung* ]] && { echo "- (Samsung: 177 raw x capacity / host bytes)"; return; }
  [[ $nand =~ ^[0-9]+$ && $host =~ ^[0-9]+$ && $host -gt 0 ]] && awk -v n="$nand" -v h="$host" 'BEGIN{printf "%.2f\n", n/h}' || echo "-"
}
kdev=${dev##*/}
{
  echo "device        $dev via -d $dtype ($(grep -oP 'ID_USB_DRIVER=\K.*' "$out/udev.txt" || echo sata))"
  echo "model         $(j '.model_name // "-"')"
  echo "serial        $(j '.serial_number // "-"')"
  echo "firmware      $(j '.firmware_version // "-"')"
  echo "capacity      $(j '.user_capacity.bytes // 0 | . / 1e9 | floor') GB"
  echo "link          $(j '"\(.interface_speed.current.string // "-") of \(.interface_speed.max.string // "-")"')"
  echo "trim          $(j '.trim.supported // "-"')"
  echo "health        $(j 'if .smart_status.passed then "PASSED" elif .smart_status then "FAILED" else "-" end')"
  echo "power-on h    $(j '.power_on_time.hours // "-"')"
  echo "power cycles  $(j '.power_cycle_count // "-"')"
  echo "temp now/max  $(j '.temperature.current // "-"') / $(j '.temperature.lifetime_max // "-"') C"
  echo "endurance used $(stat 'Percentage Used Endurance Indicator') % (device stats)"
  echo "sectors written $(stat 'Logical Sectors Written') (device stats, x512 B)"
  echo "reported uncorr $(stat 'Number of Reported Uncorrectable Errors') (device stats)"
  echo "attr 5   reallocated       $(attr 5)"
  echo "attr 187 uncorrectable     $(attr 187)"
  echo "attr 196 realloc events    $(attr 196)"
  echo "attr 197 pending           $(attr 197)"
  echo "attr 198 offline uncorr    $(attr 198)"
  echo "attr 199 CRC errors        $(attr 199)"
  echo "attr 169 bad blocks        $(attr 169) (SanDisk)"
  echo "attr 171/172 prog/erase fail $(attr 171) / $(attr 172) (SanDisk)"
  echo "attr 173 avg P/E cycles    $(attr 173) (SanDisk)"
  echo "attr 174 unexpected power loss $(attr 174) (SanDisk)"
  echo "attr 230 media wear norm   $(norm 230) (SanDisk; trust device stats over it)"
  echo "attr 201 life remaining %  $(attr 201) (SanDisk, where present)"
  echo "attr 232 spare left norm   $(norm 232)"
  echo "attr 233 NAND GiB written  $(attr 233) (SanDisk)"
  echo "attr 241 host writes raw   $(attr 241) (SanDisk GiB, Samsung x512 B)"
  echo "attr 177 wear norm / P/E   $(norm 177) / $(attr 177) (Samsung)"
  echo "attr 179 used reserve blk  $(attr 179) (Samsung)"
  echo "attr 181/182/183 fails     $(attr 181) / $(attr 182) / $(attr 183) (Samsung)"
  echo "write amp     $(waf)"
  echo "error log     $(j '.ata_smart_error_log.extended.count // .ata_smart_error_log.summary.count // 0') entries"
  echo "self-test     $(j '(.ata_smart_self_test_log.extended // .ata_smart_self_test_log.standard).table[0] // {} | "\(.status.string // "-") @\(.lifetime_hours // "-")h"')"
  echo "read errors   $(fio_get seq '.jobs[0].total_err') / $(fio_get rand32 '.jobs[0].total_err') / $(fio_get rand1 '.jobs[0].total_err') (seq / QD32 / QD1)"
  echo "seq read      $(fio_get seq '.jobs[0].read.bw_bytes / 1e6 | floor') MB/s"
  echo "4K QD32       $(fio_get rand32 '.jobs[0].read.iops | floor') IOPS"
  echo "4K QD1        $(fio_get rand1 '.jobs[0].read.iops | floor') IOPS, p99 $(fio_get rand1 '.jobs[0].read.clat_ns.percentile["99.000000"] / 1000 | floor') us"
  echo "kernel errs   $(grep -E "$kdev|usb|uas|scsi|ata" "$out/kernel.txt" | grep -ciE 'error|fail|reset|timeout' || true) lines (kernel.txt)"
  grep -h '^WARNING' "$out/smart-after.txt" | sed 's/^/drivedb       /' || true
} | tee "$out/summary.txt"
