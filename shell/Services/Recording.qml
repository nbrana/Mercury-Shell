pragma Singleton

import QtQuick
import Quickshell
import Quickshell.Io
import qs.Commons
import qs.Services

// Screen recording with gpu-screen-recorder. start("screen") records the focused output
// (Niri.focusedOutput). start("region") asks slurp for a box first. Files go to ~/Videos.
// stop() sends SIGINT so the file is finalised, and SIGKILL follows after 5 seconds if the
// recorder has not exited. `pid` is the recorder's process id while it runs.
Singleton {
  id: root

  property bool active: false
  // True from start() until the recorder launches. The region picker may be open then.
  property bool starting: false
  // File being written, or the last one written.
  property string file: ""
  readonly property var pid: recorder.processId
  readonly property string videosDir: Quickshell.env("HOME") + "/Videos"

  property bool stopping: false

  function start(mode) {
    if (root.active || root.starting) return
    if (mode !== "screen" && mode !== "region") return
    root.starting = true
    Util.capture(["mkdir", "-p", root.videosDir], function() {
      if (mode === "region") root.pickRegion()
      else root.launch("screen", "")
    })
  }

  function stop() {
    if (!root.active || root.stopping) return
    root.stopping = true
    recorder.signal(2)
    killTimer.restart()
  }

  function pickRegion() {
    // slurp prints the box as WxH+X+Y, the form gpu-screen-recorder takes for -region.
    Util.capture(["slurp", "-f", "%wx%h+%x+%y"], function(out, code) {
      var region = String(out).trim()
      if (code !== 0 || !/^\d+x\d+\+-?\d+\+-?\d+$/.test(region)) {
        root.starting = false
        return
      }
      root.launch("region", region)
    })
  }

  function launch(mode, region) {
    var target = mode === "region" ? "region" : Niri.focusedOutput
    if (!target) {
      root.fail("No focused output to record")
      return
    }

    var stamp = Qt.formatDateTime(new Date(), "yyyy-MM-dd_HH-mm-ss")
    root.file = root.videosDir + "/screenrecording-" + stamp + ".mp4"

    var args = ["gpu-screen-recorder", "-w", target]
    if (mode === "region") args = args.concat(["-region", region])
    args = args.concat(["-f", "60", "-fm", "cfr", "-fallback-cpu-encoding", "yes", "-o", root.file])

    recorder.command = args
    root.stopping = false
    root.active = true
    root.starting = false
    recorder.running = true
  }

  function fail(message) {
    root.starting = false
    Util.run(["notify-send", "-a", "Mercury", "-u", "critical", "Screen recording", message])
  }

  Timer {
    id: killTimer
    interval: 5000
    repeat: false
    onTriggered: if (recorder.running) recorder.signal(9)
  }

  Process {
    id: recorder

    onExited: function(exitCode, exitStatus) {
      killTimer.stop()
      var wasStopping = root.stopping
      root.active = false
      root.stopping = false
      if (wasStopping) {
        Util.run(["notify-send", "-a", "Mercury", "Screen recording saved", root.file])
      } else {
        root.fail("gpu-screen-recorder exited with code " + exitCode)
      }
    }
  }
}
