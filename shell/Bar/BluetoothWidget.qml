import QtQuick
import qs.Services
import qs.Commons
import "panels"
import "Glyphs.js" as Glyphs

// Bluetooth chip. Left click opens the panel, right click switches the adapter.
StatusButton {
  id: root

  panelId: "bluetooth"
  glyph: !Bluetooth.enabled ? Glyphs.BT_OFF : (Bluetooth.connectedDevices.length > 0 ? Glyphs.BT_CONNECTED : Glyphs.BT_ON)
  glyphColor: Bluetooth.enabled ? Theme.foreground : Theme.muted

  onSecondaryClicked: Bluetooth.toggle()

  BluetoothPanel {
    bar: root.bar
    anchorItem: root
  }
}
