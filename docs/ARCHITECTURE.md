# Mercury Shell architecture

Mercury is Omarchy's desktop (bar, menu, overlays, services) ported from Hyprland to
niri. The shell is one Quickshell config in `shell/`. Omarchy's source is in
`omarchy/` (ignored reference clone). The decisions below come from the feature table
in the "Omarchy to Mercury Port Plan" doc.

## Layout

```
shell/
  shell.qml            root: instantiates every module. Lead-owned.
  defaults.json        shipped settings. Lead-owned.
  Commons/             singletons: Config, Theme, Util. Lead-owned.
  Services/            singletons: state and actions. One owner per file (below).
  Ui/                  shared visual primitives: Card, Icon. Lead-owned.
  Bar/                 the bar, per monitor, and its widgets and popups.
  Menu/                launcher and the menu tree.
  Overlays/            overlay windows and per-monitor surfaces.
niri/                  niri config fragments and install helpers.
bin/                   mercury-* commands (plain shell, argv-safe).
themes/                theme palettes.
docs/                  this file.
```

The shell runs as a Quickshell config named `mercury`. `bin/mercury-install` links
`~/.config/quickshell/mercury` to `shell/`, and links every `bin/mercury-*` script into
`~/.local/bin`. Scripts and keybinds call them by name (`mercury-theme-set catppuccin`).
Run and control the shell with:

```
qs -c mercury                             # start (done by niri on login)
qs -c mercury ipc call <target> <fn> ...  # control it from keybinds and scripts
```

## Conventions

- Singletons: `pragma Singleton` plus a line in that folder's `qmldir`. Import with
  `import qs.Commons`, `import qs.Services`, `import qs.Ui`.
- Overlay and bar folders are plain folder imports (`import "Overlays"`). No qmldir.
- Colours and sizes come from `Theme` (`qs.Commons`). Never hard-code them.
- Settings come from `Config.get("section.key", fallback)`. User overrides live in
  `~/.config/mercury/shell.json`. Shipped defaults are in `shell/defaults.json`.
- Theme choice is in `~/.config/mercury/theme/colors.json` (shell palette, written by
  `bin/mercury-theme-set`).
- State shared across modules goes in a `Services/` singleton. Never reach into
  another module's internals.
- Compositor work goes through `Niri` (`qs.Services`). Do not call `niri` from a
  module directly unless the module is the owner of that feature.
- Run external commands with argv lists (`Util.run([...])`, `Util.capture([...], cb)`).
  Avoid shell strings. When a shell is needed, quote arguments.
- Every file starts with a comment saying what it is for. Keep it short.
- Lint with `qmllint` as described under "Checking your work". Do not start `qs` or
  `niri` against the live session. The live session is Omarchy on Hyprland.

## Ownership

Each owner edits only the paths listed. Shared files are read-only to them.

| Owner | Paths |
| --- | --- |
| lead | `shell.qml`, `defaults.json`, `Commons/`, `Ui/`, `Services/Niri.qml`, `Services/qmldir`, `docs/` |
| bar-status | `Bar/` (all), `Services/Audio.qml`, `Network.qml`, `Bluetooth.qml`, `Power.qml`, `Sysmon.qml`, `Tailscale.qml`, `Weather.qml` |
| menu | `Menu/` (all), `Services/Apps.qml`, `Menu/menu.json`, `bin/mercury-pick` |
| overlays-a | `Overlays/Clipboard.qml`, `Emoji.qml`, `Emoji*` data files, `ImagePicker.qml`, `Reminders.qml`, `Services/ClipHistory.qml`, `Services/ReminderStore.qml` |
| overlays-b | `Overlays/Notifications.qml`, `Osd.qml`, `Dock.qml`, `Polkit.qml`, `Background.qml`, `Services/Notifier.qml` |
| lock-capture | `Overlays/Lock.qml`, `Idle.qml`, `Toggles.qml`, `Capture.qml`, `Services/NightLight.qml`, `StayAwake.qml`, `Recording.qml`, `bin/mercury-capture-*`, `bin/mercury-toggles-*` |
| niri-config | `niri/`, `bin/mercury-install`, `bin/mercury-niri-*`, `bin/mercury-monitor-*`, `bin/mercury-input-*` |
| theme | `themes/`, `bin/mercury-theme-*`, `bin/mercury-font-*`, `bin/mercury-icons-*`, `bin/mercury-background-*` |
| system-apps | `bin/mercury-system-*`, `bin/mercury-default-*`, `bin/mercury-network-*`, `bin/mercury-power-*`, `bin/mercury-security-*`, `bin/mercury-update-*`, `bin/mercury-snapshot-*`, `bin/mercury-dotfiles-*`, `dotfiles/` |

