import QtQuick
import qs.Services
import "panels"
import "Glyphs.js" as Glyphs

// CPU and memory chip, from Sysmon. Left click opens the system panel.
StatusButton {
  id: root

  panelId: "monitor"
  text: Glyphs.CPU + " " + Sysmon.cpu + "%   " + Glyphs.RAM + " " + Sysmon.memory + "%"

  MonitorPanel {
    bar: root.bar
    anchorItem: root
  }
}
