// Output volume chip (Omarchy's audio widget). Left or middle click opens the audio
// panel, right click mutes, and the wheel steps the volume by 5% through the OSD
// (`osd volume up|down`), so the change shows on screen.

import QtQuick
import qs.Services
import qs.Commons
import "Glyphs.js" as Glyphs

StatusButton {
  id: root

  panelId: "audio"
  panelSource: "panels/AudioPanel.qml"
  middleOpensPanel: true
  glyph: Glyphs.volume(Audio.hasSink, Audio.volume, Audio.muted, Audio.headphones)
  glyphColor: Audio.muted ? Theme.muted : Theme.foreground
  tooltipText: Audio.hasSink
    ? (Audio.sinkName + ": " + (Audio.muted ? "muted" : Math.round(Audio.volume * 100) + "%"))
    : "No output device"

  onSecondaryClicked: Audio.toggleMute()
  onScrolled: (delta) => {
    var n = Math.min(Math.abs(delta), 10)
    for (let i = 0; i < n; i++)
      Util.run(["qs", "-c", "mercury", "ipc", "call", "osd", "volume", delta > 0 ? "up" : "down"])
  }
}
