# Mercury Shell

A desktop for the niri Wayland compositor: a Quickshell bar, launcher, menus, lock screen,
notifications, and the niri settings that go with them. It ports Omarchy's Hyprland desktop
to niri. The port plan is in `docs/ARCHITECTURE.md`.

## Install

Arch Linux, on the official repositories. There are two ways in: onto an Arch system you
already have, or a new install from one USB stick.

### Onto an existing Arch system

Clone the repo, then run the install script as your own user. It asks for sudo for packages,
the lock screen PAM file, the session PATH, services (printing, mDNS and the ufw firewall
among them), the login screen, Omarchy's system tuning (`etc/`, `usr/`) and the hardware
fixes for your machine (`mercury-hardware-setup`).

    git clone <this repo> ~/.local/share/mercury
    cd ~/.local/share/mercury
    ./install.sh

Any path works for the clone: the desktop runs from wherever it is (see "How the install
works" below). Options:

- `--dry-run` prints every step and changes nothing.
- `--minimal` installs `packages/required.txt` only, not `packages/optional.txt`.
- `--dotfiles` also installs `dotfiles/` into your home. It replaces `~/.bashrc`; a backup is kept.
- `--user-only` skips the root steps, to re-link after a change.
- `--system-only` runs only the root steps (as root it needs no sudo). `--no-packages` skips
  the package step.

The lists are `packages/required.txt` and `packages/optional.txt`. Both use official
repository names only.

Then log out and back in: `/etc/profile.d/mercury.sh` only reaches a new session.

### A new install from one USB stick

`archinstall/make-usb.sh` writes the Arch ISO to a stick and adds a `MERCURY` partition with
the archinstall config, this repo (a git bundle of the checked-out branch), its wallpapers,
and `archinstall/post-install.sh`. It erases the stick and refuses any disk that is not USB:

    archinstall/make-usb.sh ~/Downloads/archlinux-x86_64.iso /dev/sdX          # plan only
    sudo archinstall/make-usb.sh ~/Downloads/archlinux-x86_64.iso /dev/sdX --write

Only committed work goes on the stick; the plan says when there are uncommitted changes.
Boot the stick, then run:

    mkdir -p /run/mercury && mount LABEL=MERCURY /run/mercury
    bash /run/mercury/mercury-setup.sh

`mercury-setup.sh` asks which disk to install to (the stick is never offered) and has you type
its name to confirm that it will be erased. It then adds archinstall's best-effort layout for
that disk, with btrfs, to the config and starts archinstall:

- GPT on UEFI, MBR on BIOS; a 1 GiB FAT32 `/boot` (the ESP on UEFI)
- btrfs on the rest, `compress=zstd`, subvolumes `@` (/), `@home`, `@log` (/var/log) and
  `@pkg` (/var/cache/pacman/pkg)
- Snapper configs `root` and `home` with the timeline and cleanup timers, readable by your
  account, so the system menu's snapshot rows work
- GRUB, with every root snapshot in its boot menu ("Arch Linux snapshots", kept up to date by
  `grub-btrfsd`). A snapshot boots with a RAM overlay on top, like a live CD: it runs normally,
  and changes made while booted into it are lost at the next reboot
- Restoring a snapshot (system menu → Snapshots, or `mercury-snapshot-restore <n>`) makes it
  the `@` subvolume from the next boot. The system it replaces is kept as
  `@.pre-restore-<time>` on the btrfs top level until you delete it
- A baseline snapshot of the finished install, the point System → Snapshots → Factory Reset
  (`mercury-system-factory-reset`) returns the system to, keeping your account and `/home`

It is the same layout archinstall's "Use a best-effort default partition layout" builds; the
script writes it because a saved layout names one disk and its sizes. `--disk /dev/X` skips the
question, `--dry-run` prints the config, and `--no-disk` leaves the disk to archinstall's menu.

archinstall shows its menu with the layout filled in and asks for the locale, timezone,
hostname, user and password. Nothing is written before you choose Install. It installs the
packages, and its last step runs `post-install.sh` in the new system. That step clones the repo
to the new account's `~/.local/share/mercury` (origin set to this repo's), puts the wallpapers in
place, and runs `install.sh --system-only --no-packages` and then `install.sh --user-only
--dotfiles` as that user. Reboot, and the login screen (greetd) starts niri and Mercury. No
network is needed for any of it after the packages.

