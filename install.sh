#!/usr/bin/env bash
# install.sh: install Mercury Shell on Arch Linux.
#
# System steps (root):
#   1. packages       packages/required.txt, and packages/optional.txt unless --minimal
#   2. lock screen    /etc/pam.d/mercury-lock, from pam/mercury-lock (the old file is kept)
#   3. session PATH   /etc/profile.d/mercury.sh: ~/.local/bin on PATH in login shells, which
#                     niri-session hands to niri, so binds and the menu find mercury-*
#   4. services       NetworkManager, bluetooth, upower, power-profiles-daemon, if not enabled
#   5. login screen   greetd + tuigreet starting niri-session, only when greetd is installed
#                     and no other display manager is enabled
# User steps (your account):
#   6. dotfiles       bin/mercury-dotfiles-install, only with --dotfiles
#   7. links          bin/mercury-install: the quickshell config, bin/ commands, niri include
#
# Run it as your own user: sudo runs steps 1 to 5 and asks for your password in this
# terminal. --system-only runs steps 1 to 5 alone; as root it needs no sudo, which is how
# archinstall/post-install.sh runs it inside the new system's chroot. Nothing is deleted: a
# file that would be replaced is moved aside with a .mercury-bak-STAMP suffix.
#
# Usage: ./install.sh [--dry-run] [--minimal] [--dotfiles] [--user-only | --system-only]
#                     [--no-packages] [--help]
set -euo pipefail

usage() {
  cat <<'EOF'
Usage: ./install.sh [--dry-run] [--minimal] [--dotfiles] [--user-only | --system-only]
                    [--no-packages] [--help]

Installs Mercury Shell from this checkout. Run it as your own user.

  --dry-run      print each step and change nothing
  --minimal      install packages/required.txt only, not the optional list
  --dotfiles     also install dotfiles/ into your home (replaces ~/.bashrc, backup kept)
  --user-only    skip the steps that need root (packages, lock PAM file, services, login)
  --system-only  run only the steps that need root; as root, without sudo
  --no-packages  skip the package step (archinstall already installed the lists)
  --help         show this help
EOF
}

DRY=0 MINIMAL=0 DOTFILES=0 USER_ONLY=0 SYSTEM_ONLY=0 NO_PACKAGES=0
for arg in "$@"; do
  case "$arg" in
    --dry-run) DRY=1 ;;
    --minimal) MINIMAL=1 ;;
    --dotfiles) DOTFILES=1 ;;
    --user-only) USER_ONLY=1 ;;
    --system-only) SYSTEM_ONLY=1 ;;
    --no-packages) NO_PACKAGES=1 ;;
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
if ((USER_ONLY && SYSTEM_ONLY)); then
  usage >&2
  echo "install.sh: --user-only and --system-only exclude each other" >&2
  exit 2
fi

REPO=$(cd "$(dirname "$(readlink -f "$0")")" && pwd)
STAMP=$(date +%Y%m%d-%H%M%S)
PAM_DST=/etc/pam.d/mercury-lock
PROFILE_DST=/etc/profile.d/mercury.sh
GREETD_CFG=/etc/greetd/config.toml

say() { printf '%s\n' "$*"; }
die() {
  echo "install.sh: $*" >&2
  exit 1
}

# Commands that need root go through sudo, unless this already runs as root.
SUDO=(sudo)
((EUID == 0)) && SUDO=()

# Run a command, or in dry-run mode print it.
run() {
  if ((DRY)); then
    say "  would run: $*"
  else
    "$@"
  fi
}

# Run a command as root.
root() { run "${SUDO[@]}" "$@"; }

# Package names from a list file: comments and blank lines removed, first word kept.
package_list() {
  sed -e 's/#.*//' -e 's/[[:space:]]*$//' -e '/^[[:space:]]*$/d' "$1" | awk '{print $1}'
}

# True inside a chroot (archinstall's custom commands) or when systemd is not PID 1: units can
# be enabled there but not started.
offline() {
  [[ ! -d /run/systemd/system ]] || systemd-detect-virt --chroot --quiet 2>/dev/null
}

# True when a system unit file is installed. Reads the unit directories rather than asking
# systemctl, which needs a running service manager for that and has none in a chroot.
unit_exists() {
  [[ -e /usr/lib/systemd/system/$1 || -e /etc/systemd/system/$1 ]]
}

if [[ $EUID -eq 0 ]] && ((!SYSTEM_ONLY)); then
  die "run this as your own user; it asks for sudo where it needs root (as root, only --system-only works)"
fi
if [[ ! -f /etc/arch-release ]]; then
  die "this installs Arch Linux packages; /etc/arch-release is missing"
