// Microphone chip (Omarchy's microphone widget). Left click mutes the input, middle
// click opens the microphone panel (the audio panel when this bar has no microphone
// panel), and the wheel steps the input volume by 5%. The chip is tinted while an
// app is recording from the microphone. Hidden when there is no input device.

import QtQuick
import qs.Services
import qs.Commons
import "Glyphs.js" as Glyphs

StatusButton {
  id: root

  panelId: "microphone"
  panelSource: "panels/MicrophonePanel.qml"
  leftOpensPanel: false
  shown: Audio.hasSource

  // Capture streams (apps recording), skipping the shell's own level meters.
  readonly property bool inUse: {
    if (!Audio.hasSource || Audio.sourceMuted) return false
    var nodes = Audio.nodes
    for (let i = 0; i < nodes.length; i++) {
      let n = nodes[i]
      if (!n || !n.isStream || n.isSink) continue
      let props = n.properties || {}
      if (String(props["media.class"] || "").indexOf("Stream/Input") !== 0) continue
      let app = String(props["application.process.binary"] || props["application.name"] || "").toLowerCase()
      if (app === "quickshell" || app === "qs") continue
      return true
    }
    return false
  }

  glyph: !Audio.sourceMuted ? Glyphs.MIC_ON : Glyphs.MIC_OFF
  glyphColor: Audio.sourceMuted ? Theme.muted : (root.inUse ? Theme.accent : Theme.foreground)
  highlighted: root.inUse
  tooltipText: Audio.sourceMuted ? "Microphone muted"
    : (root.inUse ? "Microphone in use" : "Microphone live") + " (" + Math.round(Audio.sourceVolume * 100) + "%)"

  onPrimaryClicked: Audio.toggleSourceMute()
  onMiddleClicked: {
    if (root.panel) {
      root.togglePanel()
      return
    }
    if (root.bar && root.bar.barRoot) {
      // No microphone panel: the audio panel on this bar.
      if (root.bar.activePanel === "audio") root.bar.activePanel = ""
      else root.bar.activePanel = "audio"
    }
  }
  onScrolled: (delta) => Audio.setSourceVolume(Audio.sourceVolume + delta * 0.05)
}
