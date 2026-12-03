import QtQuick
import Quickshell
import Quickshell.Io
import qs.Commons
import qs.Services
import qs.Ui as Ui

// Disk speed test overlay (port of omarchy/shell/plugins/panels/disk-speedtest): read and
// write dials in MB/s, titled with the disk model. Loaded by Services/Network.qml while
// Network.diskSpeedtestOpen (IPC `network diskSpeedtest`, or a menu row); each
// Network.runDiskSpeedtest() starts a fresh run. Runs bin/mercury-disk-speedtest, which
// prints "disk <model>", then "read <MB/s>" and "write <MB/s>" lines; its scratch files
// are unlinked, so closing the overlay (which kills it) leaves nothing behind.
// Config `network.diskSpeedtestDir` picks the directory to test (default ~/.cache/mercury).
Ui.SpeedTestOverlay {
  id: root

  property string phase: ""
  property bool expectedStop: false
  property bool pendingRun: false
  property string stderrText: ""
  property string diskName: ""
  property real readMBps: 0
  property real writeMBps: 0

  open: Network.diskSpeedtestOpen
  layerNamespace: "mercury-disk-speedtest"
  title: root.diskName
  leftLabel: "READ"
  rightLabel: "WRITE"
  unit: "MB/s"
  scaleStops: [500, 1000, 2500, 5000, 10000, 15000]
  leftValue: root.readMBps
  rightValue: root.writeMBps
  leftLive: root.running && root.phase === "read"
  rightLive: root.running && root.phase === "write"
  runAgainText: "Run again"

  onCloseRequested: Network.diskSpeedtestOpen = false
  onRunAgainRequested: root.runTest()

  Component.onCompleted: root.runTest()
  Component.onDestruction: root.stop()

  Connections {
    target: Network
    function onDiskSpeedtestRequestChanged() {
      if (Network.diskSpeedtestOpen) root.runTest()
    }
    function onDiskSpeedtestOpenChanged() {
      if (!Network.diskSpeedtestOpen) root.stop()
    }
  }

  function stop() {
    root.pendingRun = false
    root.phase = ""
    root.running = false
    if (proc.running) {
      root.expectedStop = true
      proc.running = false
    }
  }

  function runTest() {
    if (proc.running) {
      root.pendingRun = true
      if (!root.expectedStop) {
        root.expectedStop = true
        proc.running = false
      }
      return
    }
    root.error = ""
    root.diskName = ""
    root.readMBps = 0
    root.writeMBps = 0
    root.stderrText = ""
    root.phase = "read"
    root.running = true
    root.expectedStop = false
    var argv = [Network.script("mercury-disk-speedtest")]
    var dir = String(Config.get("network.diskSpeedtestDir", ""))
    if (dir !== "") argv.push(dir.replace(/^~(?=\/|$)/, String(Quickshell.env("HOME"))))
    proc.command = argv
    proc.running = true
  }

  function onLine(line) {
    var parts = String(line).trim().split(/\s+/)
    if (parts.length < 2) return
    if (parts[0] === "disk") {
      root.diskName = parts.slice(1).join(" ")
      return
    }
    var value = parseFloat(parts[1])
    if (!isFinite(value) || value < 0) return
    if (parts[0] === "read") {
      root.phase = "read"
      root.readMBps = value
    } else if (parts[0] === "write") {
      root.phase = "write"
      root.writeMBps = value
    }
  }

  Process {
    id: proc
    stdout: SplitParser {
      onRead: (line) => root.onLine(line)
    }
    stderr: StdioCollector {
      onStreamFinished: {
        root.stderrText = String(text || "").trim()
        if (root.error !== "" && root.stderrText !== "") root.error = root.stderrText
      }
    }
    onExited: (code) => {
      if (root.pendingRun) {
        root.pendingRun = false
        root.expectedStop = false
        if (Network.diskSpeedtestOpen) Qt.callLater(root.runTest)
        return
      }
      if (!root.expectedStop && code !== 0) root.error = root.stderrText || "The disk speed test failed"
      root.expectedStop = false
      root.phase = ""
      root.running = false
    }
  }
}
