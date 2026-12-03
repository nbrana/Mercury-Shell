pragma ComponentBehavior: Bound

import QtQuick
import qs.Commons
import qs.Services
import qs.Ui as Ui
import "."
import "../Glyphs.js" as Glyphs

// Bluetooth panel. Port of omarchy/shell/plugins/panels/bluetooth.
//   Hero: adapter glyph, a rotating status line, and the power switch.
//   CONNECTED: Enter or click disconnects. PAIRED: Enter or click connects. AVAILABLE (while
//   scanning): Enter or click pairs, trusts and connects. Rows show in-flight states
//   ("Connecting...", "Pairing...") and the device battery.
//   Forget a remembered device with the x button, right click, Shift+Enter or the x key.
//   Discovery runs only while this panel is open (Bluetooth.requestScan).
//   A headset that finishes connecting becomes the default output (Services/Bluetooth).
PanelPopup {
  id: panel

  panelId: "bluetooth"
  implicitWidth: Ui.UiStyle.space(360)

  property bool scanning: false
  property int phraseIndex: 0
  readonly property var phrases: ["Untangling wires", "Streaming vikings", "Pairing mysteries",
    "Herding headsets", "Taming radios", "Summoning speakers", "Wrangling codecs", "Polishing packets"]

  readonly property string status: {
    if (!Bluetooth.available) return "No adapter"
    if (!Bluetooth.enabled) return "Turned off"
    if (Bluetooth.connectedDevices.length === 1) return Bluetooth.deviceLabel(Bluetooth.connectedDevices[0])
    return panel.phrases[panel.phraseIndex % panel.phrases.length]
  }

  function setScanning(on) {
    if (panel.scanning === on) return
    panel.scanning = on
    Bluetooth.requestScan(on)
  }

  onOpenedChanged: panel.setScanning(panel.opened)
  Component.onDestruction: panel.setScanning(false)

  onTextKey: (text, modifiers) => {
    if (text !== "x" && text !== "X") return
    var item = panel.cursorItem
    if (item && item.btAddress) Bluetooth.forgetDevice(Bluetooth.deviceFor(item.btAddress))
  }

  Timer {
    interval: 2800
    repeat: true
    running: panel.opened && Bluetooth.enabled
    onTriggered: panel.phraseIndex++
  }

  function detailFor(row, section) {
    var pending = Bluetooth.pendingAction(row.address)
    if (pending === "pairing") return "Pairing..."
    if (pending === "connecting") return "Connecting..."
    if (pending === "disconnecting") return "Disconnecting..."
    if (pending === "forgetting") return "Forgetting..."
    if (section === "connected") return "Connected"
    if (section === "known") return "Paired"
    return "Pair"
  }

  Ui.PanelHero {
    width: parent.width
    glyph: !Bluetooth.enabled ? Glyphs.BT_OFF : (Bluetooth.connectedDevices.length > 0 ? Glyphs.BT_CONNECTED : Glyphs.BT_ON)
    iconOpacity: Bluetooth.enabled ? 1 : 0.5
    title: "Bluetooth"
    meta: panel.status
    trailingControl: Component {
      Ui.ToggleSwitch {
        id: powerSwitch
        visible: Bluetooth.available
        checked: Bluetooth.enabled
        panelFocusable: true
        onToggled: Bluetooth.toggle()
        Ui.ToolTip {
          visible: powerSwitch.containsMouse
          text: Bluetooth.enabled ? "Turn Bluetooth off" : "Turn Bluetooth on"
        }
      }
    }
  }

  Text {
    visible: Bluetooth.available && !Bluetooth.enabled
    width: parent.width
    wrapMode: Text.WordWrap
    text: "Turn Bluetooth on to scan."
    color: Theme.muted
    font.family: Theme.fontFamily
    font.pixelSize: Ui.UiStyle.fontSmall
  }

  // --- connected ---
  Ui.Separator {
    visible: Bluetooth.enabled && Bluetooth.connectedRows.length > 0
    width: parent.width
  }

  Ui.SectionHeader {
    visible: Bluetooth.enabled && Bluetooth.connectedRows.length > 0
    text: "CONNECTED"
  }

  Repeater {
    model: Bluetooth.enabled ? Bluetooth.connectedRows : []

    delegate: BluetoothPanelRow {
      required property var modelData
      entry: modelData
      section: "connected"
      detail: panel.detailFor(modelData, "connected")
      width: panel.contentArea.width
    }
  }

  // --- paired ---
  Ui.Separator {
    visible: Bluetooth.enabled && Bluetooth.knownRows.length > 0
    width: parent.width
  }

  Ui.SectionHeader {
    visible: Bluetooth.enabled && Bluetooth.knownRows.length > 0
    text: "PAIRED"
  }

  Repeater {
    model: Bluetooth.enabled ? Bluetooth.knownRows : []

    delegate: BluetoothPanelRow {
      required property var modelData
      entry: modelData
      section: "known"
      detail: panel.detailFor(modelData, "known")
      width: panel.contentArea.width
    }
  }

  // --- available ---
  Ui.Separator {
    visible: Bluetooth.enabled
    width: parent.width
  }

  Item {
    visible: Bluetooth.enabled
    width: parent.width
    implicitHeight: availableHeader.implicitHeight

    Ui.SectionHeader {
      id: availableHeader
      anchors.left: parent.left
      text: "AVAILABLE"
    }

    Text {
      anchors.right: parent.right
      anchors.verticalCenter: availableHeader.verticalCenter
      visible: Bluetooth.discovering
      text: "Scanning..."
      color: Theme.muted
      font.family: Theme.fontFamily
      font.pixelSize: Ui.UiStyle.fontSmall
    }
  }

  Text {
    visible: Bluetooth.enabled && Bluetooth.discoveredRows.length === 0
    width: parent.width
    wrapMode: Text.WordWrap
    text: "Put a device in pairing mode and it will show up here."
    color: Theme.muted
    font.family: Theme.fontFamily
    font.pixelSize: Ui.UiStyle.fontSmall
  }

  Repeater {
    model: Bluetooth.enabled ? Bluetooth.discoveredRows : []

    delegate: BluetoothPanelRow {
      required property var modelData
      entry: modelData
      section: "discovered"
      detail: panel.detailFor(modelData, "discovered")
      width: panel.contentArea.width
    }
  }
}
