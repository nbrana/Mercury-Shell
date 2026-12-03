pragma Singleton

import QtQuick
import Quickshell
import Quickshell.Io
import qs.Commons
import qs.Services

// Pending system updates, from bin/mercury-update-check --count (pacman-contrib's
// checkupdates; needs no root). Checks at start, every 6 hours, and when the network
// comes back with full connectivity.
//   count        pending packages (0 when up to date or unknown)
//   available    count > 0
//   checking     a check is running
//   missing      checkupdates is not installed: show "install pacman-contrib"
//   lastChecked  Date of the last finished check, or null
//   refresh()    check now;  clear()  forget the count (after an update has run)
// IPC target "updates": refresh, clear, count (prints the number).
Singleton {
  id: root

  property int count: 0
  readonly property bool available: root.count > 0
  property bool checking: false
  property bool missing: false
  property var lastChecked: null

  // bin/ beside shell/, as Config.configTool does, so this works before the install links it.
  readonly property string checkTool: Quickshell.shellDir + "/../bin/mercury-update-check"

  function refresh() {
    if (root.checking) return
    root.checking = true
    Util.capture([root.checkTool, "--count"], function(out, code) {
      root.checking = false
      root.lastChecked = new Date()
      if (code === 0) {
        let n = parseInt(String(out).trim(), 10)
        root.count = isNaN(n) ? 0 : n
        root.missing = false
      } else if (code === 1) {
        root.count = 0
        root.missing = false
      } else {
        // Exit 2: usage error or checkupdates missing.
        root.count = 0
        root.missing = true
      }
    })
  }

  function clear() {
    root.count = 0
  }

  Timer {
    interval: 6 * 60 * 60 * 1000
    running: true
    repeat: true
    onTriggered: root.refresh()
  }

  // A short wait at start and after reconnecting, so a flapping link checks once.
  Timer {
    id: settle
    interval: 15000
    onTriggered: root.refresh()
  }

  Connections {
    target: Network
    function onConnectivityChanged() {
      if (Network.connectivity === "full") settle.restart()
    }
  }

  Component.onCompleted: settle.restart()

  IpcHandler {
    target: "updates"

    function refresh(): void {
      root.refresh()
    }

    function clear(): void {
      root.clear()
    }

    function count(): string {
      return String(root.count)
    }
  }
}
