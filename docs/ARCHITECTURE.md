# Mercury Shell architecture

Mercury is Omarchy's desktop (bar, panels, menus, overlays, services and keybinds) ported
from Hyprland to niri. The shell is one Quickshell config in `shell/`. Omarchy's source is in
`omarchy/` (an ignored, read-only reference clone; its shell is Quickshell too).

## Scope

The goal is full Omarchy parity for the desktop. These are the user's decisions:

- **In:** everything in the shell, bar, panels, overlays, services, menus and keybinds. This
  includes:
  - the keyboard-layout, camera, system-update, Elsewhen and MV7+ widgets;
  - rearranging the bar by drag, bar positions (top, bottom, left, right) and hiding the bar;
  - the Quake console and scratchpad (as niri named workspaces), and minimise-to-dock;
  - text (OCR), QR and colour tools; share; Dropbox; the Install and Remove menus.
- **Out:** web apps, gaming, the Windows VM, dictation, transcode, Omarchy self-update and
  release channels, Omarchy's third-party plugin system, and i18n (strings are English).
- **Packages:** official repositories by default. AUR packages are allowed but install on
  demand through `yay`, which is bootstrapped the first time it is needed. They are never
  listed in `packages/`.

## Principles

- Port the behaviour, never the Hyprland calls. See the mapping table below.
- Mercury must not need Omarchy. Write `mercury-*` scripts. Never call `omarchy-*`.
- Every feature that depends on an optional command either hides itself or shows a clear
  "install X" state when the command is missing. Use `Util.has(name)` for this.

| Hyprland / Omarchy | niri / Mercury |
| --- | --- |
| hyprctl dispatch focus, move, close | `niri msg action focus-window --id`, `move-window-to-workspace`, `close-window` (through `Niri`) |
| switchxkblayout | `switch-layout` (`Niri.switchLayout`) |
| dpms | `power-off-monitors` |
| hyprsunset | wlsunset |
| monitor eval | `niri msg output`, then `mercury-monitor-set` |
| special workspaces | named workspaces |
| groups | tabbed columns, consume/expel |
| GlobalShortcut | niri binds that run `qs -c mercury ipc call ...` |
| HyprlandFocusGrab | a click-catcher layer (Ui.Panel does this) |
| hyprpicker | `niri msg pick-color` |
| cursorpos | the click event's position |

## Layout

```
shell/
  shell.qml            root: instantiates every module. Lead.
  defaults.json        shipped settings. Lead.
  Commons/             singletons: Config, Theme, Util. Lead.
  Services/            singletons: state and actions. One owner per file (below).
  Ui/                  shared controls and windows (Panel, Button, Slider, ...). Lead.
  Bar/                 the bar (Bar.qml, WidgetSlot.qml), its widgets, and panels/.
  Menu/                launcher and the menu tree.
  Overlays/            overlay windows and per-monitor surfaces.
niri/                  niri config fragments.
bin/                   mercury-* commands (bash, argv-safe).
themes/                theme palettes.
packages/              required.txt and optional.txt (official repo names only).
docs/                  this file.
```

The shell runs as a Quickshell config named `mercury`. `bin/mercury-install` links
`~/.config/quickshell/mercury` to `shell/`, and links every `bin/mercury-*` into `~/.local/bin`.
Control it with:

```
qs -c mercury ipc call <target> <fn> [args...]
```

## Conventions

- **Imports.** Singletons use `pragma Singleton` and a line in that folder's `qmldir`. Import
  them with `import qs.Commons`, `import qs.Services` or `import qs.Ui`. `Bar/`, `Menu/` and
  `Overlays/` are plain folder imports with no qmldir.
- **Name clash.** `Overlays/Toggles.qml` (the toggles menu) and the `Toggles` service share
  a name. Any file that sees both, such as `shell.qml` or a file in `Overlays/`, imports
  `qs.Services as S` and writes `S.Toggles`.
- **Theme.** Colours and sizes come from `Theme` (qs.Commons) and `UiStyle` (qs.Ui). Never
  hard-code them.
- **Settings.**
  - Read them with `Config.get("section.key", fallback)`. Dotted paths walk objects. Objects
    merge key by key, and arrays are replaced whole.
  - Write them with `Config.set(path, value)` and `Config.unset(path)`. These update memory at
    once and persist through `bin/mercury-config`.
  - User overrides live in `~/.config/mercury/shell.json`. The shipped defaults are
    `shell/defaults.json`.
  - From scripts, use `mercury-config get [-r] <path>`, `set [--dry-run] <path> <json>` and
    `unset [--dry-run] <path>`. Each edit is an atomic jq rewrite, serialised with flock.
- **Shared state** goes in a `Services/` singleton. Never reach into another module's
  internals.
- **Compositor work** goes through `Niri` (qs.Services). Only call `niri` directly for
  something you own.
