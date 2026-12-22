#!/usr/bin/env bash
# DESTRUCTIVE: copy one whole disk onto another, verify it, then grow its last partition.
#
# Usage: ssd-clone.sh SOURCE_SERIAL TARGET_SERIAL
# Run from a live USB system, so the source isn't mounted and can't change mid-copy.
# The copy keeps partition labels and UUIDs: disconnect one of the two disks before
# booting, or the boot may mount either. Growing handles ext4 only; other file
# systems are left at their old size. Run as yourself; it re-runs itself under sudo.
set -euo pipefail
IFS=$'\n\t'

if [[ ${1:-} == -h || ${1:-} == --help ]]; then
  sed -n '2,/^set -euo/p' "$0" | sed '$d; s/^# \{0,1\}//'
  exit 0
fi

tools_link=${XDG_CACHE_HOME:-$HOME/.cache}/ssd-check/clone-tools
if [[ $EUID -ne 0 ]]; then
  mkdir -p "${tools_link%/*}"
  # -o roots the paths so auto-GC can't delete them mid-run.
  mapfile -t outs < <(nix --extra-experimental-features 'nix-command flakes' build -o "$tools_link" --print-out-paths nixpkgs#smartmontools nixpkgs#gptfdisk nixpkgs#cloud-utils nixpkgs#jq.bin)
  tools=""
  for o in "${outs[@]}"; do
    if [[ -d $o/bin ]]; then tools+="$o/bin:"; fi
  done
  exec sudo env PATH="${tools}/run/wrappers/bin:/run/current-system/sw/bin" bash "$(readlink -f "$0")" "$@"
fi

die() { echo "ssd-clone: $*" >&2; exit 1; }
for c in smartctl sgdisk growpart jq dd cmp blkid blockdev udevadm e2fsck resize2fs; do
  command -v "$c" >/dev/null || die "$c missing: run as yourself, not under sudo"
done
[[ $# -eq 2 && -n $1 && -n $2 && $1 != "$2" ]] || die "usage: ssd-clone.sh SOURCE_SERIAL TARGET_SERIAL"
src_serial=$1 dst_serial=$2

find_disk() {
  local hits
  # Awk compares numeric-looking fields as numbers; force strings.
  mapfile -t hits < <(lsblk -dnpo NAME,SERIAL | awk -v s="$1" '$2""==s"" {print $1}')
  [[ ${#hits[@]} -eq 1 ]] || die "no single disk with serial $1"
  echo "${hits[0]}"
}
# The kernel's serial and size must match the drive's own.
check_disk() {
  local dev=$1 serial=$2 info mounts parts holders p bytes
  [[ -b $dev ]] || die "$dev is gone"
  [[ $(lsblk -dno SERIAL "$dev") == "$serial" ]] || die "$dev no longer has serial $serial"
  mounts=$(lsblk -nro MOUNTPOINTS "$dev") || die "lsblk failed on $dev"
  [[ -z $mounts ]] || die "$dev has a mounted partition or swap"
  parts=$(lsblk -nrpo NAME "$dev") || die "lsblk failed on $dev"
  for p in $parts; do
    holders=$(ls -A "/sys/class/block/${p##*/}/holders") || die "can't read holders of $p"
    [[ -z $holders ]] || die "$p is held by another device"
  done
  info=$( { smartctl -j -i "$dev" || true; } )
  [[ $(jq -r '.serial_number // ""' <<<"$info") == "$serial" ]] || die "$dev doesn't report serial $serial"
  bytes=$(jq -r '.user_capacity.bytes // 0' <<<"$info")
  [[ $bytes -gt 0 && $bytes == "$(lsblk -bdno SIZE "$dev")" ]] || die "kernel size of $dev is stale or 0: replug it"
}

src=$(find_disk "$src_serial")
dst=$(find_disk "$dst_serial")
check_disk "$src" "$src_serial"
check_disk "$dst" "$dst_serial"
[[ $(lsblk -dno TRAN "$dst") == usb ]] || die "target $dst isn't a USB disk"
[[ $(blockdev --getss "$src") == "$(blockdev --getss "$dst")" ]] || die "sector sizes differ: the copy wouldn't boot"
src_bytes=$(lsblk -bdno SIZE "$src")
dst_bytes=$(lsblk -bdno SIZE "$dst")
(( dst_bytes >= src_bytes )) || die "target ($dst_bytes B) is smaller than source ($src_bytes B)"

echo "COPY FROM:"; lsblk -o NAME,SIZE,MODEL,SERIAL,FSTYPE,LABEL "$src"
echo "ERASE AND COPY ONTO:"; lsblk -o NAME,SIZE,MODEL,SERIAL,FSTYPE,LABEL "$dst"
read -rp "Type the TARGET serial again to erase it: " again
[[ $again == "$dst_serial" ]] || die "stopped"

echo "ssd-clone: copying $src_bytes bytes, $src -> $dst"
check_disk "$src" "$src_serial"; check_disk "$dst" "$dst_serial"
dd if="$src" of="$dst" bs=16M iflag=fullblock oflag=direct conv=fsync,nocreat status=progress

echo "ssd-clone: comparing the copy byte for byte"
check_disk "$dst" "$dst_serial"
cmp -n "$src_bytes" "$src" "$dst" || die "copy differs from the source: don't use it, rerun"
echo "ssd-clone: copy verified"

check_disk "$dst" "$dst_serial"
blockdev --rereadpt "$dst"
udevadm settle
sgdisk -e "$dst" >/dev/null
blockdev --rereadpt "$dst"
udevadm settle
part=$(lsblk -nrpo NAME,TYPE,START "$dst" | awk '$2=="part"' | sort -k3,3n | tail -1 | cut -d' ' -f1)
[[ -n $part && $(lsblk -no PKNAME -p "$part") == "$dst" ]] || die "no partition found on $dst after the copy"
num=$(cat "/sys/class/block/${part##*/}/partition")
fstype=$(blkid -o value -s TYPE "$part") || die "blkid failed on $part"
[[ $fstype == ext4 ]] || die "last partition $part is $fstype, not ext4; copy is done but not grown"
check_disk "$dst" "$dst_serial"
# Exit 1 is NOCHANGE: already full size.
growpart "$dst" "$num" || [[ $? -eq 1 ]] || die "growpart failed on $dst"
udevadm settle
check_disk "$dst" "$dst_serial"
# Exit 1 means it fixed something, which is fine.
e2fsck -f -y "$part" || [[ $? -le 1 ]] || die "e2fsck failed on $part"
resize2fs "$part"
e2fsck -f -n "$part"
echo "ssd-clone: done. $part now spans $(lsblk -no SIZE "$part")."
echo "ssd-clone: disconnect $src or $dst before booting: both carry the same labels and UUIDs."
