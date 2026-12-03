pragma ComponentBehavior: Bound

import QtQuick
import qs.Commons
import qs.Services
import qs.Ui as Ui
import "."

// One device in the bluetooth panel: glyph, name, state line, battery, and a forget button
// for remembered devices. Enter or click connects, disconnects or pairs depending on the
// section; right click or Shift+Enter forgets. Busy (dimmed) while an action is in flight.
// API: entry (a Bluetooth.*Rows row), section ("connected" | "known" | "discovered"),
//   btAddress (read-only; the panel's x key reads it), plus ItemRow's.
ItemRow {
  id: row

  required property var entry
  property string section: ""
  readonly property string btAddress: row.entry ? String(row.entry.address) : ""
  readonly property var device: Bluetooth.deviceFor(row.btAddress)
  readonly property bool remembered: row.section !== "discovered"

  glyph: Bluetooth.deviceGlyph(row.device)
  text: row.entry ? row.entry.name : ""
  selected: row.section === "connected"
  busy: Bluetooth.pendingAction(row.btAddress) !== ""
  trailing: row.entry && row.entry.batteryAvailable ? Math.round(row.entry.battery * 100) + "%" : ""
  trailingControl: row.remembered && !row.busy ? forgetButton : null

  onActivated: {
    var d = row.device
    if (!d) return
    if (d.connected) Bluetooth.disconnectDevice(d)
    else Bluetooth.connectDevice(d)
  }
  onSecondaryActivated: if (row.remembered) Bluetooth.forgetDevice(row.device)

  Component {
    id: forgetButton

    Row {
      spacing: Ui.UiStyle.gapSm

      Text {
        visible: row.trailing !== ""
        anchors.verticalCenter: parent.verticalCenter
        text: row.trailing
        color: Theme.muted
        font.family: Theme.fontFamily
        font.pixelSize: Ui.UiStyle.fontBody - 1
      }

      Ui.PanelActionButton {
        iconText: "󰅙"
        tooltipText: "Forget"
        hoverColor: Theme.urgent
        onClicked: Bluetooth.forgetDevice(row.device)
      }
    }
  }
}
