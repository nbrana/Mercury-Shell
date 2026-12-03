# Mercury Shell

A desktop for the niri Wayland compositor: a Quickshell bar, launcher, menus, lock screen,
notifications, and the niri settings that go with them. It ports Omarchy's Hyprland desktop
to niri. The port plan is in `docs/ARCHITECTURE.md`.

## Install

Arch Linux, on the official repositories. Clone the repo, then run the install script as your
own user. It asks for sudo for packages, the lock screen PAM file, and services.

    git clone <this repo> ~/Projects/Mercury-Shell
    cd ~/Projects/Mercury-Shell
    ./install.sh

Options:

- `--dry-run` prints every step and changes nothing.
- `--minimal` installs `packages/required.txt` only, not `packages/optional.txt`.
- `--dotfiles` also installs `dotfiles/` into your home. It replaces `~/.bashrc`; a backup is kept.
- `--user-only` skips the sudo steps, to re-link after a change.

The lists are `packages/required.txt` and `packages/optional.txt`. Both use official
repository names only.

### Installing Arch with the packages

`archinstall/user_configuration.json` is an archinstall config that adds the same packages.
It leaves out the disk, locale, timezone, hostname, and user settings, so archinstall asks
for those.

To make a live USB with the config on it, use `archinstall/make-usb.sh`. It erases the stick:

    archinstall/make-usb.sh ~/Downloads/archlinux-x86_64.iso /dev/sdX          # plan only
    sudo archinstall/make-usb.sh ~/Downloads/archlinux-x86_64.iso /dev/sdX --write

It refuses any disk that is not USB. On the live ISO, run:

    mkdir -p /mnt/mercury && mount LABEL=MERCURY /mnt/mercury
    archinstall --config /mnt/mercury/user_configuration.json

After the first boot, clone the repo and run `./install.sh --user-only` to link the config.
Regenerate the archinstall file after editing a package list with `archinstall/make-config.sh`.

## Use

Log in to a niri session. niri starts the shell (`qs -c mercury`) from its config. Check the
config with `niri validate -c ~/.config/niri/config.kdl`.

`Super+K` opens the keybindings menu, which lists every bind. `Super+Escape` opens the system
menu. The shell's commands are `qs -c mercury ipc call <target> <function>`; the full list of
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
  `qs -c mercury ipc call dock grid`, and searches and launches. `Super+Space` opens the launcher.
- **Menu** (`Menu/`): the launcher and the system menus. Rows come from `shell/Menu/menu.json`.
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
- `archinstall/`: the archinstall config and the script that generates it.
- `shell/`: the Quickshell config. `shell.qml` is the entry point; `Bar/`, `Menu/`,
  `Overlays/` (lock, sleep, OSD, dock, notifications, and so on), `Services/` (niri, audio,
  network, and so on), `Commons/` (theme, config, helpers), `Ui/` (shared pieces).
- `niri/mercury.kdl`: the niri settings, included from `~/.config/niri/config.kdl`.
- `bin/`: `mercury-*` commands, linked into `~/.local/bin` by `bin/mercury-install`. Notable ones:
  `mercury-config` (shell settings), `mercury-notify`, `mercury-agent`, `mercury-network-*`,
  `mercury-update-check` (exit 0 pending, 1 up to date, 2 missing), and `mercury-update-run`.
- `dotfiles/`: shell, terminal, and editor config, installed with `--dotfiles`.
- `themes/`: colour themes and wallpapers. The wallpapers are in Git LFS.
- `docs/ARCHITECTURE.md`: how the pieces fit, and who owns what.

`omarchy/` is an ignored, read-only reference clone of Omarchy.
