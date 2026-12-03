// Network chip (Omarchy's network widget): Ethernet, Wi-Fi strength, or off, tinted
// with the warning colour behind a captive portal or with limited connectivity. Left
// click opens the panel; right and middle do nothing, as in Omarchy.

import QtQuick
import qs.Services
import qs.Commons
import "Glyphs.js" as Glyphs

StatusButton {
  id: root

  panelId: "network"
  panelSource: "panels/NetworkPanel.qml"
  glyph: Network.kind === "wired" ? Glyphs.ETHERNET
    : (Network.kind === "wifi" ? Glyphs.wifi(Network.strength) : Glyphs.WIFI_OFF)
  glyphColor: Network.connectivity === "limited" || Network.connectivity === "portal" ? Theme.warning
    : (Network.connected ? Theme.foreground : Theme.muted)
  tooltipText: Network.connectivity === "portal" ? "Sign-in needed (captive portal)"
    : Network.connectivity === "limited" ? "Limited connectivity"
    : Network.kind === "wired" ? "Wired" + (Network.activeName ? ": " + Network.activeName : "")
    : Network.kind === "wifi" ? Network.activeName + " (" + Network.strength + "%)"
    : "Disconnected"
}