If you need a change in a file you do not own, say so in your report. The lead
applies it. Do not edit the file yourself.

## Decisions from the port plan

Taken from the doc. Where a row and the open-question answer disagree, the row wins.

- **Port:** clock, workspaces, Omarchy menu button, active window title, system
  tray, indicators, status panels (audio, mic, Bluetooth, network, power, monitor,
  Tailscale), weather, agents widget.
- **Port, with the change noted:**
  - Omarchy menu: as a launcher-style menu for launching apps (menu owner).
  - Weather: the weather widget only. No Elsewhen world clock.
  - Other widgets: only the agents widget. Keyboard layout, camera, system update and
    Shure MV7+ are skipped.
  - Screenshots: use niri's built-in screenshot actions, not Omarchy's capture scripts.
  - Monitor setup and window behavior: port as niri equivalents. (The open-question
    answer said skip these. The row-level answer is followed, and the lead will confirm.)
- **Skip:** window layouts (niri scrolls natively), Quake console, text/QR/colour
  tools, transcode and send, dictation, rearranging and hiding the bar, web apps,
  gaming, Windows VM.
- **Keep:** launcher keybind on Super+Space. The launcher opens on the focused monitor.
  The layout format of `shell.json` stays, simplified.

## Services and their APIs

Every singleton listed here exists in `Services/qmldir` now. Until its owner
implements it, it is an empty placeholder, so reads return `undefined`. Write
consumers defensively: `Notifier.dnd === true` rather than `if (Notifier.dnd)` where
an undefined default would matter.

### Niri (lead, done)
- `workspaces`: `[{ id, idx, name, output, isActive, isFocused, isUrgent, activeWindowId }]`
- `windows`: `[{ id, title, appId, pid, workspaceId, isFocused, isFloating, isUrgent }]`
- `focusedWindow`, `focusedOutput` (output name), `focusedScreen` (ShellScreen or null)
- `outputs`: `name -> { name, make, model, width, height, scale, x, y }`
- `keyboardLayouts`, `keyboardLayoutIndex`, `overviewOpen`
- `action(argsArray)`, `focusWorkspace(ws)`, `focusWindow(id)`, `closeWindow(id)`
- `request(argsArray, done(json))` for `niri msg -j <args>`

### Audio (bar-status)
`volume` (0 to 1), `muted`, `sinkName`, `sourceMuted`, `setVolume(v)`, `toggleMute()`,
`toggleSourceMute()`. Built on Quickshell.Services.Pipewire. The OSD reads these.

### Notifier (overlays-b)
`dnd` (bool), `count` (unread), `toggleDnd()`, `setDnd(bool)`, `clear()`. The bar
indicators read `dnd`.

### NightLight, StayAwake, Recording (lock-capture)
- `NightLight`: `active`, `toggle()`.
- `StayAwake`: `active`, `toggle()`.
- `Recording`: `active`, `start(mode)` where mode is `screen` or `region`, `stop()`.

### ReminderStore (overlays-a)
`count` (pending), `add(text, whenIso)`, `remove(id)`. The bar indicators read `count`.

### ClipHistory (overlays-a)
`entries` (newest first), `copy(id)`, `remove(id)`, `clear()`.

### Apps (menu)
`entries` (desktop entries, filtered), `launch(entry)`, `search(text)`.

### Power, Network, Bluetooth, Sysmon, Tailscale, Weather (bar-status)
Each owns its own state and actions. Document them in the report. The menu and
toggles consume them through the bar's panels, not directly.

## Modules and their IPC targets

Each module creates its own `IpcHandler`. Call with `qs -c mercury ipc call <target> <fn>`.

