// Shure MV7+ chip (Omarchy's MV7+ widget). Shown only while the microphone is attached,
// read from PipeWire's live node graph as Omarchy does: no timer and no subprocess while it
// is unplugged (it used to scan /sys/bus/usb with sh every 5 seconds, per bar). Left click
// opens the MV7+ panel (id "mv7plus", panels/Mv7plusPanel.qml, built by the panels-system
// area). The glyph follows the panel's `micMuted` when the panel has it.

import QtQuick
import Quickshell.Services.Pipewire
import qs.Commons
import "Glyphs.js" as Glyphs

StatusButton {
  id: root

  // PipeWire names the MV7+'s nodes after the USB device (alsa_input.usb-Shure_Inc_Shure_MV7_...).
  readonly property var pwNodes: Pipewire.nodes ? Pipewire.nodes.values : []
  readonly property bool attached: {
    for (let i = 0; i < root.pwNodes.length; i++) {
      const n = root.pwNodes[i]
      if (!n || !n.name) continue
      const lower = String(n.name).toLowerCase()
      if (lower.indexOf("shure_mv7") >= 0 || lower.indexOf("mv7+") >= 0) return true
    }
    return false
  }

  panelId: "mv7plus"
  panelSource: root.attached ? "panels/Mv7plusPanel.qml" : ""
  // Needs the loaded panel: without it a click would do nothing, so the chip stays hidden.
  shown: root.attached && !!root.panel && root.panel.available !== false
  glyph: root.panel && root.panel.micMuted === true ? Glyphs.MV7_MUTED : Glyphs.MV7_LIVE
  glyphColor: root.panel && root.panel.micMuted === true ? Theme.muted : Theme.foreground
  tooltipText: root.panel && root.panel.micMuted === true ? "Shure MV7+ (muted)" : "Shure MV7+"
}
