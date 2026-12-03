pragma Singleton

import QtQuick
import Quickshell
import qs.Commons

// Session state the bar indicators show that has no event to follow, probed on a timer
// once for the whole shell (each bar's indicators widget used to run its own probes).
// A consumer says which probes it needs with watch(ids) and stops with unwatch(ids);
// a probe runs only while someone watches it. Ids: "RemoteSession", "ScreenRecording",
// "PasswordlessSudo", "PasswordlessLogin".
// API: remoteServers ([names of remote desktop servers this user runs]),
//      externalRecorder (gpu-screen-recorder or wf-recorder running outside Mercury's own
//      recording), sudoOn, loginOn, watch(ids), unwatch(ids), probe(id), probeAll(),
//      stopExternalRecorder().
Singleton {
  id: root

  readonly property string binDir: Quickshell.shellDir + "/../bin"
  readonly property string user: Quickshell.env("USER") || ""

  property var remoteServers: []
  property bool externalRecorder: false
  property bool sudoOn: false
  property bool loginOn: false

  // id -> number of consumers watching it.
  property var watchers: ({})

  function watching(id) {
    return (root.watchers[id] || 0) > 0
  }

  function watch(ids) {
    const next = Object.assign({}, root.watchers)
    const fresh = []
    for (let i = 0; i < ids.length; i++) {
      if (!next[ids[i]]) fresh.push(ids[i])
      next[ids[i]] = (next[ids[i]] || 0) + 1
    }
    root.watchers = next
    for (let i = 0; i < fresh.length; i++) root.probe(fresh[i])
  }

  function unwatch(ids) {
    const next = Object.assign({}, root.watchers)
    for (let i = 0; i < ids.length; i++) {
      if (next[ids[i]] > 1) next[ids[i]] -= 1
      else delete next[ids[i]]
    }
    root.watchers = next
  }

  function probe(id) {
    if (id === "PasswordlessSudo") {
      Util.capture([root.binDir + "/mercury-security-sudo", "active"], function(out, code) { root.sudoOn = code === 0 })
    } else if (id === "PasswordlessLogin") {
      Util.capture([root.binDir + "/mercury-security-login", "active"], function(out, code) { root.loginOn = code === 0 })
    } else if (id === "RemoteSession") {
      // Remote desktop servers owned by this user (process names are cut to 15 characters).
      if (!Util.has("pgrep") || root.user === "") return
      Util.capture(["pgrep", "-l", "-u", root.user, "^(wayvnc|gnome-remote-de|krdpserver|krfb)$"], function(out) {
        const names = []
        const lines = String(out || "").split("\n")
        for (let i = 0; i < lines.length; i++) {
          let name = lines[i].trim().split(/\s+/)[1] || ""
          if (name === "gnome-remote-de") name = "gnome-remote-desktop"
          if (name !== "" && names.indexOf(name) === -1) names.push(name)
        }
        if (JSON.stringify(names) !== JSON.stringify(root.remoteServers)) root.remoteServers = names
      })
    } else if (id === "ScreenRecording") {
      if (!Util.has("pgrep") || root.user === "") return
      Util.capture(["pgrep", "-x", "-u", root.user, "gpu-screen-reco|wf-recorder"], function(out, code) {
        root.externalRecorder = code === 0 && Recording.active !== true
      })
    }
  }

  function probeAll() {
    const ids = Object.keys(root.watchers)
    for (let i = 0; i < ids.length; i++) root.probe(ids[i])
  }

  function stopExternalRecorder() {
    if (root.user === "") return
    Util.capture(["pkill", "-INT", "-x", "-u", root.user, "gpu-screen-reco|wf-recorder"], function() {
      root.probe("ScreenRecording")
    })
  }

  Timer {
    interval: 10000
    running: root.watching("RemoteSession") || root.watching("ScreenRecording")
    repeat: true
    onTriggered: {
      if (root.watching("RemoteSession")) root.probe("RemoteSession")
      if (root.watching("ScreenRecording")) root.probe("ScreenRecording")
    }
  }

  Timer {
    interval: 30000
    running: root.watching("PasswordlessSudo")
    repeat: true
    onTriggered: root.probe("PasswordlessSudo")
  }

  Timer {
    interval: 300000
    running: root.watching("PasswordlessLogin")
    repeat: true
    onTriggered: root.probe("PasswordlessLogin")
  }

  // The security switches are flag files; a change re-reads at once.
  Connections {
    target: Toggles
    function onFlagChanged(name, on) { root.probeAll() }
  }
}
