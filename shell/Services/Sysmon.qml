pragma Singleton

import QtQuick
import Quickshell
import Quickshell.Io

// CPU and memory use, read from /proc every 2 seconds. CPU is the share of time
// not idle since the previous sample, so the first reading is 0 until a second one.
Singleton {
  id: root

  // Whole percentages.
  property int cpu: 0
  property int memory: 0
  // Bytes.
  property real memUsed: 0
  property real memTotal: 0
  property bool ready: false

  property var _last: null

  function refresh() {
    statFile.reload()
    memFile.reload()
  }

  function parseStat(text) {
    var line = String(text).split("\n")[0] || ""
    var fields = line.trim().split(/\s+/).slice(1).map(Number)
    if (fields.length < 5) return
    // user nice system idle iowait irq softirq steal: idle time is idle + iowait.
    var total = 0
    for (var i = 0; i < Math.min(fields.length, 8); i++) total += fields[i]
    var idle = fields[3] + fields[4]
    if (root._last) {
      var dt = total - root._last.total
      var di = idle - root._last.idle
      root.cpu = dt > 0 ? Math.round(100 * (1 - di / dt)) : root.cpu
    }
    root._last = { total: total, idle: idle }
    root.ready = true
  }

  function parseMeminfo(text) {
    var total = 0
    var available = 0
    var lines = String(text).split("\n")
    for (var i = 0; i < lines.length; i++) {
      var m = lines[i].match(/^(MemTotal|MemAvailable):\s+(\d+)/)
      if (!m) continue
      if (m[1] === "MemTotal") total = Number(m[2]) * 1024
      else available = Number(m[2]) * 1024
    }
    if (total <= 0) return
    root.memTotal = total
    root.memUsed = total - available
    root.memory = Math.round(100 * root.memUsed / total)
  }

  FileView {
    id: statFile
    path: "/proc/stat"
    printErrors: false
    onLoaded: root.parseStat(text())
  }

  FileView {
    id: memFile
    path: "/proc/meminfo"
    printErrors: false
    onLoaded: root.parseMeminfo(text())
  }

  Timer {
    interval: 2000
    running: true
    repeat: true
    triggeredOnStart: true
    onTriggered: root.refresh()
  }
}
