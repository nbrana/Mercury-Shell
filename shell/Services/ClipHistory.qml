pragma Singleton

import QtQuick
import Quickshell
import Quickshell.Io
import qs.Commons

// Clipboard history on cliphist (Arch package `cliphist`). `wl-paste --watch
// mercury-clipboard-store` records every copy, text and images, for the session. That
// script skips copies the source marked as secret (x-kde-passwordManagerHint, as password
// managers set) and offers the newest entry again when the app that owned the clipboard
// exits, so a copy outlives its source.
//   available    cliphist is installed (false: the overlay says to install it)
//   entries      [{ id, preview, raw, image }] from `cliphist list`, newest first;
//                image is the file type ("png", "jpeg", ...) for binary entries, else ""
//   refresh()    reloads entries (the clipboard overlay calls it when it opens)
//   copy(id, done)    puts entry `id` on the clipboard with wl-copy
//   open(id, done)    writes entry `id` to a temporary file and opens it with xdg-open
//   remove(id, done)  deletes entry `id`
//   clear()           wipes the history
// done(exitCode) is optional. cliphist input goes in as bash "$1" or on stdin, never
// spliced into a shell string. Commands run one at a time, in order.
Singleton {
  id: root

  // `raw` is the whole list line, which cliphist decode and delete read.
  property var entries: []
  readonly property bool available: Util.has("cliphist")
  readonly property string storeTool: Quickshell.shellDir + "/../bin/mercury-clipboard-store"
  property bool refreshAgain: false
  property var queue: []
  property var job: null

  function find(id) {
    for (let i = 0; i < root.entries.length; i++)
      if (root.entries[i].id === String(id)) return root.entries[i]
    return null
  }

  function parse(text) {
    var rows = []
    var lines = String(text || "").split("\n")
    for (let i = 0; i < lines.length; i++) {
      let tab = lines[i].indexOf("\t")
      if (tab <= 0) continue
      let preview = lines[i].slice(tab + 1)
      let binary = preview.match(/^\[\[ binary data .*?\b(png|jpe?g|webp|gif|bmp|tiff?|svg)\b/i)
      rows.push({ id: lines[i].slice(0, tab), preview: preview, raw: lines[i], image: binary ? binary[1].toLowerCase() : "" })
    }
    return rows
  }

  function refresh() {
    if (listProc.running) {
      root.refreshAgain = true
      return
    }
    listProc.running = true
  }

  function copy(id, done) {
    var row = root.find(id)
    if (!row) {
      if (done) done(1)
      return
    }
    root.enqueue(["bash", "-c", "printf '%s\\n' \"$1\" | cliphist decode | wl-copy", "_", row.raw], done)
  }

  // Opens the entry in its default app: images in the image viewer, text in the editor.
  // The file lands in $XDG_RUNTIME_DIR/mercury/clipboard-open/, private to the user.
  function open(id, done) {
    var row = root.find(id)
    if (!row) {
      if (done) done(1)
      return
    }
    var ext = row.image ? (row.image === "jpeg" ? "jpg" : row.image) : "txt"
    root.enqueue(["bash", "-c",
      "dir=\"${XDG_RUNTIME_DIR:-/tmp}/mercury/clipboard-open\"; mkdir -p -m 700 \"$dir\" || exit 1; " +
      "f=$(mktemp \"$dir/clip-XXXXXX.$2\") || exit 1; " +
      "printf '%s\\n' \"$1\" | cliphist decode >\"$f\" && setsid -f xdg-open \"$f\" >/dev/null 2>&1",
      "_", row.raw, ext], done)
  }

  function remove(id, done) {
    var row = root.find(id)
    if (!row) {
      if (done) done(1)
      return
    }
    root.enqueue(["bash", "-c", "printf '%s\\n' \"$1\" | cliphist delete", "_", row.raw], function (code) {
      root.refresh()
      if (done) done(code)
    })
  }

  function clear() {
    root.enqueue(["cliphist", "wipe"], function () { root.refresh() })
  }

  // Runs argv and calls done(exitCode) after it exits. No output is read: wl-copy
  // forks a daemon that holds the pipe open, so waiting for stdout would hang.
  function enqueue(argv, done) {
    root.queue = root.queue.concat([{ argv: argv, done: done }])
    root.pump()
  }

  function pump() {
    if (runner.running || root.queue.length === 0) return
    root.job = root.queue[0]
    root.queue = root.queue.slice(1)
    runner.command = root.job.argv
    runner.running = true
  }

  Process {
    id: runner
    onExited: (exitCode) => {
      var finished = root.job
      root.job = null
      if (finished && finished.done) finished.done(exitCode)
      Qt.callLater(root.pump)
    }
  }

  Process {
    id: listProc
    command: ["cliphist", "list"]
    stdout: StdioCollector {
      onStreamFinished: root.entries = root.parse(text)
    }
    onExited: {
      if (root.refreshAgain) {
        root.refreshAgain = false
        Qt.callLater(root.refresh)
      }
    }
  }

  // Records every clipboard change through mercury-clipboard-store (see the top of this
  // file). Restarted if it dies. Quickshell does not stop a Process's children when the
  // shell is killed or crashes, and wl-paste never writes to the closed pipe, so
  // setpriv --pdeathsig ends it with the shell; otherwise each one left behind would store
  // every copy again.
  Process {
    id: watcher
    command: ["setpriv", "--pdeathsig", "TERM", "wl-paste", "--watch", root.storeTool]
    running: true
    onExited: restartTimer.restart()
  }

  // Waits 5 s between restarts, so a missing wl-paste does not spin.
  Timer {
    id: restartTimer
    interval: 5000
    onTriggered: watcher.running = true
  }

  Component.onCompleted: root.refresh()
}