fi
needed=(pacman systemctl)
((!USER_ONLY && EUID != 0)) && needed+=(sudo)
for cmd in "${needed[@]}"; do
  command -v "$cmd" >/dev/null 2>&1 || die "$cmd is required"
done

((DRY)) && say "(dry run: nothing will change)"

system_steps() {
  if ((NO_PACKAGES)); then
    say "1. packages: skipped (--no-packages)"
  else
    say "1. packages"
    local -a packages optional
    mapfile -t packages < <(package_list "$REPO/packages/required.txt")
    if ((!MINIMAL)); then
      mapfile -t optional < <(package_list "$REPO/packages/optional.txt")
      packages+=("${optional[@]}")
    fi
    say "  ${#packages[@]} packages"
    root pacman -S --needed -- "${packages[@]}"
  fi

  say "2. lock screen PAM service"
  if [[ -f $PAM_DST ]] && cmp -s -- "$REPO/pam/mercury-lock" "$PAM_DST"; then
    say "  ok: $PAM_DST"
  else
    if [[ -e $PAM_DST ]]; then
      say "  back up $PAM_DST -> $PAM_DST.mercury-bak-$STAMP"
      root cp -a -- "$PAM_DST" "$PAM_DST.mercury-bak-$STAMP"
    fi
    root install -m 644 -o root -g root -- "$REPO/pam/mercury-lock" "$PAM_DST"
  fi

  say "3. session PATH"
  if [[ -f $PROFILE_DST ]] && cmp -s -- "$REPO/etc/profile.d/mercury.sh" "$PROFILE_DST"; then
    say "  ok: $PROFILE_DST"
  else
    say "  install $PROFILE_DST (~/.local/bin on PATH from the next login)"
    root install -D -m 644 -o root -g root -- "$REPO/etc/profile.d/mercury.sh" "$PROFILE_DST"
  fi

  say "4. services"
  local -a now=(--now)
  offline && now=()
  local unit
  for unit in NetworkManager bluetooth upower power-profiles-daemon; do
    if ! unit_exists "$unit.service"; then
      say "  skip: $unit.service is not installed"
    elif systemctl is-enabled --quiet "$unit.service" 2>/dev/null; then
      say "  ok: $unit.service is enabled"
    else
      say "  enable $unit.service"
      root systemctl enable "${now[@]}" "$unit.service"
    fi
  done
  # Printing and mDNS (packages/optional.txt), started on demand.
  for unit in cups.socket avahi-daemon.service; do
    if ! unit_exists "$unit"; then
      say "  skip: $unit is not installed"
    elif systemctl is-enabled --quiet "$unit" 2>/dev/null; then
      say "  ok: $unit is enabled"
    else
      say "  enable $unit"
      root systemctl enable "${now[@]}" "$unit"
    fi
  done
  # Firewall (ufw, packages/optional.txt), as Omarchy: incoming connections refused, outgoing
  # allowed, Tailscale's interface let in. The rules are written once (a stamp in
  # /var/lib/mercury), so rules added later by hand stay.
  if command -v ufw >/dev/null 2>&1; then
    local fw_stamp=/var/lib/mercury/firewall-rules-version fw_version=1
    if [[ -f $fw_stamp && $(<"$fw_stamp") == "$fw_version" ]]; then
      say "  ok: firewall rules (version $fw_version)"
    else
      say "  firewall: deny incoming, allow outgoing$(command -v tailscale >/dev/null 2>&1 && echo ', allow in on tailscale0')"
      root ufw default deny incoming
      root ufw default allow outgoing
      if command -v tailscale >/dev/null 2>&1; then
        root ufw allow in on tailscale0 comment 'mercury: tailscale'
      fi
      # An SSH server already in use stays reachable (rate-limited), so this cannot lock a
      # remote session out.
      if systemctl is-enabled --quiet sshd.service 2>/dev/null; then
        say "  sshd is enabled: allow SSH (rate-limited)"
        root ufw limit ssh comment 'mercury: ssh'
      fi
      root install -d -m 755 /var/lib/mercury
      if ((DRY)); then
        say "  would write $fw_stamp"
      else
        printf '%s\n' "$fw_version" | root tee "$fw_stamp" >/dev/null
      fi
    fi
    if systemctl is-enabled --quiet ufw.service 2>/dev/null && grep -q '^ENABLED=yes' /etc/ufw/ufw.conf 2>/dev/null; then
      say "  ok: ufw is enabled"
    else
      say "  enable ufw"
      root sed -i 's/^ENABLED=.*/ENABLED=yes/' /etc/ufw/ufw.conf
      root systemctl enable "${now[@]}" ufw.service
    fi
  else
    say "  skip: ufw is not installed (no firewall)"
  fi
  # .local names through nss-mdns: mdns_minimal before resolve and dns on the hosts line.
  if [[ -e /usr/lib/libnss_mdns_minimal.so.2 && -f /etc/nsswitch.conf ]]; then
    if grep -q '^hosts:.*mdns' /etc/nsswitch.conf; then
      say "  ok: /etc/nsswitch.conf resolves .local names"
    elif grep -qE '^hosts:.*[[:space:]](resolve|dns)([[:space:]]|$)' /etc/nsswitch.conf; then
      say "  add mdns_minimal to the hosts line of /etc/nsswitch.conf"
      root cp -a /etc/nsswitch.conf "/etc/nsswitch.conf.mercury-bak-$STAMP"
      root sed -i -E '/^hosts:/{/mdns/!s/[[:space:]](resolve|dns)([[:space:]]|$)/ mdns_minimal [NOTFOUND=return] \1\2/}' /etc/nsswitch.conf
    fi
  fi
  if ! offline && { systemctl is-active --quiet systemd-networkd.service 2>/dev/null ||
    systemctl is-active --quiet iwd.service 2>/dev/null; }; then
    say "  note: systemd-networkd or iwd is running beside NetworkManager; they fight over the network"
    say "        and the shell's network panel cannot see a connection iwd made. To hand the network"
    say "        to NetworkManager (iwd's saved Wi-Fi carried over), run: mercury-network-handover"
  fi

  say "5. login screen"
  local dm
  dm=$(readlink -f /etc/systemd/system/display-manager.service 2>/dev/null || true)
  if [[ -n $dm && -e $dm && $(basename -- "$dm") != greetd.service ]]; then
    say "  ok: $(basename -- "$dm") is the display manager; choose its niri session to log in"
  elif [[ -n $dm && -f $GREETD_CFG ]] && ! grep -q 'agreety\|# Mercury:' -- "$GREETD_CFG"; then
    say "  ok: greetd is the display manager with its own greeter; $GREETD_CFG is left alone"
  elif ! command -v tuigreet >/dev/null 2>&1 || ! unit_exists greetd.service; then
    say "  skip: greetd and greetd-tuigreet are not installed (optional list). Log in on a tty and run niri-session."
  else
    local greet
    greet=$(cat <<'EOF'
# Mercury: greetd runs tuigreet on tty1, which starts niri-session after login.
# Written by Mercury Shell's install.sh; the file it replaced is kept beside it.
[terminal]
vt = 1

[default_session]
command = "tuigreet --time --remember --asterisks --cmd niri-session"
user = "greeter"
EOF
)
    if [[ -f $GREETD_CFG ]] && [[ $(cat -- "$GREETD_CFG") == "$greet" ]]; then
      say "  ok: $GREETD_CFG"
    else
      if [[ -e $GREETD_CFG ]]; then
        say "  back up $GREETD_CFG -> $GREETD_CFG.mercury-bak-$STAMP"
        root cp -a -- "$GREETD_CFG" "$GREETD_CFG.mercury-bak-$STAMP"
      fi
      say "  write $GREETD_CFG (tuigreet, then niri-session)"
      if ((DRY)); then
        say "  would write the tuigreet config"
      else
        local tmp
        tmp=$(mktemp)
        printf '%s\n' "$greet" >"$tmp"
        "${SUDO[@]}" install -D -m 644 -o root -g root -- "$tmp" "$GREETD_CFG"
        rm -f -- "$tmp"
      fi
    fi
    if systemctl is-enabled --quiet greetd.service 2>/dev/null; then
      say "  ok: greetd.service is enabled"
    else
      # Not started now: it takes over tty1. It shows at the next boot.
      say "  enable greetd.service (the login screen shows from the next boot)"
      root systemctl enable greetd.service
    fi
  fi

  system_files_step
  hardware_step
}

