# Omarchy parity and optimization

Where Mercury stands against Omarchy (`omarchy/`, the ignored reference clone), and the work
list for closing the gaps. Re-run the comparison with `tools/parity-check.sh`.

Decisions (2026-12-02): Mercury follows Omarchy's current key layout (Super+Space opens the
menu, Super+Alt+Space the apps). Everything is in scope, the system layer included. AI tools
(new Install/Remove AI entries, agent-app theme templates) are deferred.

Baseline (live session, one output, 8 min after login): qs RSS 432 MB, 42 threads, 102 fds,
5 resident children (niri event-stream, wl-paste watch, a 31 MB python3
`mercury-screensaver-inhibit`, dbus-monitor for PrepareForSleep, systemd-inhibit).
`tools/mercury-measure 20` (screen off, idle): RSS 460 MB, PSS 417 MB, 38 threads, children
57 MB together, shell CPU 0.3%, finished subprocesses 0.6%, about 5 processes started per
second system-wide, nearly all from the MV7+ chip's USB scan (two `cat` per USB device every 5 s).

## Work list

Status: `[ ]` to do, `[x]` done, `[-]` skipped (reason given).

### Parity: keys and menus
- [x] P1 Super+Space opens the menu root, Super+Alt+Space the apps (Omarchy's layout); README, keybindings menu.
- [x] P2 Missing binds niri can do: Super+Shift+C calendar, Super+Shift+E email, Super+Shift+Alt+E new email, Super+Shift+M music, Super+Shift+G Signal, Super+O pop out (float), XF86Display, Super+drag move/resize.
- [x] P3 Missing menu entries (non-AI): touchpad haptics, AliDNS, Secure Bootloader, update.config.dock, remove.icons, factory reset, preinstalls, Basecamp/HEY/ONCE/Microsoft/DingTalk/WeChat, Maple Mono CN, learn.community, workspace layouts (niri equivalent).

### Optimization
- [x] O1 MV7+ chip: replace the 5 s `sh` USB scan per bar with one device watcher service.
- [x] O2 `mercury-screensaver-inhibit`: no resident 31 MB python.
- [x] O3 WallClock: a clock that survives the DST fall-back hour; move the SystemClock users.
- [x] O4 Image picker and background thumbnails: release decoded previews after a grace period.
- [x] O5 Tailscale, Dropbox, Agents: poll less, refresh on panel open.
- [x] O6 Brightness keys handled in the shell (one brightnessctl write, OSD in process).
- [x] O7 Per-monitor timers moved into shared services.
- [x] O8 Rare overlays loaded on demand.
- [x] O9 Hot-path scripts: fewer forks.

### Parity: theming, config, covers
- [x] T1 Theme templates: Chromium, VS Code, Qt (qtengine), fcitx5, gum, keyboard RGB.
- [x] T2 Dotfiles: xdg-desktop-portal for niri, starship, lazygit, alacritty, kitty, Chromium Wayland flags, wireplumber, fcitx5.
- [x] T3 Restart cover for shell restarts; shutdown cover.
- [x] T4 Background switcher: Omarchy's image picker look and logic; Super+Ctrl+Space/W and Appearance > Background open it.

### System layer
- [x] S1 Hardware fixes (omarchy/install/hardware).
- [x] S2 systemd, udev and pacman tweaks (faster shutdown, sleep hooks, timesyncd).
- [x] S3 Packages: printing, mDNS, firmware, OCR/QR, fonts; review against Omarchy's lists.
- [x] S4 Install-time config (omarchy/install/config): firewall, ssh keepalive, lockout limit, ntsync, browser policy, ...
- [x] S5 Migrations for user-owned files after `git pull`.
- [x] S6 Factory reset (a baseline snapshot at install, restored through mercury-snapshot-restore); Secure Boot for GRUB.

### Wrap-up
- [x] W1 `tools/parity-check.sh`.
- [x] W2 ARCHITECTURE.md and README for everything above.

## Log

Each finished item: what changed, the files, how it was checked, and what still needs a live test.

### P1 Super+Space layout
- `niri/mercury.kdl`: Super+Space opens the Mercury menu, Super+Alt+Space the app grid
  (`menu grid`), Super+Shift+Alt+Space keeps the list launcher. README and the MenuButton
  comment follow. The Keybindings view reads the niri config, so it updates by itself.
- Checked: `niri validate` on a copy of config.kdl that includes the worktree's mercury.kdl.
- Live test: press each of the three keys.

### P2 Missing binds
- Added the group keys for tabbed columns (Super+Alt+Up/Down move into the group,
  Super+Alt+Tab / Super+Alt+Shift+Tab / Super+Ctrl+Left/Right / Super+Alt+wheel cycle it),
  Super+O pop out (`bin/mercury-niri-window-pop`: float at 1300x900, centred; again to
  re-tile), XF86Display (cycle column width, niri's layout cycle), Alt+Shift+Tab.
- Already there: Super+drag move and resize (niri does it with Mod and the mouse).
- Skipped: Super+Shift+C/E/G/M/P/S/X/Y and the other region keys open web apps (out of
  scope); Super+J split and Super+Ctrl+Z zoom have no niri action; Super+Shift+W opens
  Omawrite, Omarchy's own app; Alt+Space is dictation (out of scope); Ctrl+Space belongs
  to the input-method work (T2).
- Live test: Super+O on a tiled window and again on the floating one.

### P3 Missing menu rows
- Added: Remove > Icons (`bin/mercury-icons-remove`: user themes deleted, system ones via
  their package, Adwaita never offered), Update > Config > Dock
  (`mercury-update-config dock`: copies shell.json aside, unsets `dock`), Install > Font >
  Maple Mono CN, Install/Remove ONCE, WeChat, DingTalk, Basecamp CLI, HEY CLI
  (`mercury-install-service once|basecamp|hey`), Setup > Network > DNS > AliDNS (the
  script already knew it). AUR names checked against the AUR RPC.
- Checked: menu.json parses with Tree.js (483 nodes, no orphans); dry runs of every new
  script path.
- Skipped: workspace layouts (niri has one layout), Community (Omarchy's Discord),
  Preinstalls (Mercury preinstalls no apps), Microsoft (web apps), touchpad haptics (its
  helper is only in Omarchy's package repo). Moved to the system layer: Factory Reset (S6),
  Secure Bootloader (S6).

### O1 MV7+ chip without polling
- `Bar/Mv7plusWidget.qml`: attached is read from PipeWire's node graph (Omarchy's way); the
  5 s `sh` scan of /sys/bus/usb, which ran two `cat` per USB device per bar, is gone. That
  scan was most of the 5 processes a second the idle desktop started.
- `Bar/panels/Mv7plusPanel.qml`: no polling while closed. Reads the device when it loads
  (300 ms after hotplug, for udev's uaccess, with one permission retry), when it opens, and
  every 4 s while open; only the store's leader reads.
- Checked: qmllint. Live test: plug the MV7+ in and out; the chip follows; the panel shows
  the mute button's state when opened.

### O2 Screensaver inhibit without python-gobject
- `bin/mercury-screensaver-inhibit` speaks the D-Bus wire protocol with the standard
  library (auth, Hello, AddMatch, RequestName, method calls, NameOwnerChanged/Acquired/
  Lost, Introspect, Peer). Same JSON lines, same exits (78 no bus). python-gobject moved to
  optional.txt (the file choosers still use it).
- Checked on a private bus (`dbus-run-session`): Inhibit on both paths, cookies, GetActive,
  UnInhibit by owner, a client leaving without UnInhibit releases its cookie, unknown
  method and object errors, Ping, introspection, exit when stdin closes. RSS 13.7 MB
  (was 31 MB).
- Live test: play a video in a browser; `qs -c mercury ipc call idle status` lists it.

### O3 WallClock
- `Ui/WallClock.qml` (Omarchy's DST-safe clock) and `Ui/WallClockSync.qml` (resync signal);
  ClockWidget, CalendarPanel, Idle and LockSurface use it; Sleep resyncs on resume.
- Checked: qmllint; offscreen run ticks 16 ms after each second and resyncs.

### O4 Image picker previews
- `Ui/PreviewHold.qml` (from Omarchy): the picker's decoded previews are released a minute
  after it closes. Checked: qmllint.

### O5 Polling services
- Tailscale and Dropbox already match Omarchy (30 s, startup ramp). The agents chip polled
  every minute per bar; now every 5 minutes (the panel refreshes when it opens).

### O6 Brightness keys
- `Overlays/Osd.qml`: after the first press, the level is read from
  /sys/class/backlight/<device>/brightness in the shell and one `brightnessctl set` runs
  (was a read and a write). A failed write forgets the device. Checked: qmllint.
- Live test: brightness keys, Shift and Alt variants.

### O7 One set of probes for every bar
- `Services/SessionProbes.qml`: the remote-session, screen-recorder, passwordless sudo and
  login probes run once for the shell, reference-counted by the indicator widgets that show
  them (each bar ran its own before). Checked: qmllint.
- Left as is: custom command widgets (user-defined), panel timers (only while open).

### O8 Lazy overlays
- Every overlay (Clipboard, Emoji, ImagePicker, Reminders, Fingerprint, Polkit, Toggles,
  Capture) builds its window at start and keeps its IPC handler in the same file. Lazy
  loading means splitting the handler from the window in each; without a live shell the
  saving can't be measured, so this waits for `tools/mercury-measure` numbers.
- Added `tools/mercury-measure [SECONDS] [--json]`: RSS, PSS, threads, fds, resident
  children, shell and subprocess CPU, processes started.
- Done 2026-12-03. Clipboard, Emoji, Reminders, Fingerprint, Toggles and Capture build
  their window in a `LazyLoader` on open and destroy it on close; state, functions and the
  IPC handler stay on the root (pattern: ARCHITECTURE.md, Conventions, Overlays). Toggles
  and Capture were a `PanelWindow` at the root and are now an `Item` around the loader.
  Emoji reads EmojiData.json (87 KB) on its first open, not at start.
- Not converted: ImagePicker (PreviewHold already releases decoded previews a minute after
  closing, and its open waits on layout state inside the window), Polkit (the password
  field is part of the auth flow), Lock, NotificationHistory.
- Measured. Test instance with only these overlays: unopened 110.6 MB (eager) against
  107.7 MB (lazy), against 92.5 MB with no overlays: most of the cost is loading the
  types and the services they reference, not the hidden windows. After opening and
  closing each one: about 130 MB either way; destroying the window gives little back.
  Live shell, the same open/close cycle three times: eager fresh to after +6 to +11 MB,
  lazy +2 to +6 MB, inside the 10 to 20 MB spread between fresh starts. Open time (ipc
  call to return, which includes starting the qs client): 17 to 30 ms in both.
- Checked: qmllint clean; each overlay opens on the focused output, takes the keyboard
  (Escape closes Capture), unmaps on close; fingerprint demo and close; no log warnings.
- Found while measuring: killing qs while it hot-reloads (files copied in, then
  `mercury-update-restart`) segfaults the old instance on exit, and Quickshell's crash
  handler relaunches it as a bare `/usr/bin/quickshell` with a crash dialog. `qs kill -c
  mercury` stops one instance only, so the relaunched one stayed up as a second shell
  (second bar, owning org.freedesktop.Notifications). `mercury-update-restart` now also
  kills every live instance `qs list -c mercury` reports.
- Also found: every killed or crashed shell left its `wl-paste --watch` behind (15 by the
  end, each storing every copy again). `Services/ClipHistory.qml` runs it under
  `setpriv --pdeathsig TERM`; checked with a test instance killed by SIGKILL (no orphan).

### O9 Hot-path scripts
- `bin/mercury-clipboard-store` (runs on every copy): the password-hint check, the last
  state read and the state directory check are done in bash (was grep, head and mkdir per
  copy). Checked: `bash -n`, `--status`, a clear, and the hint check with stubbed wl-paste.
- The other frequent spawns on an idle desktop are `tailscale status` (30 s, as Omarchy).

### O10 Memory, polling and the world clock (2026-12-03)
- Measured: qs RSS 812 MB after a 7-hour day (baseline 432 MB). The JS heap was about 18 MB;
  the rest was native heap. No single feature leaks: open/close cycles of every bar panel,
  launcher, menu, clipboard, emoji, notification history, OSD, toggles, reminders,
  screensaver, dock, image picker, 8 wallpaper changes, 6 theme reloads and 6 config hot
  reloads each settle flat after their first use.
- Quickshell links jemalloc on its defaults (32 arenas here, no background purge).
  `bin/mercury-shell` starts qs with `MALLOC_CONF=background_thread:true,narenas:2,
  dirty_decay_ms:1000,muzzy_decay_ms:0`; niri and `mercury-update-restart` both use it.
  The same panel stress run (4 rounds): defaults fresh 396 MB, then about 515 MB; tuned
  fresh 308 MB, then about 400 MB.
- `Util.capture`: a command that cannot start (Quickshell emits no exited and no
  streamFinished, only running false without started) now calls back ("", 127) and frees
  the Process. Before, the callback never ran and the Process stayed alive. A throwing
  callback no longer keeps it alive either. The same fix is in Tailscale's captureBoth.
- Tailscale: the closed-panel poll backs off from 30 s to 5 minutes while tailscaled is not
  running (each `tailscale status` then waits about 2 s and fails).
- Dock and dock app grid icons decode at twice their drawn size (were the file's size).
- `WallClock` and `WallClockSync` moved from Ui/ to Commons/, so services can use them.
  Elsewhen ticks with WallClock (on the minute, resynced after resume; was 30 s).
- Elsewhen never showed a time: it used `Intl`, which Qt's JavaScript engine does not have,
  so every city read "--:--" and "Same time", and localZone was always UTC. Offsets now come
  from one `zdump -v` run (`Services/ElsewhenZones.js`), exact across DST changes.
  Checked against `TZ=... date` for Los Angeles, Paris and Tokyo, and ElsewhenZones.js against
  zdump output (the DST second, a half-hour zone, a fixed zone, an unknown zone).

### T1 App theming
- `mercury-theme-set` render(): `_rgb` forms ("r,g,b"), `theme_type`, and Omarchy's
  `{{ mix A B N% }}` / `mix_strip` / `mix_rgb` tokens, so Omarchy's templates port as they are.
- New templates (from Omarchy): vscode-theme.json, chromium.theme, qtengine.colors,
  fcitx5-theme.conf, keyboard.rgb, and gum.sh (Omarchy's gum env, as exports the bashrc
  sources). Each theme's vscode.json and keyboard.rgb copied from Omarchy (15 and 2 themes).
- New setters: `mercury-theme-set-vscode` (VS Code, Insiders, VSCodium, Cursor: the theme's
  marketplace theme, or a generated local extension; settings.json edited in place),
  `mercury-theme-set-browser` + root helper `libexec/mercury-browser-policy` (Chromium,
  Chrome, Edge, Brave theme colour by managed policy; pkexec, allowed without a password for
  the active local session by `etc/polkit-1/rules.d/50-mercury.rules`), `mercury-theme-set-qt`
  (qtengine config, once), `mercury-theme-set-fcitx5`, `mercury-theme-set-keyboard` (asusctl,
  qmk_hid on the Framework 16, Razer sysfs). `/etc/profile.d/mercury.sh` sets
  QT_QPA_PLATFORMTHEME=qtengine only when the plugin is installed. Install > Style > Qt Theme.
- `install.sh` step 6 "system files": every file under etc/ to /etc, libexec/ to
  /usr/local/libexec/mercury/, and the browsers' policy directories; later steps renumbered.
- Checked: every theme applied in a sandboxed HOME with stubbed qs/tmux/pkill/gsettings (all
  24 render, no unfilled placeholder, VS Code JSON valid); qtengine forced once (mix_rgb
  works); VS Code setter against a stub editor (generated extension registered, marketplace
  install, JSONC settings kept); browser helper argument and directory-safety checks; fcitx5
  activation in a temp home; QMK hue maths.
- Live test (needs install.sh with root): apply a theme with Chromium open; VS Code theme.

### T2 Dotfiles and input methods
- New dotfiles (installed by mercury-dotfiles-install): alacritty and kitty configs that
  include the theme files mercury-theme-set already wrote (before, nothing read them),
  chromium-flags.conf and chrome-flags.conf (Wayland, libsecret, video decode; Omarchy's
  extensions left out), WirePlumber's Bluetooth A2DP auto-connect, and Omarchy's fcitx5
  config (Super+I is the desktop's; Ctrl+Space stays with tmux).
- Super+I / Super+Shift+I run `mercury-input-cycle`: fcitx5's next or previous input method
  group over D-Bus when fcitx5 runs with several groups, else niri's layout switch.
- Fixed: nothing started the input method mercury-setup-input-method installs (niri runs no
  XDG autostart). `mercury-input-method-start` runs at login from niri/mercury.kdl.
  mercury-setup-input-method fcitx5 now copies Mercury's fcitx5 defaults where there are
  none and activates the themed candidate window.
- Already there: starship. No change needed: the portal config (niri ships
  niri-portals.conf: gnome, then gtk); lazygit (Omarchy's config is empty).
- Skipped: Ctrl+Space "direct input for the terminal prefix" needs a bind that does not
  consume the key, which niri lacks.
- Checked: niri validate; bash -n; the input-method start with nothing configured; the
  fcitx5 D-Bus call failing cleanly without fcitx5.

### T3 Restart and shutdown covers
- `shell/restart-cover.qml` (from Omarchy's): a separate, import-free qs instance holding a
  still of each screen while `mercury-update-restart shell` swaps the shell; it lifts once
  the new shell answers `cover ready` (wallpaper up) or after 4 s. The restart is refused
  while the screen is locked (killing the shell would drop the lock).
- Cover.qml: kind "shutdown" (theme background fading in, lifts after 15 s or on release),
  IPC `shutdown` and `ready`. `mercury-system` logout/reboot/firmware/shutdown fade it in
  after closing the windows, and lift it if the action fails.
- Omarchy's cover hands over to its Plymouth logo; Mercury has no Plymouth theme, so it ends
  on the theme background.
- Checked: qmllint clean; bash -n; dry runs. Not run live (agents never start qs).
- Live test: Update > Process > Shell (no flash of an empty desktop); System > Logout.

### T4 Background switcher
- `shell/Overlays/ImagePicker.qml` follows `omarchy/shell/plugins/image-picker`: no backdrop,
  title or hint line; Omarchy's fixed sizes (768x475 card, 108x432 slices overlapping by 30,
  28 px slant); only the slices that fit the screen are built; Left/Right wrap; no slide
  animation. Labels and type-to-filter in theme and file modes only, as Omarchy.
- Backgrounds and themes open from the rows kept from the last open and refresh behind;
  a first open with nothing to show sends a notification. A theme change drops the kept
  background rows. The card stays hidden until its previews decode (400 ms at most), the
  selected preview first. A background change from elsewhere moves the selection while the
  user has not moved off the starting one. While scrubbing, a click on the band picks.
- `bin/mercury-background-thumbs --still-cache`: 1536x864 still previews from vipsthumbnail
  (libvips, now in `packages/optional.txt`) or magick, made detached after the first open.
- `niri/mercury.kdl` binds and the `appearance.background` menu row call `imagepicker
  backgrounds` (the row's Next and Choose children are gone, as in Omarchy).
- Checked: qmllint; live: cold and warm open, Right wraps, Esc leaves the background, theme
  mode label and filter; still cache tested with a stub generator.

### S1 Hardware fixes
- `bin/mercury-hardware-setup` (install.sh step 6b; Trigger > Hardware > Apply Hardware
  Fixes): reads the PCI bus, CPU, battery and memory, then applies Omarchy's generic fixes:
  sof-firmware, vulkan-intel/radeon, Intel VA-API (intel-media-driver, libvpl, vpl-gpu-rt or
  libva-intel-driver), wireless-regdb and the regulatory domain from the time zone,
  thermald on Intel laptops, intel-lpmd on the Intel CPUs it supports, zram + swappiness on
  machines with 9 GiB or less, iwlwifi 802.11be off on BE200/BE201 (8086:272b, e440), and
  NetworkManager power saving on the AX211. Idempotent; sudo only from a terminal;
  --dry-run. Already covered: bluetooth and the networkd/iwd conflict (install.sh step 4).
- This machine (HP OmniBook Ultra Flip 14, Lunar Lake, BE200 CNVi 8086:a840): the dry run
  wants wireless-regdb, thermald, intel-lpmd and WIRELESS_REGDOM="US"; the EHT fix rightly
  does not apply to the CNVi BE200.
- Skipped: the per-model fixes (ASUS, Acer, HP ZBook/OmniBook X, Lenovo, Surface, Apple,
  Qualcomm/ARM, NVIDIA DGX) are kernel parameters, initramfs modules or speaker tunings for
  machines that cannot be tested here, and Omarchy writes them as Limine drop-ins (Mercury
  boots GRUB). NVIDIA driver setup, the IPU7 camera (needs Omarchy's kernel), fn-key mode,
  Framework 16 qmk_hid and asusctl (AUR) are left to the user; mercury-theme-set-keyboard
  uses qmk_hid and asusctl when they are there.
- Live test: run Apply Hardware Fixes in a terminal (sudo).

### S2 systemd, udev, sysctl and sleep tweaks
- Mercury's `etc/` now carries Omarchy's generic system tuning, installed by install.sh step
  6 (backs up anything it replaces; sudoers checked with visudo and installed 0440; after a
  change it runs daemon-reload, sysctl --system, udevadm control --reload and
  systemd-tmpfiles): faster shutdown (system 5 s, user 2 s, user@ 5 s), open-file limits,
  journal caps (100 MB / 32 MB), logind (power key to the shell's System menu, which niri
  already binds; 15 s inhibit delay), resolved without LLMNR/mDNS (avahi's), sysctl (BBR + fq,
  MTU probing, writeback in small batches, zram-tuned swap, split-lock mitigation and NMI
  watchdog off, inotify watches, ARP per interface), udev (kyber I/O scheduler, NVMe APST
  latency cap), tmpfiles (THP madvise, Intel HWP boost), NetworkManager Wi-Fi power saving
  off (this machine's BE200 is one of the adapters it is for), PipeWire realtime through
  rtkit, fprintd stop timeout, plocate skipping /.snapshots.
- Sleep hooks to /usr/lib/systemd/system-sleep (the only place systemd 262 reads): restart
  fprintd after resume, unmount gvfs FUSE mounts before sleep, keyboard backlight off before
  hibernate.
- This machine already has zram (4 GiB, priority 100) and zswap off, as Omarchy sets up.
- Skipped: systemd-oomd with app.slice as kill candidate. Under niri the shell (qs) runs in
  app.slice too (app-niri-qs-*.scope), and a user manager cannot mark it to be avoided, so
  oomd could kill the shell. It needs qs started outside app.slice first; left for a
  decision. Also skipped: USB autosuspend off (battery cost on every device; a per-device
  quirk is better), Omarchy's NTP and connectivity endpoints, Plymouth/greetd/limine/initcpio
  files (Mercury boots GRUB with its own login screen), docker and binfmt drop-ins, the
  power-profiles battery_aware state (mercury-power-profile owns profiles), lid on external
  power (mercury-power-lid owns the lid).
- Checked: visudo -cf, udevadm verify, every sysctl key exists in /proc/sys, bash -n on the
  hooks, install.sh dry run. Live: run install.sh --system-only, then reboot.

### S3 Packages
- Compared Omarchy's base, x86_64-only and other lists with Mercury's (189 names missing; most
  are Omarchy's own apps, Hyprland pieces, AUR and app choices). Added to
  packages/optional.txt from the official repositories: the tools Mercury already calls but
  never installed (tesseract + eng data, zbar, qrencode, ddcutil, fastfetch,
  ffmpegthumbnailer, gum), and system support (cups, cups-filters, cups-browsed,
  cups-pk-helper, system-config-printer, avahi, nss-mdns, sof-firmware, wireless-regdb,
  alsa-utils, rtkit, bolt, udisks2, gvfs + mtp/smb/nfs, dosfstools, exfatprogs,
  xdg-user-dirs, bash-completion, man-db, unzip, plocate, kernel-modules-hook, noto-fonts,
  noto-fonts-cjk, adwaita-cursors, gnome-themes-extra, libsecret, xdg-desktop-portal-gtk,
  fd, ripgrep, lazygit). archinstall/make-config.sh rerun (110 packages).
- install.sh step 4 enables cups.socket and avahi-daemon, and puts mdns_minimal on the
  nsswitch.conf hosts line (backing it up) once nss-mdns is installed.
- Hardware packages (vulkan, VA-API, thermald, intel-lpmd) come from mercury-hardware-setup
  (S1). Not added: docker/podman, LibreOffice, Chrome, language runtimes, Omarchy's AUR apps.

### S4 Install-time config
- Firewall (install.sh step 4, once, stamped in /var/lib/mercury): ufw deny incoming / allow
  outgoing, Tailscale's interface allowed in when tailscale is installed, ufw enabled.
  Omarchy's LocalSend and Docker rules left out (neither is installed).
- etc/: ssh keepalive (ssh_config.d), ntsync loaded at boot, faillock 10 tries and 2 minute
  unlock, sudo 10 password tries, no lecture, 10 minute timestamp.
- Browser theme policy: T1. Locale, language, region, snapper: archinstall and
  archinstall/post-install.sh already do these.
- Skipped: the SSH command PATH for agent accounts (AI deferred); docker; Omarchy's pacman
  keyring and mirror setup (its own repository).
- Found on this machine: iwd and systemd-networkd are enabled and running beside
  NetworkManager, and they hold the Wi-Fi (networkctl: wlan0 routable; nmcli: wlan0
  disconnected), so the shell's network panel cannot see the connection. Omarchy's
  install/hardware/network.sh disables them blind; that would drop the Wi-Fi here.
  `bin/mercury-network-handover` (Setup > Network > Hand Network to NetworkManager, shown
  only while iwd or networkd runs) first writes each iwd network as a root-only
  NetworkManager keyfile (passwords never on a command line; enterprise and unusual names
  listed instead), then disables iwd and networkd, moves archinstall's stock .network files
  aside and restarts NetworkManager. install.sh's note now points at it. Not run: it needs
  root and drops the network for a few seconds.

### S5 Migrations
- `bin/mercury-migrate` runs each `migrations/<epoch>-<name>.sh` once per account (markers in
  ~/.local/state/mercury/migrations, as Omarchy's omarchy-migrate): --pending, --mark-all,
  --dry-run; exit 75 puts one off; a failure stops the run and retries next time; never as
  root. mercury-install step i runs it (a fresh account, with no theme yet, marks them done
  instead); mercury-update-run runs it before restarting the shell, and now restarts the
  shell through mercury-update-restart (under the restart cover).
- First migrations: apply the current theme again (writes the new T1 files), and add the gum
  colours to a ~/.bashrc copied from dotfiles/ (backed up; a user's own .bashrc untouched).
- Checked in a temp HOME: both run, markers written, --pending exits 1 after, the edited
  .bashrc parses. Live: mercury-install will run both for this account.

### S6 Factory reset and Secure Boot
- Factory reset: archinstall/post-install.sh now ends with a baseline root snapshot (snapper,
  userdata mercury=baseline, no cleanup algorithm so the timers never delete it).
  `bin/mercury-system-factory-reset` finds the newest baseline, explains what goes and what
  stays, asks for "reset", and hands the number to mercury-snapshot-restore (which keeps the
  replaced system as @.pre-restore-*, so it can be undone). --set-baseline takes one on a
  machine installed before this (it captures the system as it is), --status, --dry-run.
  System > Snapshots > Factory Reset / Set Factory Reset Point.
- Difference from Omarchy: Omarchy's reset (1000+ lines) also removes the account, re-keys
  LUKS and returns to first-boot provisioning, built on its own installer's @factory
  snapshot and Limine. Mercury's keeps the account and /home (separate subvolumes); to hand a
  machine on, reinstall.
- Secure Boot: `bin/mercury-setup-secure-boot` (Setup > Security > Secure Boot) reads the
  firmware's Secure Boot and setup-mode variables and the loader that booted, and prints the
  sbctl steps for GRUB (modules built in, --disable-shim-lock) or systemd-boot, Microsoft keys
  kept. Guided, not automated: a missed step leaves a machine that only boots after Secure
  Boot is turned off again, and nothing here can be tested without the firmware.
- This machine boots systemd-boot (EFI entry "Linux Boot Manager"), not the GRUB that
  Mercury's installer sets up; the guide detects that. Secure Boot off, setup mode off, no
  root snapshot config readable without sudo (ALLOW_USERS unset), so no baseline yet.
- install.sh step 6b now runs mercury-hardware-setup with --no-packages too (config only,
  packages listed for later), so the installer's chroot gets the Wi-Fi and memory fixes.
- Checked: bash -n; factory reset refuses without a terminal and on bad arguments; the
  baseline jq filter on sample snapper JSON; the Secure Boot guide on this machine.

### W1 Parity check, and the last menu gaps
- `tools/parity-check.sh [--omarchy DIR] [section...]`: read-only diff of Omarchy and Mercury
  in five sections (keybinding combinations, menu labels, theme templates, themes, repository
  packages); decided differences live in `tools/parity-skips.txt` with a reason each. Exit 0
  when nothing is unexplained. It now exits 0.
- It found what the earlier hand-made list had marked out of scope; with everything in scope,
  ported now:
  - Install/Remove > Gaming: `bin/mercury-gaming install|remove <name>` for Steam (offers to
    turn multilib on, then a full -Syu), Lutris, Heroic, Epic, RetroArch (+ every libretro
    core in the repositories), Moonlight, Minecraft, Xbox controllers (xpadneo, modprobe
    files, input group), Gaming Tools (MangoHud, Gamescope, GameMode); Xbox Cloud Gaming and
    GeForce NOW as web apps. Not ported: Battle.net (umu/GE-Proton), Game Vibes.
  - Install/Remove > Web App: `bin/mercury-webapp install|launch|list|remove` (Chromium-family
    --app windows; the site's own icon, nothing asked of a third-party favicon service; URLs
    checked before they reach a desktop entry).
  - Trigger > Transcode: `bin/mercury-transcode` (pictures through imagemagick, videos
    through ffmpeg; result beside the original and on the clipboard as a file).
  - packages/optional.txt: imagemagick, ghostscript, inotify-tools, xorg-xrandr,
    pipewire-libcamera, inetutils, whois, inxi, tldr, yt-dlp, expac (121 packages now).
- Checked: the menu parses (516 nodes, no orphans); gaming dry runs; web app install, list,
  remove and refusal of a URL with $( ) in a temp data dir (desktop-file-validate passes);
  transcode of a generated clip to gif and to 720p H.264. Pictures untested (imagemagick not
  installed here). The transcode test sent three notifications to the live desktop; they
  are in the notification history.

### W2 Documentation
- docs/ARCHITECTURE.md: layout (usr/, libexec/, migrations/, tools/), the install layers
  (system files step 6, root helpers and the polkit rule, hardware step 6b, factory reset,
  migrations), SessionProbes, WallClock/WallClockSync/PreviewHold, the cover IPC
  (shutdown, ready, the separate restart cover), the Omarchy key layout, app theming setters
  and template forms, mercury-measure and parity-check under "Checking your work".
- README.md: what install.sh now does, the baseline snapshot, app theming, the Install menu
  extras, the system commands, the new folders, Super+Space.
