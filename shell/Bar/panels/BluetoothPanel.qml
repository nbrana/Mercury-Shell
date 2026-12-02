pragma ComponentBehavior: Bound

import QtQuick
import qs.Commons
import qs.Services
import "../Glyphs.js" as Glyphs

// Bluetooth panel: power switch and the device list. Click a device to connect or
// disconnect it (pair it first when it is new); right click forgets it. Discovery
// runs only while the panel is open. Port of omarchy/shell/plugins/panels/bluetooth.
PanelPopup {
  id: panel

  panelId: "bluetooth"
  title: "Bluetooth"

  onVisibleChanged: Bluetooth.setDiscovering(panel.visible)

  ItemRow {
    width: parent.width
    glyph: Bluetooth.enabled ? Glyphs.BT_ON : Glyphs.BT_OFF
    text: Bluetooth.enabled ? "Bluetooth on" : "Bluetooth off"
    detail: Bluetooth.available ? "" : "No adapter found"
    selected: Bluetooth.enabled
    onActivated: Bluetooth.toggle()
  }

  Text {
    visible: Bluetooth.enabled && Bluetooth.devices.length === 0
    width: parent.width
    wrapMode: Text.WordWrap
    text: "No devices yet. Put a device in pairing mode and wait."
    color: Theme.muted
    font.family: Theme.fontFamily
    font.pixelSize: Theme.fontSize - 1
  }

  Repeater {
    model: Bluetooth.enabled ? Bluetooth.devices : []

    delegate: ItemRow {
      required property var modelData

      width: parent.width
      glyph: modelData.connected ? Glyphs.BT_CONNECTED : Glyphs.BT_ON
      text: Bluetooth.deviceLabel(modelData)
      detail: modelData.connected ? "Connected" : ((modelData.paired || modelData.bonded) ? "Paired" : "Not paired")
      trailing: modelData.batteryAvailable ? Math.round(modelData.battery * 100) + "%" : ""
      selected: modelData.connected === true
      onActivated: {
        if (modelData.connected) Bluetooth.disconnectDevice(modelData)
        else if (modelData.paired || modelData.bonded) Bluetooth.connectDevice(modelData)
        else Bluetooth.pairDevice(modelData)
      }
      onSecondaryActivated: Bluetooth.forgetDevice(modelData)
    }
  }
}
