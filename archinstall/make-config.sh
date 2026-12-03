#!/usr/bin/env bash
# Writes archinstall/user_configuration.json from packages/required.txt and
# packages/optional.txt, so the archinstall config and install.sh install the same packages.
# Also adds this machine's NetworkManager settings from archinstall/nm-conf.d/*.conf, and a
# last custom command that finishes the Mercury install from the stick: it mounts the MERCURY
# partition (archinstall/make-usb.sh writes it) and runs mercury/post-install.sh from it, which
# clones the repo into the new account and runs install.sh. Without that partition it prints
# a note and does nothing, so the config also works on its own.
# Run it after editing any of those files. Requires jq and base64.
#
# The config leaves out the disk, locale, timezone, hostname and user settings: archinstall
# asks for those, so nothing is chosen for you. archinstall/mercury-setup.sh adds the disk on
# the live ISO (a btrfs layout for the disk you pick), since a layout names one machine's disk. Wi-Fi networks and passwords are not in the
# config, and never should be: connect to Wi-Fi after the first boot with nmcli or the shell.
# Pass the file with:
#   archinstall --config archinstall/user_configuration.json
set -euo pipefail

REPO=$(cd "$(dirname "$(readlink -f "$0")")/.." && pwd)
OUT="$REPO/archinstall/user_configuration.json"
NM_SRC="$REPO/archinstall/nm-conf.d"
NM_DST=/etc/NetworkManager/conf.d

package_list() {
  sed -e 's/#.*//' -e 's/[[:space:]]*$//' -e '/^[[:space:]]*$/d' "$1" | awk '{print $1}'
}

packages=$({
  package_list "$REPO/packages/required.txt"
  package_list "$REPO/packages/optional.txt"
} | jq -R . | jq -s .)

# GRUB boots on UEFI and BIOS, and with grub-btrfs it lists the btrfs snapshots as boot
# entries (archinstall/post-install.sh sets that up). Kernels and initramfs stay on /boot (no
# UKI: grub-btrfs boots snapshots from them), and on UEFI GRUB goes in the removable path
# EFI/BOOT, archinstall's default, which still boots when the firmware forgets its boot
# entries. archinstall's menu can change it.

# One custom command per drop-in. archinstall runs each as a bash script inside the new system.
# The file goes in as base64, so its quotes and newlines cannot break the command.
commands=$(jq -n '[]')
for src in "$NM_SRC"/*.conf; do
  name=$(basename "$src")
  cmd="mkdir -p $NM_DST
printf '%s' '$(base64 -w0 "$src")' | base64 -d > $NM_DST/$name
chmod 644 $NM_DST/$name"
  commands=$(jq --arg c "$cmd" '. + [$c]' <<<"$commands")
done

# archinstall runs each custom command as `arch-chroot -S <target> bash <file>`, after the users,
# packages and services, and before genfstab. -S runs it as a systemd-run service with
# RootDirectory= and MountAPIVFS=yes, which bind-mounts the live system's /dev (no
# PrivateDevices=) in a private mount namespace: the stick's partition is found by its label,
# and the mount below never reaches the new fstab. It never fails the installation.
finish='label=MERCURY
dev=$(blkid -L "$label" 2>/dev/null || true)
if [ -z "$dev" ]; then
  echo "mercury: no $label partition; after the first boot, clone the repo and run ./install.sh"
  exit 0
fi
mnt=$(mktemp -d /tmp/mercury-stick.XXXXXX)
if mount "$dev" "$mnt"; then
  if [ -f "$mnt/mercury/post-install.sh" ]; then
    bash "$mnt/mercury/post-install.sh" "$mnt/mercury" ||
      echo "mercury: post-install did not finish; after the first boot, run ./install.sh from the repo"
  else
    echo "mercury: $label has no mercury/post-install.sh; after the first boot, clone the repo and run ./install.sh"
  fi
  umount "$mnt" || umount -l "$mnt"
else
  echo "mercury: could not mount $dev"
fi
rmdir "$mnt" 2>/dev/null || true
exit 0'
commands=$(jq --arg c "$finish" '. + [$c]' <<<"$commands")

jq -n --argjson packages "$packages" --argjson commands "$commands" '{
  "audio_config": { "audio": "pipewire" },
  "network_config": { "type": "nm" },
  "services": ["NetworkManager", "bluetooth", "upower", "power-profiles-daemon"],
  "bootloader_config": { "bootloader": "Grub", "uki": false, "removable": true },
  "packages": $packages,
  "custom_commands": $commands
}' >"$OUT"

echo "wrote $OUT ($(jq '.packages | length' "$OUT") packages, $(jq '.custom_commands | length' "$OUT") custom commands)"
