import QtQuick
import qs.Services
import qs.Commons
import "panels"
import "Glyphs.js" as Glyphs

// Battery chip with the charge, or the power-profile glyph on a machine without a
// battery. Left click opens the power panel, right click steps to the next profile.
StatusButton {
  id: root

  panelId: "power"
  glyph: Power.hasBattery
    ? Glyphs.battery(Power.percentage, Power.charging, Power.fullyCharged)
    : (Glyphs.PROFILE[Power.profile] || "")
  text: Power.hasBattery ? Power.percentage + "%" : ""
  glyphColor: Power.hasBattery && !Power.charging && Power.percentage <= 15 ? Theme.urgent : Theme.foreground

  onSecondaryClicked: Power.cycleProfile()

  PowerPanel {
    bar: root.bar
    anchorItem: root
  }
}
