#!/usr/bin/env bash
# install.sh: install Mercury Shell on Arch Linux. Run it as your own user, not as root.
#
#   1. packages       packages/required.txt, and packages/optional.txt unless --minimal
#   2. lock screen    /etc/pam.d/mercury-lock, from pam/mercury-lock (the old file is kept)
#   3. services       NetworkManager, bluetooth, upower, power-profiles-daemon, if not enabled
#   4. dotfiles       bin/mercury-dotfiles-install, only with --dotfiles
#   5. links          bin/mercury-install: the quickshell config, bin/ commands, niri include
#
# sudo runs steps 1 to 3 and asks for your password in this terminal. Nothing is deleted:
# a file that would be replaced is moved aside with a .mercury-bak-STAMP suffix.
#
# Usage: ./install.sh [--dry-run] [--minimal] [--dotfiles] [--user-only] [--help]
set -euo pipefail

usage() {
  cat <<'EOF'
Usage: ./install.sh [--dry-run] [--minimal] [--dotfiles] [--user-only] [--help]

Installs Mercury Shell from this checkout. Run it as your own user.

  --dry-run     print each step and change nothing
  --minimal     install packages/required.txt only, not the optional list
  --dotfiles    also install dotfiles/ into your home (replaces ~/.bashrc, backup kept)
  --user-only   skip the steps that need sudo (packages, lock PAM file, services)
  --help        show this help
EOF
}

DRY=0 MINIMAL=0 DOTFILES=0 USER_ONLY=0
for arg in "$@"; do
  case "$arg" in
    --dry-run) DRY=1 ;;
    --minimal) MINIMAL=1 ;;
    --dotfiles) DOTFILES=1 ;;
    --user-only) USER_ONLY=1 ;;
    -h | --help)
      usage
      exit 0
      ;;
    *)
      usage >&2
      echo "install.sh: unknown option: $arg" >&2
      exit 2
      ;;
  esac
done

REPO=$(cd "$(dirname "$(readlink -f "$0")")" && pwd)
STAMP=$(date +%Y%m%d-%H%M%S)
PAM_DST=/etc/pam.d/mercury-lock

say() { printf '%s\n' "$*"; }
die() {
  echo "install.sh: $*" >&2
  exit 1
}

# Run a command, or in dry-run mode print it.
run() {
  if ((DRY)); then
    say "  would run: $*"
  else
    "$@"
  fi
}

# Package names from a list file: comments and blank lines removed, first word kept.
package_list() {
  sed -e 's/#.*//' -e 's/[[:space:]]*$//' -e '/^[[:space:]]*$/d' "$1" | awk '{print $1}'
}

if [[ $EUID -eq 0 ]]; then
  die "run this as your own user; it asks for sudo where it needs root"
fi
if [[ ! -f /etc/arch-release ]]; then
  die "this installs Arch Linux packages; /etc/arch-release is missing"
fi
for needed in pacman sudo systemctl; do
  command -v "$needed" >/dev/null 2>&1 || die "$needed is required"
done

((DRY)) && say "(dry run: nothing will change)"

if ((USER_ONLY)); then
  say "1-3. skipped (--user-only): packages, lock PAM file and services need sudo"
else
  say "1. packages"
  mapfile -t PACKAGES < <(package_list "$REPO/packages/required.txt")
  if ((!MINIMAL)); then
    mapfile -t OPTIONAL < <(package_list "$REPO/packages/optional.txt")
    PACKAGES+=("${OPTIONAL[@]}")
  fi
  say "  ${#PACKAGES[@]} packages"
  run sudo pacman -S --needed -- "${PACKAGES[@]}"

  say "2. lock screen PAM service"
  if [[ -f $PAM_DST ]] && cmp -s -- "$REPO/pam/mercury-lock" "$PAM_DST"; then
    say "  ok: $PAM_DST"
  else
    if [[ -e $PAM_DST ]]; then
      say "  back up $PAM_DST -> $PAM_DST.mercury-bak-$STAMP"
      run sudo cp -a -- "$PAM_DST" "$PAM_DST.mercury-bak-$STAMP"
    fi
    run sudo install -m 644 -o root -g root -- "$REPO/pam/mercury-lock" "$PAM_DST"
  fi

  say "3. services"
  for unit in NetworkManager bluetooth upower power-profiles-daemon; do
    if systemctl is-enabled --quiet "$unit.service" 2>/dev/null; then
      say "  ok: $unit.service is enabled"
    else
      say "  enable $unit.service"
      run sudo systemctl enable --now "$unit.service"
    fi
  done
  if systemctl is-active --quiet systemd-networkd.service 2>/dev/null ||
    systemctl is-active --quiet iwd.service 2>/dev/null; then
    say "  note: systemd-networkd or iwd is running. NetworkManager and it can fight over the network; pick one."
  fi
fi

if ((DOTFILES)); then
  say "4. dotfiles"
  if ((DRY)); then
    "$REPO/bin/mercury-dotfiles-install" --dry-run
  else
    "$REPO/bin/mercury-dotfiles-install"
  fi
else
  say "4. dotfiles: skipped (pass --dotfiles to install dotfiles/ into your home)"
fi

say "5. Mercury Shell links"
if ((DRY)); then
  "$REPO/bin/mercury-install" --dry-run
else
  "$REPO/bin/mercury-install"
fi

cat <<'EOF'

Done. Next steps:
  - Log in to a niri session (the display manager's niri entry, or run niri-session from a tty).
    niri starts the shell (qs -c mercury) from its config.
  - Check the niri config:   niri validate -c ~/.config/niri/config.kdl
  - Check the shell:         qs -c mercury ipc call launcher toggle
EOF
