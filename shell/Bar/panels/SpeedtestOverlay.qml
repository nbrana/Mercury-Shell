import QtQuick
import Quickshell.Io
import qs.Commons
import qs.Services
import qs.Ui as Ui

// Internet speed test overlay (port of omarchy/shell/plugins/panels/speedtest): the Ui
// SpeedTestOverlay dials in Mbit/s, titled with the connection under test. Loaded by
// Services/Network.qml while Network.speedtestOpen; each Network.runSpeedtest() starts a
// fresh run. Closing it kills the measurement so no traffic keeps flowing behind it.
// Runs bin/mercury-network-speedtest down, then up; each prints live readings and the
// steady-state figure last. Config `network.speedtestBackend`: "curl" (default, live
// readings from speed.cloudflare.com) or "speedtest-cli" (one final figure; needs the
// speedtest-cli package, and falls back to curl when it is missing).
Ui.SpeedTestOverlay {
  id: root

  property string phase: ""
  property bool expectedStop: false
  property bool pendingRun: false
  property string stderrText: ""
  property real downloadMbps: 0
  property real uploadMbps: 0
  readonly property string backend: {
    var b = String(Config.get("network.speedtestBackend", "curl"))
    return b === "speedtest-cli" && Util.has("speedtest-cli") ? "speedtest-cli" : "curl"
  }

  open: Network.speedtestOpen
  layerNamespace: "mercury-network-speedtest"
  title: Network.kind === "wifi" ? Network.activeName : (Network.kind === "wired" ? "Ethernet" : "")
  leftLabel: "DOWNLOAD"
  rightLabel: "UPLOAD"
  unit: "Mbps"
  leftValue: root.downloadMbps
  rightValue: root.uploadMbps
  leftLive: root.running && root.phase === "down"
  rightLive: root.running && root.phase === "up"
  runAgainText: "Run again"

  onCloseRequested: Network.speedtestOpen = false
  onRunAgainRequested: root.runTest()

  Component.onCompleted: root.runTest()
  Component.onDestruction: root.stop()

  Connections {
    target: Network
    function onSpeedtestRequestChanged() {
      if (Network.speedtestOpen) root.runTest()
    }
    function onSpeedtestOpenChanged() {
      if (!Network.speedtestOpen) root.stop()
    }
  }

  function stop() {
    root.pendingRun = false
    phaseTimer.stop()
    root.phase = ""
    root.running = false
    if (proc.running) {
      root.expectedStop = true
      proc.running = false
    }
  }

  function runTest() {
    if (proc.running) {
      // A dismissal's SIGTERM is still landing: queue the run for onExited.
      root.pendingRun = true
      if (!root.expectedStop) {
        root.expectedStop = true
        proc.running = false
      }
      return
    }
    root.error = ""
    root.downloadMbps = 0
    root.uploadMbps = 0
    root.running = true
    root.startPhase("down")
  }

  function startPhase(next) {
    root.expectedStop = false
    root.phase = next
    root.stderrText = ""
    proc.command = [Network.script("mercury-network-speedtest"), "--backend", root.backend, next]
    proc.running = true
    phaseTimer.restart()
  }

  function onLine(line) {
    var value = parseFloat(line)
    if (!isFinite(value) || value < 0) return
    if (root.phase === "down") root.downloadMbps = value
    else if (root.phase === "up") root.uploadMbps = value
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
      phaseTimer.stop()
      if (root.pendingRun) {
        root.pendingRun = false
        root.expectedStop = false
        if (Network.speedtestOpen) Qt.callLater(root.runTest)
        return
      }
      if (root.expectedStop) {
        root.expectedStop = false
        return
      }
      if (code !== 0) {
        root.error = root.stderrText || "The speed test failed"
        root.phase = ""
        root.running = false
        return
      }
      if (root.phase === "down") {
        root.startPhase("up")
        return
      }
      root.phase = ""
      root.running = false
    }
  }

  // A watchdog for a helper that never exits (speedtest-cli can take ~40 s).
  Timer {
    id: phaseTimer
    interval: root.backend === "speedtest-cli" ? 90000 : 25000
    onTriggered: {
      root.error = "The speed test timed out"
      root.phase = ""
      root.running = false
      if (proc.running) {
        root.expectedStop = true
        proc.running = false
      }
    }
  }
}