- **External commands** take argv lists: `Util.run([...])` and `Util.capture([...], done(out,
  code), {cwd})`. Never build a shell string with untrusted data. When a shell is needed,
  pass the values as `"$1"` arguments.
- **Scripts.**
  - Start with `#!/usr/bin/env bash` and `set -euo pipefail`.
  - Bad arguments call `usage()` and `exit 2`.
  - Anything that writes system state takes `--dry-run`.
  - Steps that need root run from a menu row with `terminal: true`, or print the command.
    Never run `sudo` non-interactively.
- **Comments.** Every file starts with a short comment saying what it is for and its API.
- **The live session.** This machine runs the live Mercury session. Agents never start,
  kill or restart `qs`/`quickshell` or niri, never run `sudo` or install packages, and never
  run `git commit`, `checkout`, `reset` or `stash`. Read-only queries are fine, such as
  `niri msg -j ...`, `niri validate` and `pacman -Si`. `~/.config/mercury/niri/mercury.kdl`
  links to `niri/mercury.kdl`, so niri reloads every saved edit to it at once. Run
  `niri validate` before saving. The lead runs the only live test.

## Ownership

Each owner edits only the paths listed. Every other file is read-only to them. If you need a
change in a file you do not own, put the exact edit in your report, and the lead applies it.

