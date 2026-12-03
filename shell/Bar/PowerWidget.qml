// Battery chip (Omarchy's power widget), or the power-profile glyph on a machine with
// no battery. Left click opens the power panel. Right click toggles the battery
// percentage beside the glyph (widget setting `showPercentage`, saved on the bar entry
// with bar.setWidgetSetting). The glyph turns urgent at Battery.lowThreshold while
// discharging. Vertical bars put the percentage under the glyph.

import QtQuick
import qs.Services
import qs.Commons
import "Glyphs.js" as Glyphs

StatusButton {
  id: root

  readonly property bool showPercentage: !!root.settings && root.settings.showPercentage === true

  panelId: "power"
  panelSource: "panels/PowerPanel.qml"
  glyph: Battery.present
    ? Glyphs.battery(Battery.level, Battery.charging, Battery.fullyCharged)
    : (Glyphs.PROFILE[Power.profile] || "")
  text: Battery.present && root.showPercentage ? Battery.level + "%" : ""
  verticalText: Battery.present && root.showPercentage ? String(Battery.level) : ""
  glyphColor: Battery.present && !Battery.charging && Battery.level <= Battery.lowThreshold ? Theme.urgent : Theme.foreground
  tooltipText: {
    if (!Battery.present) return "Power profile: " + Power.profile
    var t = Battery.level + "%"
    if (Battery.fullyCharged) return t + ", full"
    if (Battery.charging && Battery.timeToFull > 0) return t + ", " + root.duration(Battery.timeToFull) + " to full"
    if (!Battery.charging && Battery.timeToEmpty > 0) return t + ", " + root.duration(Battery.timeToEmpty) + " left"
    return t + (Battery.charging ? ", charging" : "")
  }

  function duration(seconds) {
    var h = Math.floor(seconds / 3600)
    var m = Math.round((seconds % 3600) / 60)
    return h > 0 ? h + "h " + m + "m" : m + "m"
  }

  onSecondaryClicked: {
    if (!Battery.present || !root.bar || typeof root.bar.setWidgetSetting !== "function") return
    root.bar.setWidgetSetting("power", "showPercentage", !root.showPercentage)
  }
}
