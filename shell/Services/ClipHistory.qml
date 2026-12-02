pragma Singleton

import QtQuick
import Quickshell
import Quickshell.Io

// Clipboard history on cliphist (Arch package `cliphist`). A `wl-paste --watch cliphist
// store` process records every copy, text and images, for the session.
//   entries      [{ id, preview, raw }] from `cliphist list`, newest first
//   refresh()    reloads entries (the clipboard overlay calls it when it opens)
//   copy(id, done)    puts entry `id` on the clipboard with wl-copy
//   remove(id, done)  deletes entry `id`
//   clear()           wipes the history
// done(exitCode) is optional. cliphist input goes in as bash "$1" or on stdin, never
// spliced into a shell string. Commands run one at a time, in order.
Singleton {
  id: root

  // `raw` is the whole list line, which cliphist decode and delete read.
  property var entries: []
  property bool refreshAgain: false
  property var queue: []
  property var job: null

  function find(id) {
    for (var i = 0; i < root.entries.length; i++)
      if (root.entries[i].id === String(id)) return root.entries[i]
    return null
  }

  function parse(text) {
    var rows = []
    var lines = String(text || "").split("\n")
    for (var i = 0; i < lines.length; i++) {
      var tab = lines[i].indexOf("\t")
      if (tab > 0) rows.push({ id: lines[i].slice(0, tab), preview: lines[i].slice(tab + 1), raw: lines[i] })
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

  // Records every clipboard change. Restarted if it dies.
  Process {
    id: watcher
    command: ["wl-paste", "--watch", "cliphist", "store"]
    running: true
    onExited: restartTimer.restart()
  }

  Timer {
    id: restartTimer
    interval: 1000
    onTriggered: watcher.running = true
  }

  Component.onCompleted: root.refresh()
}