| Owner | Paths |
| --- | --- |
| lead | `shell.qml`, `defaults.json`, `Commons/`, `Ui/`, `Bar/Bar.qml`, `Bar/WidgetSlot.qml`, `Bar/panels/{PanelPopup,Slider,ItemRow}.qml`, `Services/{Niri,Media,Toggles,Updates}.qml`, `Services/qmldir`, `bin/mercury-install`, `bin/mercury-config`, `packages/`, `install.sh`, `archinstall/`, `docs/`, `README.md` |
| A. bar-widgets | `Bar/*Widget.qml` (except Agents), `Bar/StatusButton.qml`, `Bar/Glyphs.js`, `Workspaces.qml`, `ActiveWindow.qml`, `MenuButton.qml`, `TrayWidget.qml`, new widgets (`MediaWidget`, `SystemUpdateWidget`, `KeyboardLayoutWidget`, `SpacerWidget`, `CommandWidget`, ...) and their panels (`Bar/panels/{Calendar,Media,Tray,Indicators}*`), drag-rearrange |
| B. panels-system | `Bar/panels/{Audio,Microphone,Bluetooth,Power,Display,Monitor,Camera,Mv7plus}*`, `Bar/{DisplayWidget,CameraWidget,Mv7plusWidget}.qml`, `Services/{Audio,Bluetooth,Power,Battery,Sysmon}.qml`, `bin/mercury-power-*`, `bin/mercury-audio-*` |
| C. panels-net | `Bar/panels/{Network,Tailscale,Weather,Elsewhen,Dropbox,WifiQr,Speedtest}*`, `Bar/{ElsewhenWidget,DropboxWidget}.qml`, `Services/{Network,Tailscale,Weather}.qml`, `bin/mercury-network-*`, `bin/mercury-disk-speedtest` |
| D. notifications | `Overlays/Notifications.qml`, new `Overlays/Notification*` files, `Services/Notifier.qml`, `bin/mercury-notify` |
| E. overlays | `Overlays/{Lock,Idle,Sleep,Osd,Background,Polkit,Clipboard,ImagePicker,Dock}.qml`, `Services/{ClipHistory,NightLight,StayAwake}.qml`, `pam/`, `bin/mercury-screensaver-*`, `bin/mercury-osd`, `bin/mercury-background-*` |
| F. menu-system | `Menu/`, `Services/{Apps,Recording,ReminderStore}.qml`, `Overlays/{Emoji,Reminders,Toggles,Capture}.qml`, `bin/mercury-pick`, `bin/mercury-{pkg,install-*,remove,system,capture,share,setup,update,launch,theme,font,icons,security,snapshot,dotfiles,default}-*` (note: `bin/mercury-install` itself is the lead's) |
| G. niri-config + agents | `niri/` (after Phase 0), `bin/mercury-niri-*`, `bin/mercury-monitor-*`, `bin/mercury-input-*`, `Bar/AgentsWidget.qml`, `Bar/panels/AgentsPanel.qml` |

Cross-area contracts:
- B's Display panel persists through `mercury-monitor-set`, which belongs to G. B asks for
  the new flags (`--mode`, `--transform`, `--position`) in its report.
- F owns `mercury-update-check`. `Services/Updates.qml` depends on its `--count` output and
  exit codes: 0 means pending, 1 up to date, 2 checkupdates missing.

## Settings in defaults.json

- `bar`:
  - `height`: horizontal thickness. `verticalWidth`: vertical thickness, default height + 4.
  - `position`: `top` | `bottom` | `left` | `right`.
  - `background`: `none` | `glassy` | `opaque`.
  - `mist`: true (default) puts a soft Theme.background haze behind a `none` bar, for contrast over bright wallpapers.
  - `layout`: the sections below.
- `bar.layout`: sections `left`, `centerBegin`, `center`, `centerEnd`, `right` and `tray`.
  - Each section is a list of `{ "id": "...", ...settings }`. A bare id string still works.
  - The `center` box is centred on the bar. `centerBegin` and `centerEnd` hang off its edges.
  - `tray` holds what the tray widget shows in its drawer.
  - The default order follows Omarchy's `config/omarchy/shell.json`.
- `battery`: `lowThreshold` (10) and `criticalThreshold` (5).
- `dock`: `position` (`bottom`), `visibility` (`always` | `first-app` | `hidden` | `off`),
  `backdrop` (true) and `pinned`.
- `idle`, `nightlight`, `clock`, `lockscreen`: as before.

## Bar

`Bar/Bar.qml` is a `Scope`. Inside it, a `Variants` creates one `PanelWindow` per screen,
with the layer namespace `mercury-bar` on the Top layer. Widgets get that window as `bar`.
It exposes:

- **Screen and shape:** `modelData` (its ShellScreen), `screen`, `position`, `vertical`,
  `thickness`, `background`, `layout` (normalised: every section is a list of objects),
  `spacing`.
- **Panels:**
  - `activePanel`: the open panel id, or "" when none is open. One panel per bar is open at
    a time.
  - `cyclePanel(panelId, step)`: Tab. It moves to the next panel in the same region. The
    three center sections count as one region. When the region holds only this panel,
    it moves along the whole bar instead.
  - `togglePanelAt(section, n)`: toggles the n-th visible panel of a section, counting
    from 1.
- **Other:** `launcherWindow` (the Menu), `barRoot` (the Scope), `entries(section)`.
- **Layout writers** (they persist with `Config.set`):
  - `moveWidget(id, section, index)`
  - `moveEntry(fromSection, fromIndex, toSection, toIndex)`
  - `removeEntry(section, index)`
  - `setWidgetSetting(id, key, value)`, where `null` removes the key
  - `setPosition(p)`, `setBackground(b)`, `cycleBackground()`

Behaviour:
- **Hiding.** The bar hides while `~/.local/state/mercury/toggles/bar-off` exists. The
  `Toggles` service watches that file.
- **Background.** Double-clicking empty bar space cycles none, glassy and opaque.
  - `none` draws no fill, and widgets use the Theme foreground.
  - `opaque` fills with `Theme.background`.
  - `glassy` tints a separate surface beneath the bar (namespace `mercury-bar-glass`,
    Bottom layer, no input). niri blurs that surface through the `layer-rule` in
    `niri/mercury.kdl`. The bar's own surface is never blurred, so a clear bar stays clear.

`Bar/WidgetSlot.qml` maps an entry to a widget file and loads it. It gives the widget these
properties, but only the ones the widget declares:
- `bar`;
- `settings`: the entry without its `id`;
- `orientation`: `Qt.Horizontal` or `Qt.Vertical`;
- `section`;
- `outputName`.

In a vertical bar a slot is `thickness` wide, and widgets should adapt to that width. An
unknown id loads nothing. The slot carries `isBarSlot`, `section` and `slotIndex`; the bar
uses them to order panels.

The ids and the files they load:
- `menu`, `workspaces`, `activeWindow`, `clock`, `indicators`, `tray`, `audio`, `microphone`,
  `bluetooth`, `network`, `power`, `tailscale`, `weather`, `agents`: as before.
- `media` → MediaWidget, `systemUpdate` → SystemUpdateWidget, `keyboardLayout` →
  KeyboardLayoutWidget, `spacer` → SpacerWidget.
- `elsewhen` → ElsewhenWidget, `camera` → CameraWidget, `mv7plus` → Mv7plusWidget,
  `dropbox` → DropboxWidget.
- `display` → DisplayWidget. `sysmon` → MonitorWidget (CPU/RAM).
- `monitor` → DisplayWidget, or MonitorWidget when DisplayWidget is missing.
- Custom modules:
  - `{ "type": "command" }`, or an entry with `exec`, loads CommandWidget.qml.
  - `{ "type": "qml" }`, or an entry with `source`, loads
    `~/.config/mercury/bar/modules/<id>.qml`, or the file named by `source`.

## Services and their APIs

Read services defensively, so a placeholder or a missing command never breaks a binding.
Write `Notifier.dnd === true` rather than relying on a truthy undefined.

### Niri (lead)
- **State:**
  - `workspaces`: `[{ id, idx, name, output, isActive, isFocused, isUrgent, activeWindowId }]`
  - `windows`: `[{ id, title, appId, pid, workspaceId, isFocused, isFloating, isUrgent }]`
  - `focusedWindow`
  - `focusedOutput` (the output name) and `focusedScreen` (a ShellScreen, or null)
  - `outputs`: `name -> { name, make, model, width, height, scale, x, y }`
  - `keyboardLayouts`, `keyboardLayoutIndex`, `keyboardLayout` (the active name), `overviewOpen`
- **Actions:**
  - `action(argsArray)`, `focusWorkspace(ws)`, `focusWindow(id)`, `closeWindow(id)`
  - `switchLayout("next" | "prev" | index)`
  - `request(argsArray, done(json))`: runs `niri msg -j <args>`
  - `screenNamed(name)`

### Media (lead; consumers: A media widget, E OSD)
Built on Quickshell.Services.Mpris, and ported from Omarchy's media service.

How it picks the active player:
1. The player the user picked, if it is playing.
2. Otherwise the player that started playing first. One with a live PipeWire stream wins,
   and `playerctld` proxies lose.
3. Otherwise an idle player.

- **Players:** `players`, `activePlayer`, `hasPlayer`, `hasMedia`, `playing`.
- **Track:** `title`, `artist`, `album`, `artUrl`, `identity`.
- **Position:** `position` and `length`, in seconds. `position` ticks once a second while
  playing. `positionSupported`.
- **Capabilities:** `canGoNext`, `canGoPrevious`, `canTogglePlaying`.
- **Actions:** `playPause()`, `play()`, `pause()`, `next()`, `previous()`. Each returns true
  when it was handled.
- **Sources:** `sourceNext()` and `sourcePrevious()` make the next or previous player
  active.
- **Helpers:** `selectPlayer(key)`, `playerKey(p)`, `labelFor(p)`.
- **Signal:** `feedback(message, icon)` fires after each action, for the media OSD. `icon` is
  one of `media`, `media-play`, `media-pause`, `media-next`, `media-previous` or
  `media-source`.

### Battery (created by the lead, then owned by B)
Built on UPower's displayDevice, and ported from Omarchy's battery service.
- **State:**
  - `present`, `level` (0-100), `charging`, `discharging`, `fullyCharged`, `onBattery`
  - `timeToEmpty` and `timeToFull`, in seconds; 0 when unknown
  - `rate` (W), `energy` and `energyCapacity` (Wh)
  - `health` (-1 when unknown), `healthSupported`
- **Warnings:** a `notify-send` warning at `battery.lowThreshold` (10%) and a critical one at
  `battery.criticalThreshold` (5%). Each fires once per discharge cycle.
- **Charge limit:**
  - `chargeLimit` is `on`, `off`, `mixed`, `unsupported`, or "" while unknown. It comes
    from `mercury-power-battery status`.
  - `setChargeLimit(on)` and `refreshChargeLimit()`.
  - `topUpOnce` and `topUp()` lift the limit for one full charge. The limit comes back when
    the battery is full, or 2 s after unplugging. The flag file is
    `~/.local/state/mercury/battery/top-up-once`.
- **Usage:**
  - `usage`: hourly tallies for the last 24 h, saved in
    `~/.local/state/mercury/battery/usage.json`. Each is
    `{ "<hour epoch>": { screen, plugged, used, level } }`, where screen and plugged are
    seconds and used and level are %.
  - `history`: the same tallies as a sorted list `[{ at, screen, plugged, used, level }]`.
  - `setScreenOn(bool)`.

### Power (B)
- **Profiles:** `profiles`, `profile`, `hasPerformanceProfile`, `setProfile(name)`,
  `cycleProfile()`. Profile names are `power-saver`, `balanced` and `performance`.
- **Older battery properties:** `hasBattery`, `percentage`, `charging`, `fullyCharged`,
  `onBattery`, `timeToEmpty`, `timeToFull`. New code reads Battery instead.

### Toggles (lead)
On/off flags kept as files in `~/.local/state/mercury/toggles/`. A file that exists means
the flag is on.
- `states`: name → true.
- `isOn(name)` (reactive), `set(name, on)`, `toggle(name)`.
- `sync()` re-reads the directory.
- Signal `flagChanged(name, on)`.
- Known flags: `bar-off`.
- Scripts can `touch` or `rm` a flag file, then run `qs -c mercury ipc call flags sync`.

### Updates (lead)
Wraps `mercury-update-check --count`. It checks at start, every 6 h, and when
`Network.connectivity` becomes `full`.
- `count`, `available`, `checking`, `lastChecked`.
- `missing`: checkupdates is not installed. Show "install pacman-contrib".
- `refresh()`, `clear()`.

### Audio (B)
- **Devices:** `sink`, `source`, `sinks`, `sources`, `streams`, `hasSink`, `hasSource`,
  `headphones`.
- **Output:** `volume` (0 to 1), `muted`, `sinkName`.
- **Input:** `sourceVolume`, `sourceMuted`, `sourceName`.
- **Setters:** `setVolume(v)`, `setMuted(on)`, `toggleMute()`, `setSourceVolume(v)`,
  `setSourceMuted(on)`, `toggleSourceMute()`.
- **Per node:** `setNodeVolume(node, v)`, `setNodeMuted(node, on)`, `setDefaultSink(node)`,
  `setDefaultSource(node)`, `nodeLabel(node)`.

### Network (C)
- **State:**
  - `wifiEnabled`, `wifiAvailable`, `wiredConnected`
  - `networks`, `activeNetwork`, `activeName`, `strength`
  - `kind` (`wired` | `wifi` | "") and `connected`
  - `connectivity` (`none` | `portal` | `limited` | `full` | `unknown`)
- **Actions:** `setWifiEnabled(on)`, `toggleWifi()`, `setScanning(on)`, `connectTo(net)`,
  `connectWithPsk(net, psk)`, `disconnect(net)`, `forget(net)`, `disconnectWired()`.

### Bluetooth (B)
- **State:** `available`, `enabled`, `discovering`, `devices`, `connectedDevices`.
- **Actions:** `setEnabled(on)`, `toggle()`, `setDiscovering(on)`, `connectDevice(d)`,
  `disconnectDevice(d)`, `pairDevice(d)`, `forgetDevice(d)`, `deviceLabel(d)`.

### Sysmon (B)
`cpu`, `memory`, `memUsed`, `memTotal`, `ready`, `refresh()`.

### Tailscale (C)
- **State:** `installed`, `running`, `needsLogin`, `backendState`, `selfName`, `selfIp`,
  `peers`, `busy`, `lastError`, `statusText`.
- **Actions:** `refresh()`, `up()`, `down()`, `toggle()`, `copyText(t)`.

### Weather (C)
- **State:** `ready`, `error`, `location`, `temp`, `feelsLike`, `unit`, `condition`, `code`,
  `night`, `wind`, `humidity`, `forecast`, `updatedAt`, `configured`, `imperial`.
- **Actions:** `refresh()`.

### Notifier (D)
`dnd`, `count` (unread), `history`, `toggleDnd()`, `setDnd(bool)`, `clear()`, and
`activate`, `invokeAction`, `dismiss` and `markRead`, each by key. The bar indicators read
`dnd`.

### NightLight, StayAwake (E); Recording (F)
- NightLight: `active`, `toggle()`, `setActive(v)`.
- StayAwake: `active`, `toggle()`, `setActive(v)`.
- Recording: `active`, `starting`, `stopping`, `start(mode)` where mode is `screen` or
  `region`, and `stop()`.

### ReminderStore (F; `summarize()` sends the pending ones as a notification), ClipHistory (E), Apps (F)
- ReminderStore: `items`, `count`, `add(text, whenIso)`, `remove(id)`, `clear()`.
- ClipHistory: `entries` (newest first), `copy(id, done)`, `remove(id, done)`, `clear()`.
- Apps: `entries`, `search(text)`, `iconSource(entry)`, `launch(entry)`.

## Commons (lead)

- **Config:**
  - `get(path, fallback)`, `set(path, value)`, `unset(path)`
  - `configTool`: the path to `bin/mercury-config`
  - `withPath(obj, parts, value)`
- **Util:**
  - **Commands:** `run(argv)`; `capture(argv, done(out, code), {cwd}?)`; `has(name)`, a
    reactive PATH check; `which(name, done(found))`; `commands`.
  - **Colours:** `alpha(c, a)`, `mix(a, b, t)`, `toColor(c)`.
  - **Numbers:** `clamp(v, lo, hi)`.
- **Theme:** `background`, `surface`, `overlay`, `foreground`, `muted`, `accent`, `urgent`,
  `warning`, `success`, `fontFamily`, `iconFamily`, `fontSize`, `radius`, `barHeight`.

## Ui kit (lead; `import qs.Ui`)

Every file starts with a comment that documents its API. The main pieces:

### Panel and how panels work
- **`Panel`** (PanelWindow) is a keyboard-focusable panel hung off a bar chip. It is a
  layer-shell surface on the Overlay layer.
  - It takes Exclusive keyboard focus when it opens, then OnDemand.
  - It anchors to the bar edge for each `bar.position`.
  - A click outside the card closes it, on every screen.
  - **Properties:** `bar`, `anchorItem`, `panelId`, `title`, `headerControl`, `content`
    (lazy), `panelWidth`, `padding`, `gap`, `margin`, `spacing`, `keysBlocked`.
  - **Read-only:** `opened`, `barPosition`, `vertical`, `cursorItem`.
  - **Functions:** `open()`, `close()`, `toggle()`, `registerRow(item)`,
    `unregisterRow(item)`, `setCursor(item)`, `moveCursor(step)`, `activateCursor(mods)`,
    `adjustCursor(step)`, `cyclePanel(step)`.
  - **Signal:** `textKey(text, mods)`.
- **Keys:** j/k and Up/Down move. h/l and Left/Right adjust. Home/End. Enter or Space
  activates, and Shift+Enter is the secondary action. Tab and Shift+Tab move to the next
  bar panel. Esc closes.
- **Keyboard rows.** A content row joins keyboard navigation in one of two ways:
  - it sets `panelFocusable: true`, a writable `hasCursor`, and optionally
    `panelActivate(mods)` and `panelAdjust(step)`;
  - or it is a `PanelRow`, `Slider` or `ItemRow`.
- **`ownerPanel`.** Rows and controls have an `ownerPanel` property, not `panel`, so they do
  not shadow a panel whose id is `panel`.
- **`Bar/panels/PanelPopup.qml`** is `Ui.Panel` with `implicitWidth: 340`. `ItemRow` is
  `Ui.PanelRow`. `Bar/panels/Slider.qml` is `Ui.Slider` with `showValue: true`.
- **`PanelRegistry`** (singleton) lists every Panel. It has `panelsOn(bar)`,
  `cycle(panel, step)`, `focusedBar()`, `find(id, bar)`, `panelFor(item)` and the `panel`
  IPC target.
- **Row building blocks:** `PanelRow`, `CursorSurface`, `PointerMoveGate`, `PanelKeyCatcher`.

### Controls
- `Button`, `ButtonGroup`, `ToggleSwitch`
- `Slider`: notches, `snapToTicks`, a label and readout, wheel and keys
- `TextField`, `FilterInput`, `NumberField`
- `Dropdown`, `SearchableDropdown`
- `MultiSelect`: static options, or an argv `optionsCommand`
- `ConfirmDialog`, `PopupMenuRow`, `SectionHeader`, `Separator`, `ToolTip`, `WheelScroll`
- `PanelHero`, `PanelActionButton`, `SizedImage`

### Windows
- `OverlayWindow` latches `Niri.focusedScreen` when it opens, and has `followFocus` as an
  option.
- `SpeedTestOverlay`: two dials. `SpeedDial`: the gauge on its own.

### Style and older pieces
- `UiStyle` (singleton):
  - **Sizes:** `scale`, `space(px)`, `gapSm`/`gapMd`/`gapLg`, `controlHeight`, `rowHeight`,
    `panelWidth`, `panelPadding`.
  - **Fonts:** `fontSmall`/`fontBody`/`fontTitle`/`fontDisplay`, `iconSize`.
  - **Fills and borders:** `hoverFill`, `pressedFill`, `selectedFill`, `focusFill`,
    `normalFill`, `scrim`, `normalBorder`, `hoverBorder`, `focusBorder`, `separator`.
  - **Motion:** `reduceMotion` and `duration(ms)`.
- `Card` and `Icon` are the older primitives.

## IPC targets

Each module creates its own `IpcHandler`. Call one with
`qs -c mercury ipc call <target> <fn> [args]`. Only one instance of a target can exist, so
targets live in singletons or in single (non-per-screen) objects. Every function below is
defined on its handler; `bin/` scripts, `niri/mercury.kdl` and `shell/Menu/menu.json` call
only these. The live smoke test (`ipc-smoke.sh`) calls the safe subset.

| Target | Module | Functions |
| --- | --- | --- |
| `bar` | `Bar/Bar.qml` | `toggle`, `show`, `hide`, `status`, `position <top\|bottom\|left\|right>`, `background <none\|glassy\|opaque\|cycle>`, `move <id> <section> <index>`, `set <id> <key> <json>`, `defaults`, `openPanel <id>`, `closePanel`, `togglePanel <id>`, `togglePanelAt <section> <n>` (acts on the focused output's bar) |
| `panel` | `Ui/PanelRegistry.qml` | `open <id>`, `close <id\|all>`, `toggle <id>`, `togglePanelAt <section> <n>` |
| `launcher` | `Menu/Menu.qml` | `toggle` |
| `menu` | `Menu/Menu.qml` | `open <id>`, `toggle`, `grid`, `pick <prompt> <itemsFile> <resultFile>`, `select <prompt> <itemsFile> <resultFile> <multi>`, `input <prompt> <placeholder> <resultFile> <password>`, `refresh` |
| `toggles` | `Overlays/Toggles.qml` | `toggle` (the quick settings overlay) |
| `flags` | `Services/Toggles.qml` | `list`, `isOn <name>`, `set <name> <true\|false>`, `toggle <name>`, `sync` (flag files in `~/.local/state/mercury/toggles`) |
| `media` | `Services/Media.qml` | `status`, `playPause`, `next`, `previous`, `play`, `pause`, `sourceNext`, `sourcePrevious` |
| `battery` | `Services/Battery.qml` | `status`, `refreshChargeLimit`, `screen <on\|off>` |
| `updates` | `Services/Updates.qml` | `refresh`, `clear`, `count` |
| `power` | `Services/Power.qml` | `status`, `setProfile <name>`, `cycleProfile`, `togglePercentage` |
| `network` | `Services/Network.qml` | `status`, `toggleWifi`, `qr`, `speedtest`, `diskSpeedtest`, `portal`, `check`, `closeOverlays` |
| `tailscale` | `Services/Tailscale.qml` | `status`, `up`, `down`, `toggle`, `refresh`, `login`, `exitNode <ip>` |
| `weather` | `Services/Weather.qml` | `status`, `refresh`, `notify`, `location <name>`, `auto` |
| `dropbox` | `Services/Dropbox.qml` | `status`, `refresh`, `login`, `toggle` |
| `elsewhen` | `Services/Elsewhen.qml` | `status`, `refresh`, `add <spec>`, `remove <index>` |
| `nightlight` | `Services/NightLight.qml` | `status`, `enable`, `disable`, `toggle` |
| `stayawake` | `Services/StayAwake.qml` | `status`, `toggle`, `enable`, `disable` |
| `notifications` | `Services/Notifier.qml` | `isDnd`, `toggleDnd`, `setDnd <on\|off>`, `act`, `dismissOne`, `dismissAll`, `invokeLast`, `invokeAction <n>`, `keyboard`, `showHistory`, `closeHistory`, `replayHistory`, `clear`, `dismiss <summary>`, `count`, `history`, `expand`, `probe` |
| `dock` | `Overlays/Dock.qml` | `toggle`, `show`, `hide`, `status`, `position <edge>`, `visibility <v>`, `pin <id>`, `unpin <id>`, `minimize`, `apps`, `grid` |
| `clipboard` | `Overlays/Clipboard.qml` | `toggle` |
| `emoji` | `Overlays/Emoji.qml` | `toggle` |
| `reminders` | `Overlays/Reminders.qml` | `toggle`, `pending` (pending reminders as one notification), `clear` |
| `fingerprint` | `Overlays/Fingerprint.qml` | `open`, `close`, `demo`, `demoFail` (full-screen setup panel; root runs `/usr/local/libexec/mercury/mercury-fingerprint-enroll`, installed by `mercury-security-fingerprint setup`) |
| `cover` | `Overlays/Cover.qml` | `capture`, `release` (theme-switch still, called by `mercury-theme-set`), `startup` (replays the once-per-login startup cover) |
| `imagepicker` | `Overlays/ImagePicker.qml` | `open <dir> <resultFile>`, `openList <listFile> <resultFile>`, `backgrounds`, `themes`, `close` |
| `background` | `Overlays/Background.qml` | `set <path>`, `setInstant <path>`, `transition <from> <to>`, `next`, `switcher`, `themes`, `current`, `refresh` |
| `capture` | `Overlays/Capture.qml` | `screenshot <screen\|window\|region>`, `record`, `openMenu` |
| `osd` | `Overlays/Osd.qml` | `show <json>`, `close`, `state`, `volume <up\|down\|mute>`, `brightness <up\|down>`, `keyboard <up\|down>`, `microphone <mute>` (volume and brightness perform the change, then show the OSD) |
| `lock` | `Overlays/Lock.qml` | `lock`, `isLocked`, `wake`, `status`, `preview`, `hidePreview` |
| `idle` | `Overlays/Idle.qml` | `status`, `enable`, `disable`, `toggle`, `screensaver`, `stopScreensaver` |
| `polkit` | `Overlays/Polkit.qml` | `expect <program> <label>`, `unlockDrive <device> <label>`, `status` |

Owners add their new targets to this table in their reports. Check a new call against the
handler before it goes into a bind or a menu row.

## niri

- `niri/mercury.kdl` is included at the end of `~/.config/niri/config.kdl`. It needs niri
  26.04 or later.
- Generated includes are all optional, and `mercury-install` creates any that are missing:

  | File | Written by |
  | --- | --- |
  | `~/.config/mercury/niri/outputs.kdl` | `mercury-monitor-set` |
  | `~/.config/mercury/niri/animations.kdl` | `mercury-niri-animations` |
  | `~/.config/mercury/niri/gaps.kdl` | Appearance menu |
  | `~/.config/mercury/niri/windows.kdl` | Appearance menu |
  | `~/.config/mercury/niri/input.kdl` | Setup menu: layouts and input methods |
  | `~/.config/mercury/theme/niri.kdl` | theme colours |

- **Lid:** `switch-events` runs `mercury-power-lid on-close` and `mercury-power-lid on-open`.
- **Glassy bar:** a `layer-rule` blurs `^mercury-bar-glass$` with
  `background-effect { blur true }`.
- **Dock minimise:** `workspace "minimized"` is a named workspace declared in
  `niri/mercury.kdl`. The dock moves minimised windows there. A live `~/.config/niri/config.kdl`
  copy needs `mercury-install` to be rerun to pick it up.
- **Menu keys:** `Super+K` opens `learn.keybindings`. `Super+Escape` opens `power`, until F
  renames that menu to `system`; F then updates the bind through G.

## Dependencies

The packages live in `packages/required.txt` (needed to run) and `packages/optional.txt` (used
when present). Both use official Arch repository names only. `install.sh` installs them, and
`archinstall/make-config.sh` writes the matching archinstall config. To add a package, add it
to a list, check it with `pacman -Si`, and rerun `archinstall/make-config.sh`.

App theming: `bin/mercury-theme-set` renders `themes/templates/*.tpl` from the theme's
`colors.toml` into `~/.config/mercury/theme/`, for the programs installed: Ghostty, foot,
Alacritty, kitty, tmux, btop, Helix (linked into `~/.config/helix/themes/` as `mercury`; its
`dotfiles/config/helix/config.toml` selects it), Obsidian (`bin/mercury-theme-set-obsidian` copies the
stylesheet into each vault as the Mercury theme and selects it where none is chosen), Neovim (read
at start; `dotfiles/config/nvim/lua/plugins/mercury-theme.lua`) and niri. Ghostty, kitty, btop, tmux,
Helix and Obsidian update at once; foot and Alacritty on the next window.
It also sets GNOME's colour scheme (dark or light, from the theme's `mode` or its background),
which GTK apps and browsers follow. Each app's own config includes its generated file:
`dotfiles/config/ghostty/config` does it with `config-file = ?~/.config/mercury/theme/ghostty.conf`.
To theme another app, add a template and a `render` call.

Commands the shell or `bin/` calls, with the package that provides each:

- **Desktop:** `niri` (the compositor), `qs` (quickshell), `xdg-terminal-exec` and `ghostty`
  (the terminal; `foot` is the fallback and runs the screensaver), `xwayland-satellite` (X11 apps).
- **Desktop tools:** `notify-send` (libnotify), `wl-copy`/`wl-paste` (wl-clipboard), `wtype`,
  `cliphist`, `grim`, `slurp`, `gpu-screen-recorder`, `wlsunset`, `brightnessctl`.
- **Hardware:** `nmcli` (networkmanager), `bluetoothctl` (bluez-utils), `upower`, `wpctl`
  (wireplumber), `powerprofilesctl` (power-profiles-daemon), `checkupdates` (pacman-contrib).
- **System:** `systemd-inhibit` and `busctl` (systemd), `dbus-monitor` (dbus), `setpriv` and
  `flock` (util-linux), `pkill` (procps-ng).
- **Desktop integration:** `gsettings` (glib2), `fc-list` (fontconfig), `xdg-mime`
  (xdg-utils), `update-desktop-database` (desktop-file-utils).
- **Data:** `curl`, `jq`.
- **Optional apps and tools:** `nautilus` (files), `gnome-calculator` (calculator), `obsidian`
  (notes), `ollama` (agents panel local models), `fwupdmgr` (fwupd: firmware checks in the
  update run), `tmux` and `btop` (activity binds), `fzf` (package picker).
- `/etc/pam.d/mercury-lock` comes from `pam/mercury-lock`; `install.sh` installs it with sudo.

## Checking your work

Quickshell's import resolver needs a `qs/` tree. Build one in a temporary directory and
lint against it:

```
S=$(mktemp -d); mkdir -p $S/qs
for d in Commons Services Ui; do ln -sfn /home/nb/Mercury-Shell/shell/$d $S/qs/$d; done
cd /home/nb/Mercury-Shell/shell && /usr/lib/qt6/bin/qmllint -I $S -I /usr/lib/qt6/qml <files>
```

Ignore these qmllint messages:
- `uncreatable-type` for `PanelWindow` and other Quickshell types;
- `unqualified` info for delegates;
- "not declared as singleton" when a singleton file is linted directly;
- `Member "values" not found on type "UntypedObjectModel"` (a false positive).

Use `let` or `const` for local variables, not `var`. Fix anything else that is an error or a real warning.

For other files:
- **Scripts:** `bash -n`, and `shellcheck` when it is installed (it is not on the development
  machine yet).
- **Python:** `python -m py_compile`.
- **niri:** `niri validate -c ~/.config/niri/config.kdl`, and `niri validate -c <tempfile>`
  for a new fragment.
- **Plain JS logic:** run it under `QT_FORCE_STDERR_LOGGING=1 QT_QPA_PLATFORM=offscreen
  /usr/lib/qt6/bin/qml test.qml`, with stub Commons. Never under `qs`.

## Reference

- **Omarchy's source:** `omarchy/shell/plugins/<name>/`, `omarchy/shell/Ui/`, `omarchy/bin/`,
  `omarchy/default/` and `omarchy/config/`. Read the code for the behaviour, then port it.
  Do not copy Hyprland calls.
- **Omarchy's manual:** `omarchy/manual/`. The chapter for each feature is the quickest
  summary.