# Install one repo file as a root-owned system file, unless it is already identical.
install_system_file() {
  local src=$1 dst=$2 mode=$3
  if [[ -f $dst ]] && cmp -s -- "$src" "$dst"; then
    say "  ok: $dst"
    return
  fi
  if [[ -e $dst ]]; then
    say "  back up $dst -> $dst.mercury-bak-$STAMP"
    root cp -a -- "$dst" "$dst.mercury-bak-$STAMP"
  fi
  say "  install $dst"
  root install -D -m "$mode" -o root -g root -- "$src" "$dst"
  SYSTEM_FILES_CHANGED=1
}

# Step 6: every file under etc/ (except profile.d, step 3) goes to the same path under /etc
# (system tuning from Omarchy: faster shutdown, journal size, logind, sysctl, udev, tmpfiles,
# faillock, sudo defaults, NetworkManager, PipeWire; see docs/PARITY.md S2 and S4), usr/ to
# /usr (sleep hooks),
# libexec/ to /usr/local/libexec/mercury/ (root helpers that pkexec runs), and the browsers'
# managed policy directories are created for the theme colour (mercury-theme-set-browser).
SYSTEM_FILES_CHANGED=0
system_files_step() {
  say "6. system files"
  local src rel
  while IFS= read -r -d '' src; do
    rel=${src#"$REPO/etc/"}
    [[ $rel == profile.d/* ]] && continue
    if [[ $rel == sudoers.d/* ]]; then
      # A broken sudoers file locks sudo out: check it first, and install it as sudo wants.
      if ! visudo -cqf "$src"; then
        say "  skip: $src does not parse (visudo)"
        continue
      fi
      install_system_file "$src" "/etc/$rel" 440
    else
      install_system_file "$src" "/etc/$rel" 644
    fi
  done < <(find "$REPO/etc" -type f -print0 | sort -z)
  # usr/: sleep hooks for /usr/lib/systemd/system-sleep (systemd reads no other place).
  if [[ -d $REPO/usr ]]; then
    while IFS= read -r -d '' src; do
      rel=${src#"$REPO/usr/"}
      if [[ -x $src ]]; then
        install_system_file "$src" "/usr/$rel" 755
      else
        install_system_file "$src" "/usr/$rel" 644
      fi
    done < <(find "$REPO/usr" -type f -print0 | sort -z)
  fi
  if [[ -d $REPO/libexec ]]; then
    while IFS= read -r -d '' src; do
      install_system_file "$src" "/usr/local/libexec/mercury/${src##*/}" 755
    done < <(find "$REPO/libexec" -maxdepth 1 -type f -print0 | sort -z)
  fi
  if ((SYSTEM_FILES_CHANGED)) && ! offline; then
    # Load what can be loaded now; logind and the systemd managers read theirs at the next boot.
    say "  load the new sysctl, udev, tmpfiles and unit settings (the rest at the next boot)"
    root systemctl daemon-reload
    root sysctl --system --quiet
    root udevadm control --reload
    root systemd-tmpfiles --create mercury-tuning.conf
  fi
  local dir
  for dir in /etc/chromium/policies/managed /etc/opt/chrome/policies/managed /etc/brave/policies/managed; do
    if [[ -d $dir ]]; then
      say "  ok: $dir"
    else
      say "  create $dir (browser theme colour policy)"
      root install -d -m 755 -o root -g root -- "$dir"
    fi
  done
}

# Step 6b: drivers and fixes for this machine's hardware (bin/mercury-hardware-setup).
hardware_step() {
  say "6b. hardware"
  local -a args=()
  ((DRY)) && args+=(--dry-run)
  ((NO_PACKAGES)) && args+=(--no-packages)
  # Not piped through anything: sudo and pacman prompts end without a newline and would
  # stay hidden in a pipe.
  "$REPO/bin/mercury-hardware-setup" "${args[@]}" || say "  some hardware steps failed: run mercury-hardware-setup again"
}

user_steps() {
  if ((DOTFILES)); then
    say "7. dotfiles"
    if ((DRY)); then
      "$REPO/bin/mercury-dotfiles-install" --dry-run
    else
      "$REPO/bin/mercury-dotfiles-install"
    fi
  else
    say "7. dotfiles: skipped (pass --dotfiles to install dotfiles/ into your home)"
  fi

  say "8. Mercury Shell links"
  if ((DRY)); then
    "$REPO/bin/mercury-install" --dry-run
  else
    "$REPO/bin/mercury-install"
  fi
}

if ((USER_ONLY)); then
  say "1-6. skipped (--user-only): packages, lock PAM file, session PATH, services, login screen and system files need root"
else
  system_steps
fi

if ((SYSTEM_ONLY)); then
  say "7-8. skipped (--system-only): run ./install.sh --user-only as your own user"
  exit 0
fi

user_steps

cat <<'EOF'

Done. Next steps:
  - Log in to a niri session: the login screen (greetd, from the next boot), your display
    manager's niri entry, or niri-session from a tty. niri starts the shell (qs -c mercury).
  - Check the niri config:   niri validate -c ~/.config/niri/config.kdl
  - Check the shell:         qs -c mercury ipc call launcher toggle
EOF
