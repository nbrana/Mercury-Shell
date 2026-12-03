pragma Singleton

import QtQuick
import Quickshell
import Quickshell.Io
import qs.Commons

// Reminders, kept in ~/.local/state/mercury/reminders.json as [{ id, text, at }] where
// `at` is the due time in epoch ms. Once a second the store checks for due reminders,
// sends each one through notify-send (the notification server shows it) and removes it.
//   items        pending reminders, sorted by due time
//   count        number pending
//   add(text, whenIso)  adds one, returns its id ("" if rejected)
//   remove(id)   deletes one          clear()   deletes all
//   summarize()  sends the pending ones as one notification
Singleton {
  id: root

  readonly property string stateDir: Quickshell.env("HOME") + "/.local/state/mercury"
  readonly property string file: root.stateDir + "/reminders.json"

  property var items: []
  readonly property int count: root.items.length
  property bool loaded: false

  function add(text, whenIso) {
    var due = Date.parse(String(whenIso || ""))
    var body = String(text || "").trim()
    if (!root.loaded || isNaN(due) || body === "") return ""
    var id = Date.now().toString(36) + Math.random().toString(36).slice(2, 8)
    root.setItems(root.items.concat([{ id: id, text: body, at: due }]))
    return id
  }

  function remove(id) {
    if (!root.loaded) return
    root.setItems(root.items.filter(function (item) { return item.id !== String(id) }))
  }

  // Sends the pending reminders as one notification: "in 4m 30s (14:05)  text" per line.
  function summarize() {
    if (!root.loaded) return
    if (root.items.length === 0) {
      Util.run(["notify-send", "--app-name=Mercury", "--", "Reminders", "None pending"])
      return
    }
    var now = Date.now()
    var lines = root.items.map(function (item) {
      var secs = Math.max(0, Math.round((item.at - now) / 1000))
      var left = secs >= 60 ? Math.floor(secs / 60) + "m " + (secs % 60) + "s" : secs + "s"
      return "in " + left + " (" + Qt.formatTime(new Date(item.at), "HH:mm") + ")  " + item.text
    })
    Util.run(["notify-send", "--app-name=Mercury", "--", "Reminders", lines.join("\n")])
  }

  function clear() {
    if (root.loaded) root.setItems([])
  }

  function setItems(next) {
    root.items = next.slice().sort(function (a, b) { return a.at - b.at })
    store.setText(JSON.stringify(root.items, null, 2) + "\n")
  }

  function sanitize(data) {
    var out = []
    if (!Array.isArray(data)) return out
    for (let i = 0; i < data.length; i++) {
      let item = data[i]
      if (item && typeof item.id === "string" && typeof item.text === "string" && typeof item.at === "number")
        out.push({ id: item.id, text: item.text, at: item.at })
    }
    return out
  }

  function receive(raw) {
    var data
    try { data = JSON.parse(raw) } catch (e) { data = [] }
    root.items = root.sanitize(data).sort(function (a, b) { return a.at - b.at })
    root.loaded = true
  }

  function checkDue() {
    var now = Date.now()
    var due = root.items.filter(function (item) { return item.at <= now })
    if (due.length === 0) return
    root.setItems(root.items.filter(function (item) { return item.at > now }))
    for (let i = 0; i < due.length; i++)
      Util.run(["notify-send", "--app-name=Mercury", "--", "Reminder", due[i].text])
  }

  // The state directory must exist before the file can be written.
  Process {
    id: mkdirProc
    command: ["mkdir", "-p", root.stateDir]
    running: true
    onExited: store.path = root.file
  }

  FileView {
    id: store
    path: ""
    atomicWrites: true
    printErrors: false
    onLoaded: root.receive(text())
    onLoadFailed: root.receive("[]")
  }

  Timer {
    interval: 1000
    repeat: true
    running: root.loaded && root.count > 0
    onTriggered: root.checkDue()
  }
}
