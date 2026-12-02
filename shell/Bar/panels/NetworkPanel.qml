pragma ComponentBehavior: Bound

import QtQuick
import qs.Commons
import qs.Services
import "../Glyphs.js" as Glyphs

// Network panel: Wi-Fi switch, wired and Wi-Fi networks. Click a network to join it;
// a secured network that is not saved asks for its password first. Right click
// forgets a saved network. Wi-Fi scanning runs only while the panel is open. DNS,
// band, QR and speed test from Omarchy's panel are not ported.
PanelPopup {
  id: panel

  // The network waiting for a password, or null.
  property var pending: null

  panelId: "network"
  title: "Network"

  onVisibleChanged: {
    Network.setScanning(panel.visible)
    if (!panel.visible) panel.pending = null
  }

  ItemRow {
    width: parent.width
    glyph: Network.wifiEnabled ? Glyphs.WIFI[4] : Glyphs.WIFI_OFF
    text: "Wi-Fi"
    trailing: Network.wifiAvailable ? (Network.wifiEnabled ? "On" : "Off") : "No adapter"
    selected: Network.wifiEnabled
    onActivated: Network.toggleWifi()
  }

  ItemRow {
    visible: Network.wiredConnected
    width: parent.width
    glyph: Glyphs.ETHERNET
    text: "Wired"
    detail: "Connected"
    selected: true
    onActivated: Network.disconnectWired()
  }

  Repeater {
    model: Network.networks

    delegate: ItemRow {
      required property var modelData

      width: parent.width
      glyph: modelData.secured && !modelData.known ? Glyphs.WIFI_LOCKED : Glyphs.wifi(modelData.signal)
      text: modelData.name
      detail: modelData.connected ? "Connected" : (modelData.known ? "Saved" : (modelData.secured ? "Secured" : "Open"))
      trailing: modelData.signal + "%"
      selected: modelData.connected
      onActivated: {
        if (modelData.connected) Network.disconnect(modelData)
        else if (modelData.known || !modelData.secured) Network.connectTo(modelData)
        else panel.pending = modelData
      }
      onSecondaryActivated: {
        if (modelData.known) Network.forget(modelData)
      }
    }
  }

  // Password entry for a secured network that is not saved yet.
  Column {
    visible: panel.pending !== null
    width: parent.width
    spacing: 6

    Text {
      width: parent.width
      text: panel.pending ? "Password for " + panel.pending.name : ""
      color: Theme.muted
      elide: Text.ElideRight
      font.family: Theme.fontFamily
      font.pixelSize: Theme.fontSize - 1
    }

    Rectangle {
      width: parent.width
      height: 28
      radius: 4
      color: Theme.surface

      TextInput {
        id: psk
        anchors.fill: parent
        anchors.margins: 6
        echoMode: TextInput.Password
        color: Theme.foreground
        font.family: Theme.fontFamily
        font.pixelSize: Theme.fontSize
        clip: true
        onAccepted: {
          if (panel.pending) Network.connectWithPsk(panel.pending, text)
          text = ""
          panel.pending = null
        }
        Keys.onEscapePressed: {
          text = ""
          panel.pending = null
        }
      }
    }

    Text {
      visible: psk.text === ""
      text: "Press Enter to connect, Escape to cancel"
      color: Theme.muted
      font.family: Theme.fontFamily
      font.pixelSize: Theme.fontSize - 2
    }
  }

  onPendingChanged: if (pending) psk.forceActiveFocus()
}