If the stick's partition is missing, archinstall still installs the packages; clone the repo
after the first boot and run `./install.sh`. Regenerate the archinstall config after editing a
package list with `archinstall/make-config.sh`.

### How the install works

Mercury splits its files by owner:

- **The repo's code is linked, not copied.** `~/.config/quickshell/mercury` → `shell/`, each
  `bin/mercury-*` → `~/.local/bin`, and `~/.config/mercury/niri/mercury.kdl` →
  `niri/mercury.kdl`. Updating is `git pull` then `bin/mercury-install`: nothing is copied, so
  nothing goes stale. `mercury-install` links new commands, removes links to commands that are
  gone, and replaces links left by a checkout in another place.
- **Your settings are files you own.** `~/.config/niri/config.kdl` (anything below its
  include line overrides Mercury), `~/.config/mercury/shell.json`, the generated
  `~/.config/mercury/niri/*.kdl`, the theme, and the dotfiles are written once and never
  linked. Put personal changes there, not in the repo's files.
- **System files are copied** by `install.sh` with root: `/etc/pam.d/mercury-lock`,
  `/etc/profile.d/mercury.sh` and `/etc/greetd/config.toml`. Re-run `./install.sh` after
  they change in the repo.

Since the links point into the checkout, the desktop runs whatever is checked out there:
switching branches switches the desktop. Keep a separate clone for development if you want
the desktop to stay on `main`.

## Use

Log in to a niri session: greetd's login screen, your display manager's niri entry, or
`niri-session` from a tty. niri starts the shell (`qs -c mercury`) from its config. Check the
config with `niri validate -c ~/.config/niri/config.kdl`.

`Super+K` opens the keybindings menu, which lists every bind. `Super+Space` opens the Mercury
menu and `Super+Escape` the system menu. The shell's commands are `qs -c mercury ipc call <target> <function>`; the full list of
targets is in `docs/ARCHITECTURE.md` (IPC targets).

## Features

- **Top bar** (`Bar/`): one per monitor, on any edge. Sections are left, centre, and right.
  Widgets are set by `bar.layout` in `~/.config/mercury/shell.json`. Background is none,
  glassy (blurred by niri), or opaque. Double-click empty bar space to cycle it. Drag a widget
  to move it, or drag empty space to move the bar to another edge. Panels open from each
  widget and take keyboard keys (Tab and Shift+Tab move between panels).
- **Dock** (`Overlays/Dock.qml`): pinned and running apps on one edge. It hides until you
  reach the edge. Drag it to another edge, drag icons to reorder, and right-click for
  minimise, restore, and close. The app grid opens from the dock's apps button or
  `qs -c mercury ipc call dock grid`, and searches and launches. `Super+Alt+Space` opens it.
- **Menu** (`Menu/`): the launcher and the system menus. Rows come from `shell/Menu/menu.json`.
  `Super+Space` or the bar's menu button opens the Mercury menu (apps, capture, toggles,
  style, setup, install, system, ...), `Super+Alt+Space` the app grid,
  `Super+Shift+Alt+Space` the app launcher as a list, `Super+Escape` the system menu. These
  follow Omarchy's layout.
- **Notifications** (`Overlays/Notifications.qml`, `Services/Notifier.qml`): toasts, a
  history view (`notifications showHistory`), and do-not-disturb. Use `bin/mercury-notify`
  to send a notification with click actions. A raw `notify-send` gets no click commands.
- **Panels**: audio, microphone, Bluetooth, network (with Wi-Fi, DNS, speed test, and QR),
  Tailscale, weather, display, power, camera, media, the Elsewhen clocks, Dropbox, and the
  agents panel. Each shows only when its command is installed, or with an install hint.
- **Overlays**: lock screen, idle and sleep, OSD, clipboard history, emoji, image picker,
  reminders, screenshots and recording, polkit prompts, and the background picker.
- **Settings from the shell**: `bin/mercury-config get|set|unset <dotted.path>` edits
  `~/.config/mercury/shell.json` (atomic, with `--dry-run`). The bar, dock, and theme menus
  call it.
