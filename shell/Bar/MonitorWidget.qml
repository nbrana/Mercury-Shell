// CPU and memory chip (id `sysmon`), from Sysmon. Left click opens the system panel. On
// a vertical bar it shows the CPU glyph with the CPU percentage under it.

import QtQuick
import qs.Services
import "Glyphs.js" as Glyphs

StatusButton {
  id: root

  panelId: "monitor"
  panelSource: "panels/MonitorPanel.qml"
  text: Glyphs.CPU + " " + Sysmon.cpu + "%   " + Glyphs.RAM + " " + Sysmon.memory + "%"
  glyph: root.vertical ? Glyphs.CPU : ""
  verticalText: Sysmon.cpu + "%"
  tooltipText: "CPU " + Sysmon.cpu + "%, memory " + Sysmon.memory + "%"
}
