pragma ComponentBehavior: Bound

import QtQuick
import qs.Commons
import qs.Services
import "../Glyphs.js" as Glyphs

// Power panel: battery level, charge state and time left, and the power profile
// (click to choose). Charge limits from Omarchy's panel are not ported.
// Port of omarchy/shell/plugins/panels/power.
PanelPopup {
  id: panel

  panelId: "power"
  title: "Power"

  function profileLabel(name) {
    if (name === "power-saver") return "Power saver"
    if (name === "performance") return "Performance"
    return "Balanced"
  }

  // "2h 05m", or "" when unknown.
  function duration(seconds) {
    if (!seconds) return ""
    var m = Math.round(seconds / 60)
    return Math.floor(m / 60) + "h " + String(m % 60).padStart(2, "0") + "m"
  }

  ItemRow {
    visible: Power.hasBattery
    width: parent.width
    glyph: Glyphs.battery(Power.percentage, Power.charging, Power.fullyCharged)
    text: Power.percentage + "%"
    detail: Power.fullyCharged ? "Fully charged" : (Power.charging ? "Charging" : "On battery")
    trailing: Power.charging ? panel.duration(Power.timeToFull) : panel.duration(Power.timeToEmpty)
    selected: Power.charging
  }

  Text {
    text: "Power profile"
    color: Theme.muted
    font.family: Theme.fontFamily
    font.pixelSize: Theme.fontSize - 1
  }

  Repeater {
    model: Power.profiles

    delegate: ItemRow {
      required property var modelData

      width: parent.width
      glyph: Glyphs.PROFILE[modelData] || ""
      text: panel.profileLabel(modelData)
      selected: Power.profile === modelData
      onActivated: Power.setProfile(modelData)
    }
  }
}
