#!/usr/bin/env bash
# mercury-setup.sh: start archinstall on the live ISO with Mercury's config and a btrfs layout.
# archinstall/make-usb.sh copies it to the root of the stick's MERCURY partition. Run it as root
# on the live ISO:
#
#   mkdir -p /run/mercury && mount LABEL=MERCURY /run/mercury
#   bash /run/mercury/mercury-setup.sh [--disk /dev/X] [--no-disk] [--dry-run]
#
# It picks the disk to install to, asks you to confirm that the disk will be erased, and writes
# archinstall's own best-effort layout for it, with btrfs:
#   GPT (UEFI) or MBR (BIOS), as archinstall chooses
#   1 GiB FAT32 at 1 MiB, mounted on /boot (the ESP on UEFI)
#   btrfs on the rest, compress=zstd, subvolumes @ /, @home /home, @log /var/log,
#   @pkg /var/cache/pacman/pkg, and Snapper snapshots (configs root and home, timeline and
#   cleanup timers)
# The config's bootloader is GRUB; post-install.sh adds the snapshots to its boot menu.
# archinstall stores a layout, not a rule, so it cannot be written ahead of time: it names the
# disk and its sizes. This builds the same layout archinstall's "Use a best-effort default
# partition layout" builds (lib/disk/default_layouts.py, archinstall 4.5), merges it into
# user_configuration.json in /tmp, and starts archinstall --config with it. archinstall's menu
# still shows everything, including the layout, and nothing is written before you choose
# Install there.
#
#   --disk DEV   install to DEV, without the question (it must be a whole disk)
#   --no-disk    leave the disk to archinstall's menu (the plain config)
#   --dry-run    print the merged config and do not start archinstall
set -euo pipefail

HERE=$(cd "$(dirname "$(readlink -f "$0")")" && pwd)
CONFIG=$HERE/user_configuration.json
OUT=/tmp/mercury-archinstall.json
LABEL=MERCURY
MIN_BYTES=$((20 * 1024 * 1024 * 1024))

die() {
  echo "mercury-setup: $*" >&2
  exit 1
}
usage() {
  echo "Usage: mercury-setup.sh [--disk DEV] [--no-disk] [--dry-run]" >&2
  exit 2
}

disk="" no_disk=0 dry=0
while (($#)); do
  case "$1" in
    --disk)
      (($# >= 2)) || usage
      disk=$2
      shift
      ;;
    --no-disk) no_disk=1 ;;
    --dry-run) dry=1 ;;
    -h | --help) sed -n '2,25p' "$0" | sed 's/^# \{0,1\}//'; exit 0 ;;
    *) usage ;;
  esac
  shift
done

((EUID == 0)) || die "run it as root on the live ISO"
[[ -f $CONFIG ]] || die "$CONFIG is missing"
command -v archinstall >/dev/null 2>&1 || die "archinstall is not installed (is this the Arch ISO?)"
command -v python3 >/dev/null 2>&1 || die "python3 is missing"

if ((no_disk)); then
  ((dry)) && { cat -- "$CONFIG"; exit 0; }
  exec archinstall --config "$CONFIG"
fi

# The stick itself is never a choice.
stick_disk=""
if part=$(blkid -L "$LABEL" 2>/dev/null); then
  stick_disk=/dev/$(lsblk -no PKNAME -- "$part" | head -n 1)
fi

# Whole, writable disks of at least 20 GiB: no stick, loop, zram, optical or RAM devices.
candidates=()
while read -r name type ro size; do
  [[ $type == disk && $ro == 0 ]] || continue
  [[ $name == "$stick_disk" ]] && continue
  [[ $name =~ ^/dev/(loop|zram|sr|ram|fd) ]] && continue
  ((size >= MIN_BYTES)) || continue
  candidates+=("$name")
done < <(lsblk -dnpbo NAME,TYPE,RO,SIZE)

describe() {
  lsblk -dno SIZE,MODEL,TRAN -- "$1" | sed 's/  */ /g; s/ *$//'
}

if [[ -n $disk ]]; then
  found=0
  for c in "${candidates[@]}"; do [[ $c == "$disk" ]] && found=1; done
  ((found)) || die "$disk is not a whole writable disk of 20 GiB or more, or it is the stick"