| Module | IPC target and functions |
| --- | --- |
| `Menu/Menu.qml` | `launcher toggle`; `menu open <id>`, `menu toggle` |
| `Overlays/Clipboard.qml` | `clipboard toggle` |
| `Overlays/Emoji.qml` | `emoji toggle` |
| `Overlays/ImagePicker.qml` | `imagepicker open <dir> <resultFile>` |
| `Overlays/Reminders.qml` | `reminders toggle` |
| `Overlays/Notifications.qml` | `notifications toggleDnd`, `notifications clear` |
| `Overlays/Dock.qml` | `dock toggle` |
| `Overlays/Background.qml` | `background next`, `background set <path>` |
| `Overlays/Lock.qml` | `lock lock` |
| `Overlays/Toggles.qml` | `toggles toggle` |
| `Overlays/Capture.qml` | `capture screenshot <screen\|window\|region>`, `capture record` |
| `Overlays/Osd.qml` | `osd volume up\|down\|mute`, `osd brightness up\|down` (performs the change, then shows the OSD) |
| `Bar/Bar.qml` | none |

Pickers that scripts need (menu owner): a script calls `mercury-pick` and reads the
result from stdout. Use a file handoff if IPC return values are unreliable.

## Dependencies

The packages live in `packages/required.txt` (needed to run) and `packages/optional.txt`
(features used when present). Both use official Arch repository names only. `install.sh`
installs them, and `archinstall/make-config.sh` writes the matching archinstall config. Add a
package to a list and rerun `archinstall/make-config.sh`; do not edit the JSON by hand.

Commands the shell or `bin/` calls, with the package that provides each:

- `niri` (compositor), `qs` (quickshell), `xdg-terminal-exec` and `foot` (terminal), `xwayland-satellite` (X11 apps).
- `notify-send` (libnotify), `wl-copy`/`wl-paste` (wl-clipboard), `wtype`, `cliphist`, `grim`, `slurp`, `gpu-screen-recorder`, `wlsunset`, `brightnessctl`.
- `nmcli` (networkmanager), `bluetoothctl` (bluez-utils), `upower`, `wpctl` (wireplumber), `powerprofilesctl` (power-profiles-daemon).
- `systemd-inhibit` and `busctl` (systemd), `dbus-monitor` (dbus), `setpriv` (util-linux), `pkill` (procps-ng), `gsettings` (glib2), `fc-list` (fontconfig), `xdg-mime` (xdg-utils), `update-desktop-database` (desktop-file-utils), `curl`, `jq`.
- `/etc/pam.d/mercury-lock` comes from `pam/mercury-lock`; `install.sh` installs it with sudo.
- `setpriv --pdeathsig` ties the sleep inhibitor and its monitor to the shell's life. Without it, a shell that exits leaves them running.

Omarchy-only, not in the lists: the `omarchy` package (`omarchy-dns`, `omarchy-network-band`, `omarchy-network-speedtest`, `omarchy-snapshot`), `omarchy-power-profiles-daemon`, `mise-bin`, `limine-snapper-sync`. The `mercury-network-*` and `mercury-snapshot-*` commands that call them need Omarchy installed.

## Checking your work

Quickshell's import resolver needs a `qs/` tree. Build one in your scratch directory
and lint against it:

```
S=<your scratch dir>; mkdir -p $S/lint/qs
for d in Commons Services Ui; do ln -sfn /home/nb/Projects/Mercury-Shell/shell/$d $S/lint/qs/$d; done
cd /home/nb/Projects/Mercury-Shell/shell && /usr/lib/qt6/bin/qmllint -I $S/lint -I /usr/lib/qt6/qml <your files>
```

Ignore `uncreatable-type` for `PanelWindow` and other Quickshell types, and
`unqualified` info for delegates. Fix anything that is an error or a real warning.

## Reference

- Omarchy's source for each feature: `omarchy/shell/plugins/<name>/`, `omarchy/bin/`,
  `omarchy/default/`, `omarchy/config/`, `omarchy/themes/`. Read the code for the
  behaviour, then port it. Do not copy Hyprland calls.
- Omarchy's manual: `omarchy/manual/`. The chapter for each feature is the quickest
  summary.
