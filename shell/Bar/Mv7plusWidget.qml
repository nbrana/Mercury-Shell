// Shure MV7+ chip (Omarchy's MV7+ widget). Shown only while a USB device 14ed:1019 is
// attached, read from /sys/bus/usb/devices every 5 seconds (no lsusb needed). Left click
// opens the MV7+ panel (id "mv7plus", panels/Mv7plusPanel.qml, built by the panels-system
// area). The glyph follows the panel's `micMuted` when the panel has it.

import QtQuick
import qs.Commons
import "Glyphs.js" as Glyphs

StatusButton {
  id: root

  property bool attached: false

  function probe() {
    Util.capture(["sh", "-c",
      "for d in /sys/bus/usb/devices/*; do [ -r \"$d/idVendor\" ] || continue; "
      + "[ \"$(cat \"$d/idVendor\")\" = 14ed ] && [ \"$(cat \"$d/idProduct\")\" = 1019 ] && exit 0; done; exit 1"],
      function(out, code) { root.attached = code === 0 })
  }

  panelId: "mv7plus"
  panelSource: root.attached ? "panels/Mv7plusPanel.qml" : ""
  // Needs the loaded panel: without it a click would do nothing, so the chip stays hidden.
  shown: root.attached && !!root.panel && root.panel.available !== false
  glyph: root.panel && root.panel.micMuted === true ? Glyphs.MV7_MUTED : Glyphs.MV7_LIVE
  glyphColor: root.panel && root.panel.micMuted === true ? Theme.muted : Theme.foreground
  tooltipText: root.panel && root.panel.micMuted === true ? "Shure MV7+ (muted)" : "Shure MV7+"

  Timer {
    interval: 5000
    running: true
    repeat: true
    triggeredOnStart: true
    onTriggered: root.probe()
  }
}
