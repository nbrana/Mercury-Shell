pragma Singleton

import QtQuick
import Quickshell
import qs.Commons

// Tailscale state from `tailscale status --json`, refreshed every 30 seconds and
// after each up/down. Actions run `tailscale up` and `tailscale down` through argv
// lists. Exit nodes, account switching and file sharing are not ported.
Singleton {
  id: root

  property bool installed: true
  // BackendState "Running" (the tailnet is up on this machine).
  property bool running: false
  property bool needsLogin: false
  property string backendState: "Unknown"
  property string selfName: ""
  property string selfIp: ""
  // [{ name, ip, online, os }], online peers first.
  property var peers: []
  property bool busy: false
  property string lastError: ""

  readonly property string statusText: {
    if (!root.installed) return "Not installed"
    if (root.needsLogin) return "Sign-in required"
    if (root.running) return root.selfIp !== "" ? root.selfIp : "Connected"
    return root.backendState === "Unknown" ? "Unavailable" : "Off"
  }

  function refresh() {
    Util.capture(["tailscale", "status", "--json"], function(out, code) {
      root.parse(out, code)
    })
  }

  function parse(out, code) {
    var data = null
    try {
      data = JSON.parse(out)
    } catch (e) {
      data = null
    }
    if (!data || typeof data !== "object") {
      root.installed = code !== 127
      root.running = false
      root.needsLogin = false
      root.backendState = "Unknown"
      root.peers = []
      return
    }
    root.installed = true
    root.backendState = String(data.BackendState || "Unknown")
    root.running = root.backendState === "Running"
    root.needsLogin = root.backendState === "NeedsLogin"

    var self = data.Self || {}
    root.selfName = String(self.HostName || "")
    root.selfIp = (self.TailscaleIPs || []).filter(function(ip) { return String(ip).indexOf(".") !== -1 })[0] || ""

    var list = []
    var map = data.Peer || {}
    for (var key in map) {
      var p = map[key]
      if (!p) continue
      list.push({
        name: String(p.HostName || p.DNSName || ""),
        ip: (p.TailscaleIPs || []).filter(function(ip) { return String(ip).indexOf(".") !== -1 })[0] || "",
        online: p.Online === true,
        os: String(p.OS || "")
      })
    }
    list.sort(function(a, b) {
      if (a.online !== b.online) return a.online ? -1 : 1
      return a.name.localeCompare(b.name)
    })
    root.peers = list
  }

  // Runs `tailscale <args>` (up or down), then re-reads the status.
  function runAction(args) {
    root.busy = true
    root.lastError = ""
    Util.capture(["tailscale"].concat(args), function(out, code) {
      root.busy = false
      if (code !== 0) root.lastError = String(out).trim() || "tailscale " + args[0] + " failed"
      root.refresh()
    })
  }

  function up() {
    root.runAction(["up"])
  }

  function down() {
    root.runAction(["down"])
  }

  function toggle() {
    if (root.running) root.down()
    else root.up()
  }

  function copyText(text) {
    if (text) Util.run(["wl-copy", String(text)])
  }

  Timer {
    interval: 30000
    running: true
    repeat: true
    triggeredOnStart: true
    onTriggered: root.refresh()
  }
}
