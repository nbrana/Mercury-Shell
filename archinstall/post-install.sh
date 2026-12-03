#!/usr/bin/env bash
# post-install.sh: finish a Mercury Shell install inside the newly installed system.
#
# archinstall runs it as root inside arch-chroot, through the custom command that
# archinstall/make-config.sh puts in user_configuration.json. archinstall/make-usb.sh copies it
# to the stick's MERCURY partition beside what it needs:
#   MERCURY/mercury/post-install.sh   this file
#   MERCURY/mercury/mercury.bundle    the repo (git bundle of the checked-out branch)
#   MERCURY/mercury/lfs-objects.tar   the wallpapers (Git LFS objects of that commit)
#   MERCURY/mercury/origin-url        the repo's origin, set as the clone's remote
#   MERCURY/mercury/commit            the commit and branch on the stick, for the record
#
# Steps:
#   1. pick the account: USER when given, else the first one archinstall made (UID
#      1000-59999 with a home under /home)
#   2. clone the bundle to ~/.local/share/mercury as that user, set origin, and put the
#      wallpapers in place from lfs-objects.tar (no network needed)
#   3. on a btrfs root, snapper configs root and home, their timers, and ALLOW_USERS for the
#      account (archinstall 4.5 drops the config's Snapper option; see below); with GRUB,
#      grub-btrfs puts the snapshots in the boot menu, booted through an overlay
#   4. install.sh --system-only --no-packages: lock PAM file, session PATH, services, login
#      screen (archinstall already installed the packages)
#   5. install.sh --user-only --dotfiles, as that user: links, niri config, theme, dotfiles
#   6. a baseline root snapshot (snapper, userdata mercury=baseline): the point
#      mercury-system-factory-reset returns the system to
#
# Every step prints what it did. A failure stops the script with a message; archinstall goes on
# and the system still boots, and the README's manual steps (clone, ./install.sh) finish the
# job after the first boot.
#
# Usage: post-install.sh STICK_DIR [USER]
set -euo pipefail

say() { printf 'mercury: %s\n' "$*"; }
die() {
  printf 'mercury: %s\n' "$*" >&2
  printf 'mercury: after the first boot, clone the repo and run ./install.sh to finish\n' >&2
  exit 1
}

