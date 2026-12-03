// A custom command module: { "id": "x", "type": "command", "exec": "...", ... } in
// bar.layout (an entry with `exec` and no type works too). Waybar-style.
// Settings:
//   exec           command whose output is shown (run with `bash -lc`: it is the user's
//                  own config, so a shell string is accepted here)
//   interval       seconds between runs (default 0: run once; with `stream` the command
//                  keeps running and every output line replaces the label)
//   stream         true: a long-running command, one update per line
//   glyph          Nerd Font glyph shown before the text (also the vertical-bar label)
//   format         "{}" is replaced by the text ("CPU {}%")
//   maxLength      characters before the label is cut (default 40)
//   onClick, onRightClick, onMiddleClick, onScrollUp, onScrollDown
//                  commands for those inputs (bash -lc); the module re-runs `exec` after
//                  each one (unless streaming)
//   tooltip        false hides the tooltip
// Output: plain text (first line is the label, the rest the tooltip), or JSON
// { "text", "tooltip", "class", "alt", "percentage" }. `class` urgent|critical paints
// the urgent colour, warning the warning colour, good|success the success colour,
// muted|inactive|disabled the muted colour. Empty text hides the module.

import QtQuick
import Quickshell.Io
import qs.Commons

StatusButton {
  id: root

  readonly property string execCommand: String(root.settings.exec || "")
  readonly property int interval: Math.max(0, Number(root.settings.interval) || 0)
  readonly property bool stream: root.settings.stream === true
  readonly property int maxLength: Number(root.settings.maxLength) > 0 ? Number(root.settings.maxLength) : 40

  property string label: ""
  property string tip: ""
  property string cssClass: ""

  function apply(output) {
    var raw = String(output || "").replace(/\s+$/, "")
    var text = raw
    var tip = ""
    var cls = ""
    var json = null
    if (raw.charAt(0) === "{") {
      try {
        json = JSON.parse(raw)
      } catch (e) {
        json = null
      }
    }
    if (json && typeof json === "object") {
      text = String(json.text === undefined || json.text === null ? "" : json.text)
      tip = String(json.tooltip || "")
      cls = Array.isArray(json["class"]) ? json["class"].join(" ") : String(json["class"] || "")
    } else {
      let lines = raw.split("\n")
      text = lines[0] || ""
      tip = lines.slice(1).join("\n")
    }
    var format = String(root.settings.format || "")
    if (format !== "" && text !== "") text = format.replace(/\{\}/g, text)
    if (text.length > root.maxLength) text = text.substring(0, root.maxLength - 1) + "…"
    root.label = text
    root.tip = tip
    root.cssClass = cls
  }

  function refresh() {
    if (root.execCommand === "" || root.stream) return
    if (runner.running) return
    runner.running = true
  }

  function runAction(key) {
    var cmd = String(root.settings[key] || "")
    if (cmd === "") return
    Util.capture(["bash", "-lc", cmd], function() { root.refresh() })
  }

  function classColor(cls, fallback) {
    var c = " " + String(cls).toLowerCase() + " "
    if (/ (urgent|critical|error) /.test(c)) return Theme.urgent
    if (/ warning /.test(c)) return Theme.warning
    if (/ (good|success) /.test(c)) return Theme.success
    if (/ (muted|inactive|disabled) /.test(c)) return Theme.muted
    return fallback
  }

  shown: root.label !== ""
  glyph: String(root.settings.glyph || "")
  text: root.label
  verticalText: root.glyph === "" ? root.label.substring(0, 3) : ""
  textColor: root.classColor(root.cssClass, Theme.foreground)
  glyphColor: root.classColor(root.cssClass, Theme.foreground)
  tooltipText: root.settings.tooltip === false ? "" : root.tip

  onPrimaryClicked: root.runAction("onClick")
  onSecondaryClicked: root.runAction("onRightClick")
  onMiddleClicked: root.runAction("onMiddleClick")
  onScrolled: (delta) => root.runAction(delta > 0 ? "onScrollUp" : "onScrollDown")
  onExecCommandChanged: {
    root.label = ""
    Qt.callLater(root.refresh)
  }

  Component.onCompleted: root.refresh()

  // Polling (or one-shot) runs.
  Process {
    id: runner
    command: ["bash", "-lc", root.execCommand]
    stdout: StdioCollector {
      onStreamFinished: root.apply(text)
    }
  }

  // Streaming runs: one label per line; restarted 5 s after it exits.
  Process {
    id: streamer
    running: root.stream && root.execCommand !== ""
    command: ["bash", "-lc", root.execCommand]
    stdout: SplitParser {
      onRead: (line) => root.apply(line)
    }
    onExited: if (root.stream) restartTimer.restart()
  }

  Timer {
    id: restartTimer
    interval: 5000
    onTriggered: if (root.stream && root.execCommand !== "") streamer.running = true
  }

  Timer {
    interval: Math.max(1, root.interval) * 1000
    running: root.interval > 0 && !root.stream && root.execCommand !== ""
    repeat: true
    onTriggered: root.refresh()
  }
}
