import QtQuick
import qs.Services
import qs.Commons
import "panels"
import "Glyphs.js" as Glyphs

// Tailscale chip, lit while the tailnet is up. Left click opens the panel, right
// click connects or disconnects.
StatusButton {
  id: root

  panelId: "tailscale"
  glyph: Glyphs.VPN
  glyphColor: Tailscale.running ? Theme.success : Theme.muted

  onSecondaryClicked: Tailscale.toggle()

  TailscalePanel {
    bar: root.bar
    anchorItem: root
  }
}
