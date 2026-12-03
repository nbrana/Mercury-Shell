// Bluetooth chip (Omarchy's bluetooth widget). Left click opens the panel, right click
// switches the adapter on or off. Hidden when the machine has no adapter.

import QtQuick
import qs.Services
import qs.Commons
import "Glyphs.js" as Glyphs

StatusButton {
  id: root

  panelId: "bluetooth"
  panelSource: "panels/BluetoothPanel.qml"
  shown: Bluetooth.available !== false
  glyph: !Bluetooth.enabled ? Glyphs.BT_OFF : (Bluetooth.connectedDevices.length > 0 ? Glyphs.BT_CONNECTED : Glyphs.BT_ON)
  glyphColor: Bluetooth.enabled ? Theme.foreground : Theme.muted
  tooltipText: !Bluetooth.enabled ? "Bluetooth off"
    : Bluetooth.connectedDevices.length > 0
      ? Bluetooth.connectedDevices.map(function(d) { return Bluetooth.deviceLabel(d) }).join(", ")
      : "Bluetooth on"

  onSecondaryClicked: Bluetooth.toggle()
}
