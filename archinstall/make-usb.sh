#!/usr/bin/env bash
# make-usb.sh: write the Arch live ISO to a USB stick, then add a MERCURY partition that holds
# archinstall/user_configuration.json. THE STICK IS ERASED.
#
#   archinstall/make-usb.sh ISO DEVICE              show the plan; change nothing
#   sudo archinstall/make-usb.sh ISO DEVICE --write write the stick
#
# DEVICE must be a whole USB disk such as /dev/sdb. Anything else is refused.
# The stick boots on UEFI and BIOS. Secure Boot must be off in the firmware.
set -euo pipefail

REPO=$(cd "$(dirname "$(readlink -f "$0")")/.." && pwd)
CONFIG="$REPO/archinstall/user_configuration.json"
LABEL=MERCURY

die() {
  echo "make-usb.sh: $*" >&2
  exit 1
}

usage() {
  echo "Usage: make-usb.sh ISO DEVICE [--write]" >&2
}

[[ $# -ge 2 && $# -le 3 ]] || {
  usage
  exit 2
}
ISO=$1
DEV=$2
WRITE=0
if [[ $# -eq 3 ]]; then
  [[ $3 == --write ]] || {
    usage
    die "unknown option: $3"
  }
  WRITE=1
fi

[[ -f $ISO ]] || die "no such ISO: $ISO"
# An ISO 9660 image has "CD001" at byte 32769.
[[ $(dd if="$ISO" bs=1 skip=32769 count=5 status=none) == CD001 ]] || die "$ISO is not an ISO 9660 image"
jq -e . "$CONFIG" >/dev/null || die "$CONFIG is not valid JSON (run archinstall/make-config.sh)"

[[ $DEV =~ ^/dev/[a-z]+$ ]] || die "DEVICE must be a whole disk such as /dev/sdb"
[[ -b $DEV ]] || die "$DEV is not a block device"
read -r TYPE TRAN SIZE MODEL < <(lsblk -dnr -o TYPE,TRAN,SIZE,MODEL "$DEV")
[[ $TYPE == disk && $TRAN == usb ]] || die "$DEV is not a USB disk (type=$TYPE transport=${TRAN:-none}); refusing"

echo "Target: $DEV  ($MODEL, $SIZE)"
lsblk -o NAME,SIZE,FSTYPE,LABEL,MOUNTPOINTS "$DEV"

if ((!WRITE)); then
  cat <<EOF

Plan. Nothing has been changed.
  1. unmount everything on $DEV
  2. write $ISO to $DEV with dd (erases the stick)
  3. add ${DEV}3, FAT32 labelled $LABEL, in the free space after the ISO
  4. copy $CONFIG to it as user_configuration.json

To do it, run as root:
  sudo $0 $ISO $DEV --write
EOF
  exit 0
fi

((EUID == 0)) || die "--write needs root: run it with sudo"

unmount_all() {
  local part target
  for part in $(lsblk -lnpo NAME "$DEV"); do
    while read -r target; do
      [[ -n $target ]] && umount -- "$target"
    done < <(findmnt -rn -S "$part" -o TARGET 2>/dev/null || true)
  done
}

reread() {
  udevadm settle 2>/dev/null || true
  blockdev --rereadpt "$DEV" 2>/dev/null || partprobe "$DEV" 2>/dev/null || true
  udevadm settle 2>/dev/null || true
}

echo "Erasing $DEV and writing the ISO"
unmount_all
dd if="$ISO" of="$DEV" bs=4M conv=fsync status=progress
sync
# The desktop mounts the new ISO partitions as soon as the kernel sees them. A mounted
# partition makes the kernel refuse to re-read the table, so unmount before every re-read.
unmount_all
reread

echo "Adding the MERCURY partition"
echo ',,c' | sfdisk --append --no-reread "$DEV"
sync
PART="${DEV}3"
for _ in 1 2 3; do
  unmount_all
  reread
  [[ -b $PART ]] && break
  sleep 2
done
if [[ ! -b $PART ]]; then
  sfdisk -l "$DEV" >&2 || true
  die "partition $PART did not appear; unplug the stick, plug it back in, then run this again"
fi

# The desktop mounts the new partition as soon as the kernel sees it, and mkfs.vfat refuses a
# mounted partition. Unmount and try again until the format goes through.
formatted=0
for _ in 1 2 3 4 5 6 7 8 9 10; do
  udevadm settle 2>/dev/null || true
  unmount_all
  if mkfs.vfat -F 32 -n "$LABEL" "$PART"; then
    formatted=1
    break
  fi
  sleep 2
done
[[ $formatted -eq 1 ]] || die "could not format $PART: it stayed mounted"
sync

echo "Copying the archinstall config"
mnt=$(mktemp -d)
mount "$PART" "$mnt"
install -m 644 "$CONFIG" "$mnt/user_configuration.json"
cmp "$CONFIG" "$mnt/user_configuration.json"
sync
umount "$mnt"
rmdir "$mnt"

echo
lsblk -o NAME,SIZE,FSTYPE,LABEL "$DEV"
echo "Done. Boot the stick (UEFI or BIOS). On the live ISO, mount it and point archinstall at the config:"
echo "  mkdir -p /mnt/mercury && mount LABEL=$LABEL /mnt/mercury && archinstall --config /mnt/mercury/user_configuration.json"
