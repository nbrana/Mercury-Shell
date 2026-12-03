// Tailscale chip, lit while the tailnet is up. Left click opens the panel, right click
// connects or disconnects. Hidden until tailscale is installed (Omarchy shows it only
// once the service is installed).

import QtQuick
import qs.Services
import qs.Commons
import "Glyphs.js" as Glyphs

StatusButton {
  id: root

  panelId: "tailscale"
  panelSource: "panels/TailscalePanel.qml"
  shown: Tailscale.installed !== false
  glyph: Glyphs.VPN
  glyphColor: Tailscale.running ? Theme.success : Theme.muted
  tooltipText: Tailscale.running ? "Tailscale: " + (Tailscale.selfName || "connected") : "Tailscale: off"

  onSecondaryClicked: Tailscale.toggle()
}
