import QtQuick
import qs.Services
import qs.Commons
import "panels"
import "Glyphs.js" as Glyphs

// Network chip: Ethernet, Wi-Fi strength, or off. Left click opens the panel, right
// click switches Wi-Fi.
StatusButton {
  id: root

  panelId: "network"
  glyph: Network.kind === "wired" ? Glyphs.ETHERNET
    : (Network.kind === "wifi" ? Glyphs.wifi(Network.strength) : Glyphs.WIFI_OFF)
  glyphColor: Network.connectivity === "limited" || Network.connectivity === "portal" ? Theme.warning
    : (Network.connected ? Theme.foreground : Theme.muted)

  onSecondaryClicked: Network.toggleWifi()

  NetworkPanel {
    bar: root.bar
    anchorItem: root
  }
}
