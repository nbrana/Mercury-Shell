import QtQuick
import qs.Services
import qs.Commons
import "panels"
import "Glyphs.js" as Glyphs

// Output volume chip. Left click opens the audio panel, right click mutes, and the
// wheel steps the volume by 5%.
StatusButton {
  id: root

  panelId: "audio"
  glyph: Glyphs.volume(Audio.hasSink, Audio.volume, Audio.muted, Audio.headphones)
  glyphColor: Audio.muted ? Theme.muted : Theme.foreground

  onSecondaryClicked: Audio.toggleMute()
  onScrolled: (delta) => Audio.setVolume(Audio.volume + delta * 0.05)

  AudioPanel {
    bar: root.bar
    anchorItem: root
  }
}