elif ((${#candidates[@]} == 0)); then
  die "no disk of 20 GiB or more found (the stick is left out). Use --no-disk to choose in archinstall."
elif ((${#candidates[@]} == 1)); then
  disk=${candidates[0]}
else
  echo "Disks:"
  for i in "${!candidates[@]}"; do
    printf '  %d) %s  %s\n' "$((i + 1))" "${candidates[$i]}" "$(describe "${candidates[$i]}")"
  done
  read -r -p "Install to which disk? [1-${#candidates[@]}] " n
  [[ $n =~ ^[0-9]+$ ]] && ((n >= 1 && n <= ${#candidates[@]})) || die "no such choice: $n"
  disk=${candidates[$((n - 1))]}
fi

echo
echo "Install to $disk  ($(describe "$disk"))"
lsblk -o NAME,SIZE,FSTYPE,LABEL,MOUNTPOINTS -- "$disk"
echo
echo "EVERYTHING ON $disk WILL BE ERASED when you choose Install in archinstall."
read -r -p "Type the disk name ($disk) to use it: " answer
[[ $answer == "$disk" ]] || die "not confirmed; nothing was changed"

uefi=0
[[ -d /sys/firmware/efi ]] && uefi=1
total=$(blockdev --getsize64 -- "$disk")
sector=$(blockdev --getss -- "$disk")

# The layout, as archinstall's suggest_single_disk_layout makes it for btrfs with its default
# subvolumes, serialised the way DiskLayoutConfiguration.json() writes it. Sizes are in bytes.
python3 -I - "$CONFIG" "$OUT" "$disk" "$total" "$sector" "$uefi" <<'EOF'
import json, sys, uuid

src, out, disk, total, sector, uefi = sys.argv[1:7]
total, sector, uefi = int(total), int(sector), uefi == "1"
MIB, GIB = 1024**2, 1024**3

def size(n):
    return {"value": n, "unit": "B", "sector_size": {"value": sector, "unit": "B"}}

# archinstall: GPT on UEFI, MBR on BIOS. GPT keeps 1 MiB at the end for the backup header;
# then everything is aligned down to 1 MiB.
available = total - MIB if uefi else total
available -= available % MIB
esp_start, esp_len = MIB, GIB
root_start = esp_start + esp_len
root_len = available - root_start
if root_len < 8 * GIB:
    sys.exit("mercury-setup: the disk is too small")

partitions = [
    {
        "obj_id": str(uuid.uuid4()),
        "status": "create",
        "type": "primary",
        "start": size(esp_start),
        "size": size(esp_len),
        "fs_type": "fat32",
        "mountpoint": "/boot",
        "mount_options": [],
        "flags": ["boot", "esp"] if uefi else ["boot"],
        "dev_path": None,
        "btrfs": [],
    },
    {
        "obj_id": str(uuid.uuid4()),
        "status": "create",
        "type": "primary",
        "start": size(root_start),
        "size": size(root_len),
        "fs_type": "btrfs",
        "mountpoint": None,
        "mount_options": ["compress=zstd"],
        "flags": [],
        "dev_path": None,
        "btrfs": [
            {"name": "@", "mountpoint": "/"},
            {"name": "@home", "mountpoint": "/home"},
            {"name": "@log", "mountpoint": "/var/log"},
            {"name": "@pkg", "mountpoint": "/var/cache/pacman/pkg"},
        ],
    },
]

with open(src) as f:
    config = json.load(f)
config["disk_config"] = {
    "config_type": "default_layout",
    "device_modifications": [{"device": disk, "wipe": True, "partitions": partitions}],
    "btrfs_options": {"snapshot_config": {"type": "Snapper"}},
}
with open(out, "w") as f:
    json.dump(config, f, indent=2)
print(f"layout: {'GPT' if uefi else 'MBR'}, /boot {esp_len // MIB} MiB, btrfs {root_len // GIB} GiB")
EOF

if ((dry)); then
  cat -- "$OUT"
  exit 0
fi
echo "Starting archinstall. Set the user, password, locale and timezone, check the disk layout,"
echo "then choose Install. Its last step installs Mercury from the stick."
exec archinstall --config "$OUT"