(($# >= 1 && $# <= 2)) || {
  echo "Usage: post-install.sh STICK_DIR [USER]" >&2
  exit 2
}
STICK=$1
((EUID == 0)) || die "post-install.sh runs as root (archinstall runs it in the chroot)"
[[ -f $STICK/mercury.bundle ]] || die "$STICK/mercury.bundle is missing (write the stick with archinstall/make-usb.sh)"

# 1. The account.
if (($# == 2)); then
  user=$2
  getent passwd "$user" >/dev/null || die "no user $user"
else
  user=$(getent passwd | awk -F: '$3 >= 1000 && $3 < 60000 && $6 ~ "^/home/" { print $1; exit }')
  [[ -n $user ]] || die "no user account found (UID 1000 or more, home under /home)"
fi
home=$(getent passwd "$user" | cut -d: -f6)
group=$(id -gn "$user")
[[ -d $home ]] || die "$user's home $home does not exist"
say "installing for $user ($home)"

# Runs a command as the user, with a clean login-like environment.
as_user() {
  runuser -u "$user" -- env -i HOME="$home" USER="$user" LOGNAME="$user" SHELL=/bin/bash \
    PATH=/usr/local/sbin:/usr/local/bin:/usr/bin LANG=C.UTF-8 "$@"
}

# 2. The repo.
dest=$home/.local/share/mercury
if [[ -e $dest ]]; then
  say "$dest already exists; using it as it is"
else
  say "clone the repo to $dest"
  install -d -o "$user" -g "$group" -m 755 -- "$home/.local" "$home/.local/share"
  # The bundle sits on a FAT partition that root mounted: copy it where the user can read it.
  tmp=$(mktemp -d)
  trap 'rm -rf -- "$tmp"' EXIT
  cp -- "$STICK/mercury.bundle" "$tmp/"
  chown -R "$user:$group" -- "$tmp"
  # No LFS downloads during the clone: a bundle is no LFS server. The objects come next.
  as_user env GIT_LFS_SKIP_SMUDGE=1 git clone --quiet -- "$tmp/mercury.bundle" "$dest"
  if [[ -s $STICK/origin-url ]]; then
    url=$(head -n 1 -- "$STICK/origin-url")
    as_user git -C "$dest" remote set-url origin "$url"
    say "origin is $url"
  else
    as_user git -C "$dest" remote remove origin
    say "no origin on the stick: the clone has no remote"
  fi
  if [[ -f $STICK/lfs-objects.tar ]]; then
    say "put the wallpapers in place (Git LFS, from the stick)"
    as_user mkdir -p -- "$dest/.git/lfs/objects"
    as_user tar -xf - -C "$dest/.git/lfs/objects" <"$STICK/lfs-objects.tar"
    as_user git -C "$dest" lfs install --local >/dev/null
    as_user git -C "$dest" lfs checkout >/dev/null 2>&1 ||
      say "warning: git lfs checkout failed; mercury-install tries git lfs pull, which needs the network"
  else
    say "no wallpapers on the stick: mercury-install fetches them with git lfs pull (network)"
  fi
fi

# Snapshots on a btrfs root (archinstall/mercury-setup.sh's layout). archinstall 4.5 drops the
# config file's Snapper option: SubvolumeModification.is_default_root() compares the subvolume
# name, a str when read from JSON, with Path('@'), so has_default_btrfs_vols() is false and
# setup_btrfs_snapshot never runs. Do what it would have done: root and home configs, the
# timeline and cleanup timers. ALLOW_USERS lets Mercury's snapshot menu list them without sudo.
if command -v snapper >/dev/null 2>&1 && [[ $(findmnt -no FSTYPE / 2>/dev/null) == btrfs ]]; then
  for pair in root:/ home:/home; do
    name=${pair%%:*} mountpoint=${pair#*:}
    if [[ -f /etc/snapper/configs/$name ]]; then
      say "snapper: config $name already exists"
    elif [[ $(findmnt -no FSTYPE --mountpoint "$mountpoint" 2>/dev/null) != btrfs ]]; then
      say "snapper: $mountpoint is not a btrfs mount; no $name config"
    else
      say "snapper: create config $name for $mountpoint"
      snapper --no-dbus -c "$name" create-config "$mountpoint" ||
        say "warning: snapper could not create the $name config"
    fi
  done
  if [[ -f /etc/snapper/configs/root ]]; then
    snapper --no-dbus -c root set-config "ALLOW_USERS=$user" SYNC_ACL=yes ||
      say "warning: could not let $user read the root snapshots"
    systemctl enable snapper-timeline.timer snapper-cleanup.timer ||
      say "warning: could not enable the snapper timers"
  fi
fi

# Snapshots as GRUB boot entries, the other half of what archinstall's dropped Snapper option
# does with GRUB (setup_btrfs_snapshot and _configure_grub_btrfsd):
#   grub-btrfs and inotify-tools; grub-btrfsd watching /.snapshots, which regenerates the
#   "Arch Linux snapshots" submenu whenever snapper adds or removes one
# Plus what archinstall leaves out: snapper's snapshots are read-only, and a system booted
# read-only stops early (journald, logins and the session need a writable /var). grub-btrfs's
# grub-btrfs-overlayfs hook boots them with a RAM overlay, like a live CD: changes are lost at
# reboot. It is a runtime hook, which only the busybox initramfs runs, so the systemd-based
# HOOKS archinstall writes are switched to their busybox forms first, the same switch
# archinstall makes for encrypted installs (systemd -> udev, sd-vconsole -> keymap
# consolefont). With sd-encrypt (an HSM-unlocked disk) the initramfs stays as it is.
if [[ -f /etc/snapper/configs/root && -d /boot/grub ]] && pacman -Q grub >/dev/null 2>&1; then
  say "grub: snapshots in the boot menu (grub-btrfs)"
  if pacman -S --needed --noconfirm grub-btrfs inotify-tools; then
    mkdir -p /etc/systemd/system/grub-btrfsd.service.d
    printf '%s\n' '[Service]' 'ExecStart=' 'ExecStart=/usr/bin/grub-btrfsd --syslog /.snapshots' \
      >/etc/systemd/system/grub-btrfsd.service.d/override.conf
    systemctl enable grub-btrfsd.service || say "warning: could not enable grub-btrfsd"

    conf=/etc/mkinitcpio.conf
    line=$(grep -E '^HOOKS=\(' "$conf" | tail -n 1 || true)
    hooks=${line#HOOKS=(}
    hooks=${hooks%)}
    read -ra old <<<"$hooks"
    if [[ -z $line ]]; then
      say "warning: no HOOKS line in $conf; read-only snapshots will not boot cleanly"
    elif [[ " ${old[*]} " == *" sd-encrypt "* ]]; then
      say "note: the initramfs uses sd-encrypt; snapshots boot read-only, without the overlay"
    else
      new=()
      for h in "${old[@]}"; do
        case "$h" in
          systemd) new+=(udev) ;;
          sd-vconsole) new+=(keymap consolefont) ;;
          grub-btrfs-overlayfs) ;;
          *) new+=("$h") ;;
        esac
      done
      new+=(grub-btrfs-overlayfs)
      cp -a -- "$conf" "$conf.mercury-bak"
      sed -i "s|^HOOKS=(.*)\$|HOOKS=(${new[*]})|" "$conf"
      say "initramfs hooks: ${new[*]}"
      mkinitcpio -P || say "warning: mkinitcpio failed; the old $conf is at $conf.mercury-bak"
    fi
    grub-mkconfig -o /boot/grub/grub.cfg || say "warning: grub-mkconfig failed"
  else
    say "warning: could not install grub-btrfs; snapshots are not in the boot menu"
  fi
fi

# 4. Root steps. The packages came from archinstall.
say "system steps"
"$dest/install.sh" --system-only --no-packages

# 5. The user's steps. Dotfiles go in too: on a new account they only replace the skeleton
# files, which are kept as backups.
say "user steps for $user"
as_user "$dest/install.sh" --user-only --dotfiles

# 6. The factory reset point: a root snapshot of the finished install, kept by snapper's
# cleanup (no cleanup algorithm), that mercury-system-factory-reset returns / to.
if [[ -f /etc/snapper/configs/root ]]; then
  say "snapper: baseline snapshot (the factory reset point)"
  snapper --no-dbus -c root create -d "Mercury baseline (factory reset point)" -u mercury=baseline ||
    say "warning: no baseline snapshot; make one later with mercury-system-factory-reset --set-baseline"
fi

say "done. Reboot, log in, and niri starts Mercury Shell."
