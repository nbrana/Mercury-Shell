pragma Singleton
pragma ComponentBehavior: Bound

// Dropbox state and actions for the Dropbox panel and chip (port of Omarchy's dropbox
// service, using dropbox-cli directly, with no omarchy-* calls). Reads the status helper
// bin/mercury-dropbox-status: the full scan when the panel is open or refresh() is called,
// otherwise a light status-only poll every 30 s.
//
// State: installed (dropbox-cli on PATH), running, active (optimistic while a start or stop
//   is in flight), authenticated (the account folder exists), statusText, accountPath,
//   plan, usedBytes, quotaBytes, usagePercent, quotaKnown, files [{name, path, folder,
//   modifiedTs, sizeBytes}], busy, lastError.
//   available: alias of installed, for the chip and panel.
// Actions: refresh(), login() (starts the daemon and opens the link it prints),
//   pause(), resume(), toggleRunning(), openFile(file), openFolder().
// IPC target `dropbox`: status, refresh, login, toggle.
import QtQuick
import Quickshell
import Quickshell.Io
import qs.Commons

Singleton {
  id: root

  readonly property string helper: Quickshell.shellDir + "/../bin/mercury-dropbox-status"

  property bool installed: Util.has("dropbox-cli")
  readonly property bool available: root.installed
  property bool running: false
  property int desired: -1
  readonly property bool active: root.desired === -1 ? root.running : root.desired === 1
  property bool authenticated: false
  property string statusText: root.installed ? "Checking" : "Not installed"
  property string accountPath: ""
  property string plan: ""
  property real usedBytes: 0
  property real quotaBytes: 0
  property real usagePercent: 0
  property bool quotaKnown: false
  property var files: []
  property bool fullLoaded: false
  property int actionsRunning: 0
  readonly property bool busy: root.actionsRunning > 0 || refreshing
  property bool refreshing: false
  property string lastError: ""

  // Only the full scan is worth a fresh read when the panel opens; the poll is light.
  function refresh(statusOnly) {
    if (!root.installed || root.refreshing) return
    root.refreshing = true
    var args = [root.helper]
    if (statusOnly === true) args.push("--status-only")
    args.push("25")
    Util.capture(["python3", "-I"].concat(args), function(out, code) {
      root.refreshing = false
      root.apply(out, code, statusOnly === true)
    })
  }

  function apply(out, code, statusOnly) {
    var data = null
    try {
      data = JSON.parse(String(out || "").trim())
    } catch (e) {
      data = null
    }
    if (!data || typeof data !== "object") {
      if (code !== 0) root.lastError = "The status helper failed"
      return
    }
    root.lastError = ""
    root.running = data.running === true
    root.authenticated = data.authenticated === true
    root.statusText = String(data.statusText || "")
    root.accountPath = String(data.accountPath || "")
    root.plan = String(data.plan || "")
    root.usedBytes = Number(data.usedBytes) || 0
    root.quotaBytes = Number(data.quotaBytes) || 0
    root.usagePercent = Number(data.usagePercent) || 0
    root.quotaKnown = data.quotaKnown === true
    if (!statusOnly) {
      root.files = Array.isArray(data.files) ? data.files : []
      root.fullLoaded = true
    }
    // The daemon has reached the state that was asked for, so drop the optimistic value.
    if (root.desired !== -1 && root.running === (root.desired === 1)) root.desired = -1
  }

  // Starts the daemon and opens the account link it prints (dropbox-cli start).
  function login() {
    if (!root.installed) return
    root.actionsRunning++
    Util.capture(["dropbox-cli", "start"], function(out, code) {
      root.actionsRunning--
      var link = String(out || "").match(/https?:\/\/[^\s"']+/)
      if (link) Util.run(["xdg-open", link[0]])
      if (code !== 0) root.lastError = String(out || "").trim() || "Could not start Dropbox"
      root.refresh(false)
    })
  }

  function pause() { root.runControl(["dropbox-cli", "stop"], 0) }
  function resume() { root.runControl(["dropbox-cli", "start"], 1) }
  function toggleRunning() { root.active ? root.pause() : root.resume() }

  function runControl(command, desired) {
    if (!root.installed) return
    root.desired = desired
    root.actionsRunning++
    Util.capture(command, function(out, code) {
      root.actionsRunning--
      if (code !== 0) {
        // The daemon did not change state, so drop the optimistic value and show the real one.
        root.desired = -1
        root.lastError = String(out || "").trim() || "dropbox-cli failed"
      }
      root.refresh(true)
    })
  }

  // Opens one synced file with the default application (argv, never a shell string).
  function openFile(file) {
    if (!file || !file.path) return
    Util.run(["xdg-open", String(file.path)])
  }

  function openFolder() {
    if (root.accountPath !== "") Util.run(["xdg-open", root.accountPath])
  }

  Timer {
    interval: 30000
    running: root.installed
    repeat: true
    triggeredOnStart: true
    onTriggered: root.refresh(true)
  }

  IpcHandler {
    target: "dropbox"

    function status(): string {
      return JSON.stringify({ installed: root.installed, running: root.running, active: root.active,
        authenticated: root.authenticated, statusText: root.statusText })
    }
    function refresh(): void { root.refresh(false) }
    function login(): void { root.login() }
    function toggle(): void { root.toggleRunning() }
  }
}