- **Agents**: `bin/mercury-agent` manages accounts, the default agent, and local ollama
  models (`status`, `default`, `account`, `launch`, `model`).
- **Passwordless modes**: `bin/mercury-security-sudo` and `bin/mercury-security-login`
  print the commands to run (they need root). `active` reports whether a mode is on.
- **App theming**: a theme change reaches the terminals, editors (Neovim, Helix, VS Code and
  its forks), Obsidian, Chromium-family browsers, Qt apps (qtengine), fcitx5, gum and RGB
  keyboards, as Omarchy's does.
- **Install menu extras**: Gaming (Steam, Lutris, Heroic, RetroArch, Moonlight and more:
  `mercury-gaming`), Web Apps (`mercury-webapp`: a site in its own window), and Trigger →
  Transcode (`mercury-transcode`: a smaller picture or video for sharing).
- **System**: `mercury-hardware-setup` (drivers and fixes per machine),
  `mercury-network-handover` (moves the network from iwd/systemd-networkd to
  NetworkManager), `mercury-setup-secure-boot` (the sbctl steps for this machine), and
  `mercury-migrate` (one-time updates of your files after a `git pull`; `mercury-install`
  runs it).

## Keys for the bar and panels

- `Super+M` minimises the focused window to the dock. `Super+Shift+Space` toggles the bar. `bar background cycle` cycles its background.
- `bar position <edge>` moves it. `mercury-config set bar.position '"left"'` does the same
  from a script.
- In a panel: j/k or the arrows move, h/l adjust a row, Enter activates, Esc closes, and Tab
  moves to the next panel.

## Lock screen

The lock screen uses PAM service `mercury-lock` (`pam/mercury-lock`, installed to
`/etc/pam.d/mercury-lock`). Without that file the shell refuses to lock, so you are never
locked out with no way back in.

The shell locks before sleep, including lid close. It holds a systemd delay inhibitor and
releases it once the lock is up. If there is no lock to show, the sleep goes ahead and a
notification says so. If the lock takes more than 10 seconds to appear, the sleep goes ahead
without a notification.

## Monitors

`bin/mercury-monitor-list` lists outputs. `bin/mercury-monitor-set NAME --scale S` saves a
mode, scale, or position. The built-in panel `eDP-1` defaults to scale 2 (see
`niri/mercury.kdl`). A saved setting replaces that default, and the first save for a monitor
keeps the scale it is using.

## Layout

- `install.sh`: the installer. `packages/`: the package lists. `pam/`: the lock screen PAM file.
  `etc/` and `usr/`: system files copied to the same paths. `libexec/`: root helpers run
  through pkexec. `migrations/`: one-time updates of user files (`mercury-migrate`).
- `archinstall/`: the archinstall config, the script that generates it, the USB stick writer,
  and `post-install.sh`, which finishes the install inside the new system.
- `shell/`: the Quickshell config. `shell.qml` is the entry point; `Bar/`, `Menu/`,
  `Overlays/` (lock, sleep, OSD, dock, notifications, and so on), `Services/` (niri, audio,
  network, and so on), `Commons/` (theme, config, helpers), `Ui/` (shared pieces).
- `niri/mercury.kdl`: the niri settings, included from `~/.config/niri/config.kdl`.
- `bin/`: `mercury-*` commands, linked into `~/.local/bin` by `bin/mercury-install`. Notable ones:
  `mercury-config` (shell settings), `mercury-notify`, `mercury-agent`, `mercury-network-*`,
  `mercury-update-check` (exit 0 pending, 1 up to date, 2 missing), and `mercury-update-run`.
- `dotfiles/`: shell, terminal, and editor config, installed with `--dotfiles`.
- `themes/`: colour themes and wallpapers. The wallpapers are in Git LFS.
- `docs/ARCHITECTURE.md`: how the pieces fit, and who owns what. `docs/PARITY.md`: what was
  ported from Omarchy, what was left out and why.
- `tools/`: `mercury-measure` (the shell's footprint) and `parity-check.sh` (what Omarchy
  has that Mercury does not, minus `parity-skips.txt`).

`omarchy/` is an ignored, read-only reference clone of Omarchy.
