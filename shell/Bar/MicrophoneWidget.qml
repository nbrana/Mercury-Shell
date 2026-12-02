import QtQuick
import qs.Services
import qs.Commons
import "panels"
import "Glyphs.js" as Glyphs

// Microphone chip. Left click opens the microphone panel, right click mutes the input.
StatusButton {
  id: root

  panelId: "microphone"
  glyph: Audio.hasSource && !Audio.sourceMuted ? Glyphs.MIC_ON : Glyphs.MIC_OFF
  glyphColor: Audio.hasSource && !Audio.sourceMuted ? Theme.foreground : Theme.muted

  onSecondaryClicked: Audio.toggleSourceMute()

  MicrophonePanel {
    bar: root.bar
    anchorItem: root
  }
}
