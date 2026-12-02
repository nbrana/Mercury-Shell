pragma ComponentBehavior: Bound

import QtQuick
import qs.Commons
import qs.Services
import "../Glyphs.js" as Glyphs

// Tailscale panel: connect or disconnect, this machine's address, and the peers.
// Click an address to copy it. Exit nodes and account switching are not ported.
// Port of omarchy/shell/plugins/panels/tailscale (status and peers).
PanelPopup {
  id: panel

  panelId: "tailscale"
  title: "Tailscale"

  ItemRow {
    width: parent.width
    glyph: Glyphs.VPN
    text: Tailscale.running ? "Connected" : "Disconnected"
    detail: Tailscale.statusText
    trailing: Tailscale.busy ? "..." : ""
    selected: Tailscale.running
    onActivated: Tailscale.toggle()
  }

  ItemRow {
    visible: Tailscale.selfIp !== ""
    width: parent.width
    text: Tailscale.selfName || "This device"
    detail: Tailscale.selfIp
    trailing: "copy"
    onActivated: Tailscale.copyText(Tailscale.selfIp)
  }

  Text {
    visible: Tailscale.peers.length > 0
    text: "Devices"
    color: Theme.muted
    font.family: Theme.fontFamily
    font.pixelSize: Theme.fontSize - 1
  }

  Repeater {
    model: Tailscale.peers

    delegate: ItemRow {
      required property var modelData

      width: parent.width
      text: modelData.name
      detail: modelData.ip
      trailing: modelData.online ? "" : "offline"
      onActivated: Tailscale.copyText(modelData.ip)
    }
  }

  Text {
    visible: Tailscale.lastError !== ""
    width: parent.width
    wrapMode: Text.WordWrap
    text: Tailscale.lastError
    color: Theme.urgent
    font.family: Theme.fontFamily
    font.pixelSize: Theme.fontSize - 1
  }
}
