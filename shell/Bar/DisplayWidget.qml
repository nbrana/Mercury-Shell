// Display chip (Omarchy's display widget): one glyph, or a two-screen glyph with more
// than one monitor. Left click opens the display panel (id "display",
// panels/DisplayPanel.qml, built by the panels-system area). The wheel steps the
// backlight through the OSD (`osd brightness up|down`, brightnessctl), one step per notch;
// without brightnessctl the wheel does nothing.

import QtQuick
import Quickshell
import qs.Commons
import "Glyphs.js" as Glyphs

StatusButton {
  id: root

  panelId: "display"
  panelSource: "panels/DisplayPanel.qml"
  glyph: Quickshell.screens.length > 1 ? Glyphs.MONITORS : Glyphs.MONITOR
  tooltipText: Util.has("brightnessctl") ? "Display (scroll: brightness)" : "Display"

  onScrolled: (delta) => {
    if (!Util.has("brightnessctl")) return
    var n = Math.min(Math.abs(delta), 10)
    for (let i = 0; i < n; i++)
      Util.run(["qs", "-c", "mercury", "ipc", "call", "osd", "brightness", delta > 0 ? "up" : "down"])
  }
}
