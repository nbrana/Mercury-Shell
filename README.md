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

The shell's commands are `qs -c mercury ipc call <target> <function>`. The keybinds in
`niri/mercury.kdl` list them, and `Super+K` opens the keybindings menu.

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
- `bin/`: `mercury-*` commands, linked into `~/.local/bin` by `bin/mercury-install`.
- `dotfiles/`: shell, terminal, and editor config, installed with `--dotfiles`.
- `themes/`: colour themes and wallpapers. The wallpapers are in Git LFS.
- `docs/ARCHITECTURE.md`: how the pieces fit, and who owns what.

`omarchy/` is an ignored, read-only reference clone of Omarchy.
