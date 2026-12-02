pragma ComponentBehavior: Bound

import QtQuick
import qs.Commons
import qs.Services

// System panel: CPU and memory use, from /proc via Sysmon. The bars are read-only.
PanelPopup {
  id: panel

  panelId: "monitor"
  title: "System"

  function gib(bytes) {
    return (bytes / 1073741824).toFixed(1) + " GiB"
  }

  Slider {
    width: parent.width
    label: "CPU"
    value: Sysmon.cpu / 100
  }

  Slider {
    width: parent.width
    label: "Memory"
    value: Sysmon.memory / 100
  }

  Text {
    width: parent.width
    text: Sysmon.ready ? panel.gib(Sysmon.memUsed) + " of " + panel.gib(Sysmon.memTotal) + " in use" : "Reading /proc..."
    color: Theme.muted
    font.family: Theme.fontFamily
    font.pixelSize: Theme.fontSize - 1
  }
}
