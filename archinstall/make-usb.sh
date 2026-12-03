#!/usr/bin/env bash
# make-usb.sh: write the Arch live ISO to a USB stick, then add a MERCURY partition that holds
# archinstall/user_configuration.json and the repo. THE STICK IS ERASED.
#
# The MERCURY partition:
#   user_configuration.json   the archinstall config (archinstall/make-config.sh)
#   mercury-setup.sh          archinstall/mercury-setup.sh: picks the disk, adds a btrfs
#                             layout to the config, and starts archinstall
#   mercury/mercury.bundle    this repo's checked-out branch, as a git bundle (committed work
#                             only: uncommitted changes are not on the stick)
#   mercury/lfs-objects.tar   the wallpapers (Git LFS objects of that commit), when all present
#   mercury/post-install.sh   archinstall/post-install.sh, run by the config's last custom
#                             command inside the new system: it clones the bundle into the
#                             new account and runs install.sh, so the first boot is Mercury
#   mercury/origin-url        the repo's origin URL, set as the clone's remote
#   mercury/commit            the commit and branch on the stick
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
jq -e '.custom_commands[-1] | test("post-install.sh")' "$CONFIG" >/dev/null ||
  die "$CONFIG has no post-install command (run archinstall/make-config.sh)"

# git runs as root under sudo, on a repo owned by the user: name it as safe.
g() { git -c safe.directory="$REPO" -C "$REPO" "$@"; }
command -v git >/dev/null 2>&1 || die "git is required"
COMMIT=$(g rev-parse --verify HEAD) || die "$REPO has no commit"
BRANCH=$(g symbolic-ref -q --short HEAD || true)
[[ -n $BRANCH ]] || die "$REPO is on a detached HEAD; check out a branch first"
DIRTY=$(g status --porcelain --untracked-files=no | wc -l)

[[ $DEV =~ ^/dev/[a-z]+$ ]] || die "DEVICE must be a whole disk such as /dev/sdb"
[[ -b $DEV ]] || die "$DEV is not a block device"
read -r TYPE TRAN SIZE MODEL < <(lsblk -dnr -o TYPE,TRAN,SIZE,MODEL "$DEV")
[[ $TYPE == disk && $TRAN == usb ]] || die "$DEV is not a USB disk (type=$TYPE transport=${TRAN:-none}); refusing"

echo "Target: $DEV  ($MODEL, $SIZE)"
if ((DIRTY)); then
  echo "Note: $DIRTY file(s) have uncommitted changes. The stick carries commit ${COMMIT:0:12} without them."
fi
lsblk -o NAME,SIZE,FSTYPE,LABEL,MOUNTPOINTS "$DEV"

if ((!WRITE)); then
  cat <<EOF

Plan. Nothing has been changed.
  1. unmount everything on $DEV
  2. write $ISO to $DEV with dd (erases the stick)
  3. add ${DEV}3, FAT32 labelled $LABEL, in the free space after the ISO
  4. copy $CONFIG to it as user_configuration.json, with mercury-setup.sh
  5. copy the repo to it: branch $BRANCH at ${COMMIT:0:12}, its wallpapers, and post-install.sh

To do it, run as root:
  sudo $0 $ISO $DEV --write
EOF
  exit 0
fi

((EUID == 0)) || die "--write needs root: run it with sudo"

# Build what goes on the partition first, so a problem stops before the stick is erased.
PAYLOAD=$(mktemp -d)
trap 'rm -rf -- "$PAYLOAD"' EXIT
mkdir -- "$PAYLOAD/mercury"
echo "Bundling $BRANCH at ${COMMIT:0:12}"
g bundle create "$PAYLOAD/mercury/mercury.bundle" HEAD "refs/heads/$BRANCH" 2>/dev/null ||
  die "git bundle failed"
g bundle verify "$PAYLOAD/mercury/mercury.bundle" >/dev/null 2>&1 || die "the bundle does not verify"
install -m 644 -- "$REPO/archinstall/post-install.sh" "$PAYLOAD/mercury/post-install.sh"
g remote get-url origin >"$PAYLOAD/mercury/origin-url" 2>/dev/null || : >"$PAYLOAD/mercury/origin-url"
printf '%s %s\n' "$COMMIT" "$BRANCH" >"$PAYLOAD/mercury/commit"

# The wallpapers' LFS objects, read from the pointer files in the commit. Only a complete set
# goes on the stick: with none, mercury-install fetches them later with git lfs pull.
lfs_dir=$(g rev-parse --git-path lfs/objects)
[[ $lfs_dir == /* ]] || lfs_dir=$REPO/$lfs_dir
mapfile -t oids < <(g ls-tree -r HEAD | awk '$2 == "blob" { print $3 }' |
  g cat-file --batch-check='%(objectname) %(objectsize)' | awk '$2 < 200 { print $1 }' |
  g cat-file --batch | grep -aoE '^oid sha256:[0-9a-f]{64}' | cut -d: -f2 | sort -u)
paths=() missing=0
for oid in "${oids[@]}"; do
  rel=${oid:0:2}/${oid:2:2}/$oid
  if [[ -f $lfs_dir/$rel ]]; then paths+=("$rel"); else missing=$((missing + 1)); fi
done
if ((${#oids[@]} == 0)); then
  echo "No Git LFS files in the commit"
elif ((missing)); then
  echo "Note: $missing of ${#oids[@]} wallpapers are not downloaded (run git lfs pull). They are left off"
  echo "the stick; the new system downloads them on its first mercury-install."
else
  echo "Packing ${#paths[@]} wallpapers"
  tar -cf "$PAYLOAD/mercury/lfs-objects.tar" -C "$lfs_dir" -- "${paths[@]}"
fi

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

echo "Copying the archinstall config and the repo"
mnt=$(mktemp -d)
mount "$PART" "$mnt"
install -m 644 "$CONFIG" "$mnt/user_configuration.json"
cmp "$CONFIG" "$mnt/user_configuration.json"
install -m 644 "$REPO/archinstall/mercury-setup.sh" "$mnt/mercury-setup.sh"
cmp "$REPO/archinstall/mercury-setup.sh" "$mnt/mercury-setup.sh"
cp -r -- "$PAYLOAD/mercury" "$mnt/mercury"
for f in "$PAYLOAD"/mercury/*; do
  cmp -- "$f" "$mnt/mercury/$(basename -- "$f")"
done
sync
umount "$mnt"
rmdir "$mnt"

echo
lsblk -o NAME,SIZE,FSTYPE,LABEL "$DEV"
echo "Done. Boot the stick (UEFI or BIOS). On the live ISO, mount it and run the setup:"
echo "  mkdir -p /run/mercury && mount LABEL=$LABEL /run/mercury && bash /run/mercury/mercury-setup.sh"
echo "It asks for the disk (btrfs, erased), then archinstall asks for the user, password, locale and"
echo "timezone. archinstall's last step installs Mercury from the stick."
