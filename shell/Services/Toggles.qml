pragma Singleton

import QtQuick
import Quickshell
import Quickshell.Io
import qs.Commons

// On/off flags kept as empty files in ~/.local/state/mercury/toggles/ (a file present
// means on), so scripts can flip them with touch and rm. The bar hides on "bar-off".
//   states            name -> true for every flag that is on (reactive)
//   isOn(name)        whether the flag file exists (reactive through `states`)
//   set(name, on)     create or remove the flag file; the in-memory state changes at once
//   toggle(name)      flip it
//   sync()            re-read the directory (scripts can call `flags sync` after writing)
//   signal flagChanged(name, on)
// IPC target "flags": list, isOn <name>, set <name> <true|false>, toggle <name>, sync.
// Names are plain file names: letters, digits, dot, dash and underscore.
// Note: Overlays/ has its own Toggles.qml (the toggles menu). Code in that folder that
// needs this service imports it qualified: `import qs.Services as S`, then S.Toggles.
Singleton {
  id: root

  readonly property string dir: {
    var state = Quickshell.env("XDG_STATE_HOME")
    if (!state) state = Quickshell.env("HOME") + "/.local/state"
    return state + "/mercury/toggles"
  }

  property var states: ({})
  // Set once the directory exists, so the watch below has something to watch.
  property bool ready: false

  signal flagChanged(string name, bool on)

  function validName(name) {
    return /^[A-Za-z0-9._-]+$/.test(String(name)) && name !== "." && name !== ".."
  }

  function isOn(name) {
    return root.states[String(name)] === true
  }

  function set(name, on) {
    name = String(name)
    if (!root.validName(name)) {
      console.warn("Toggles: bad flag name", name)
      return
    }
    on = !!on
    root.apply(name, on)
    var path = root.dir + "/" + name
    if (on) Util.run(["sh", "-c", "mkdir -p -- \"$1\" && : > \"$2\"", "sh", root.dir, path])
    else Util.run(["rm", "-f", "--", path])
  }

  function toggle(name) {
    root.set(name, !root.isOn(name))
  }

  // Records a state and announces it when it differs from the last one.
  function apply(name, on) {
    if (root.isOn(name) === on) return
    var next = {}
    for (let key in root.states) next[key] = root.states[key]
    if (on) next[name] = true
    else delete next[name]
    root.states = next
    root.flagChanged(name, on)
  }

  function sync() {
    if (!scan.running) scan.running = true
  }

  function readScan(text) {
    var seen = {}
    var lines = String(text).split("\n")
    for (let i = 0; i < lines.length; i++) {
      let name = lines[i].trim()
      if (name !== "" && root.validName(name)) seen[name] = true
    }
    var key
    for (key in root.states) {
      if (!seen[key]) root.apply(key, false)
    }
    for (key in seen) root.apply(key, true)
  }

  Process {
    id: scan
    command: ["find", root.dir, "-mindepth", "1", "-maxdepth", "1", "-type", "f", "-printf", "%f\\n"]
    stdout: StdioCollector {
      onStreamFinished: root.readScan(text)
    }
  }

  // A FileView on the directory reports changes to its entries. It cannot watch a
  // directory that does not exist yet, so the directory is created first.
  FileView {
    path: root.ready ? root.dir : ""
    watchChanges: true
    printErrors: false
    onFileChanged: root.sync()
  }

  // Safety net: a directory watch can stop delivering after quick bursts of changes.
  Timer {
    interval: 30000
    running: root.ready
    repeat: true
    onTriggered: root.sync()
  }

  Component.onCompleted: {
    Util.capture(["mkdir", "-p", "--", root.dir], function() {
      root.ready = true
      root.sync()
    })
  }

  IpcHandler {
    target: "flags"

    function list(): string {
      return Object.keys(root.states).sort().join("\n")
    }

    function isOn(name: string): bool {
      return root.isOn(name)
    }

    function set(name: string, on: bool): void {
      root.set(name, on)
    }

    function toggle(name: string): void {
      root.toggle(name)
    }

    function sync(): void {
      root.sync()
    }
  }
}
