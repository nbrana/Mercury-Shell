pragma ComponentBehavior: Bound

import QtQuick
import qs.Commons
import qs.Services
import qs.Ui as Ui
import "."
import "../Glyphs.js" as Glyphs
import "PowerPanelModel.js" as Model

// Power panel. Port of omarchy/shell/plugins/panels/power.
//   Hero: battery glyph, a status line (charging/discharging phrases, "Holding at 80%",
//   "Fully charged") and the level. A progress bar marks the charge limit stop.
//   Stats: capacity, health, time left / to full (or the limit), rate.
//   BATTERY HISTORY: the last 24 h from Services/Battery (level per hour, dimmed where only
//   interpolated, over a strip for time on AC); hover an hour for its change. Screen-on time
//   and battery used.
//   BATTERY SAVER (when UPower supports a threshold): the charge limit switch and "Top up to
//   100% once" (bin/mercury-power-battery; the limit returns when full or unplugged).
//   POWER PROFILE: pick one; it is remembered for the current power source
//   (bin/mercury-power-profile).
// Without a battery only the profile picker shows.
PanelPopup {
  id: panel

  panelId: "power"
  implicitWidth: Ui.UiStyle.space(380)

  property var usage: Model.usageChart(null, 0)
  property int phraseIndex: 0

  readonly property real fraction: Battery.level / 100
  readonly property bool flowing: Battery.present && !Battery.holding && !Battery.fullyCharged
  readonly property var phrases: !panel.flowing ? [] : (Battery.charging ? Model.CHARGING_PHRASES : (Battery.discharging ? Model.DISCHARGING_PHRASES : []))
  readonly property bool limitSupported: Battery.chargeLimit !== "" && Battery.chargeLimit !== "unsupported"
  readonly property bool limitOn: Battery.chargeLimit === "on" || Battery.chargeLimit === "mixed" || Battery.topUpOnce

  readonly property string status: {
    if (!Battery.present) return "No battery"
    if (Battery.holding) return Battery.chargeEndThreshold > 0 ? "Holding at " + Battery.chargeEndThreshold + "%" : "Holding"
    if (Battery.fullyCharged || (!Battery.onBattery && Battery.level >= 100)) return "Fully charged"
    if (panel.phrases.length > 0) return panel.phrases[panel.phraseIndex % panel.phrases.length]
    return Battery.onBattery ? "On battery" : "Charging"
  }

  function refresh() {
    panel.usage = Model.usageChart(Battery.usage, Math.floor(Date.now() / 1000))
    Battery.refreshChargeLimit()
  }

  onOpenedChanged: if (panel.opened) panel.refresh()

  Timer {
    interval: 5000
    repeat: true
    running: panel.opened
    onTriggered: panel.refresh()
  }

  Timer {
    interval: 2800
    repeat: true
    running: panel.opened && panel.phrases.length > 0
    onTriggered: panel.phraseIndex++
  }

  // ---------- hero ----------
  Ui.PanelHero {
    visible: Battery.present
    width: parent.width
    glyph: Battery.holding ? Glyphs.battery(Battery.level, false, false) : Glyphs.battery(Battery.level, !Battery.onBattery, Battery.fullyCharged)
    title: "Battery"
    meta: panel.status
    trailingControl: Component {
      Text {
        text: Battery.level + "%"
        color: Theme.foreground
        font.family: Theme.fontFamily
        font.pixelSize: Ui.UiStyle.fontDisplay
        font.bold: true
      }
    }
  }

  // ---------- level bar with the limit tick ----------
  Item {
    visible: Battery.present
    width: parent.width
    implicitHeight: Ui.UiStyle.space(12)

    Rectangle {
      id: track
      anchors.left: parent.left
      anchors.right: parent.right
      anchors.verticalCenter: parent.verticalCenter
      height: Ui.UiStyle.space(8)
      radius: height / 2
      color: Util.alpha(Theme.foreground, 0.12)
    }

    Rectangle {
      anchors.left: track.left
      anchors.verticalCenter: track.verticalCenter
      height: track.height
      radius: track.radius
      width: Math.max(track.height, track.width * panel.fraction)
      color: Battery.level <= Battery.lowThreshold && Battery.onBattery ? Theme.urgent : Theme.foreground

      Behavior on width {
        NumberAnimation { duration: Ui.UiStyle.duration(320); easing.type: Easing.OutCubic }
      }

      // A slow pulse while energy flows in.
      SequentialAnimation on opacity {
        running: Battery.charging && panel.flowing && panel.opened && !Ui.UiStyle.reduceMotion
        loops: Animation.Infinite
        alwaysRunToEnd: true
        NumberAnimation { from: 1.0; to: 0.55; duration: 950; easing.type: Easing.InOutSine }
        NumberAnimation { from: 0.55; to: 1.0; duration: 950; easing.type: Easing.InOutSine }
      }
    }

    Rectangle {
      visible: Battery.chargeEndThreshold > 0 && Battery.chargeEndThreshold < 100 && Battery.chargeLimit === "on"
      width: 2
      height: track.height + Ui.UiStyle.space(4)
      radius: 1
      x: Math.round(track.width * Battery.chargeEndThreshold / 100) - 1
      anchors.verticalCenter: track.verticalCenter
      color: Theme.foreground
      opacity: 0.65
    }
  }

  // ---------- stats ----------
  Grid {
    visible: Battery.present
    width: parent.width
    columns: 2
    columnSpacing: Ui.UiStyle.space(20)
    rowSpacing: Ui.UiStyle.space(6)

    PowerPanelStat {
      width: (parent.width - parent.columnSpacing) / 2
      label: "Battery size"
      value: Battery.energyCapacity > 0 ? Battery.energyCapacity.toFixed(1) + " Wh" : "-"
    }
    PowerPanelStat {
      width: (parent.width - parent.columnSpacing) / 2
      label: Battery.holding ? "Charge limit" : (Battery.onBattery ? "Time left" : "Time to full")
      value: Battery.holding
        ? (Battery.chargeEndThreshold > 0 ? Battery.chargeEndThreshold + "%" : "-")
        : (Model.duration(Battery.onBattery ? Battery.timeToEmpty : Battery.timeToFull) || "-")
    }
    PowerPanelStat {
      width: (parent.width - parent.columnSpacing) / 2
      label: "Battery health"
      value: Battery.health >= 0 ? Battery.health + "%" : "-"
    }
    PowerPanelStat {
      width: (parent.width - parent.columnSpacing) / 2
      label: Battery.holding ? "Battery state" : (Battery.onBattery ? "Discharging" : "Charging")
      value: Battery.holding ? "Holding" : (panel.flowing && Battery.rate > 0 ? Battery.rate.toFixed(1) + " W" : "-")
    }
  }

  // ---------- 24 h history ----------
  Ui.Separator {
    visible: Battery.present
    width: parent.width
  }

  Ui.SectionHeader {
    visible: Battery.present
    text: "BATTERY HISTORY"
  }

  Item {
    id: chart
    visible: Battery.present
    width: parent.width
    implicitHeight: chart.levelHeight + Ui.UiStyle.space(3) + chart.stripHeight

    readonly property real slot: chart.width / 24
    readonly property int levelHeight: Ui.UiStyle.space(36)
    readonly property int stripHeight: Ui.UiStyle.space(3)
    readonly property int hoveredIndex: chartMouse.containsMouse ? Math.max(0, Math.min(23, Math.floor(chartMouse.mouseX / chart.slot))) : -1

    Repeater {
      model: panel.usage.columns

      delegate: Item {
        id: hourColumn
        required property var modelData
        required property int index

        x: Math.round(hourColumn.index * chart.slot)
        width: Math.round((hourColumn.index + 1) * chart.slot) - x - 1
        height: chart.implicitHeight

        Rectangle {
          visible: chart.hoveredIndex === hourColumn.index
          x: -1
          y: -Ui.UiStyle.space(2)
          width: parent.width + 2
          height: parent.height + Ui.UiStyle.space(4)
          radius: Ui.UiStyle.space(2)
          color: Util.alpha(Theme.foreground, 0.14)
        }

        Rectangle {
          visible: hourColumn.modelData.level >= 0
          width: parent.width
          height: Math.max(1, Math.round(chart.levelHeight * hourColumn.modelData.level / 100))
          y: chart.levelHeight - height
          radius: 1
          color: Theme.foreground
          opacity: hourColumn.modelData.measured ? 0.9 : 0.3
        }

        Rectangle {
          y: chart.implicitHeight - height
          width: parent.width
          height: chart.stripHeight
          color: Util.alpha(Theme.foreground, 0.12)

          Rectangle {
            width: Math.round(parent.width * hourColumn.modelData.plugged / 3600)
            height: parent.height
            color: Theme.accent
          }
        }
      }
    }

    MouseArea {
      id: chartMouse
      anchors.fill: parent
      hoverEnabled: true
    }

    Ui.ToolTip {
      visible: chart.hoveredIndex >= 0
      delay: 0
      text: chart.hoveredIndex >= 0 ? Model.hourText(panel.usage.columns[chart.hoveredIndex]) : ""
    }
  }

  Row {
    visible: Battery.present
    width: parent.width
    spacing: Ui.UiStyle.space(20)

    PowerPanelStat {
      width: (parent.width - parent.spacing) / 2
      label: "Screen on (24h)"
      value: Model.duration(panel.usage.screen) || "0m"
    }
    PowerPanelStat {
      width: (parent.width - parent.spacing) / 2
      label: "Used (24h)"
      value: Math.round(panel.usage.used) + "%"
    }
  }

  // ---------- battery saver ----------
  Ui.Separator {
    visible: Battery.present && panel.limitSupported
    width: parent.width
  }

  Ui.SectionHeader {
    visible: Battery.present && panel.limitSupported
    text: "BATTERY SAVER"
  }

  PowerPanelSwitchRow {
    visible: Battery.present && panel.limitSupported
    width: parent.width
    text: Battery.chargeEndThreshold > 0 && Battery.chargeEndThreshold < 100 ? "Charge to only " + Battery.chargeEndThreshold + "%" : "Charge limit"
    checked: panel.limitOn
    busy: Battery.chargeLimitBusy
    onToggled: Battery.setChargeLimit(!panel.limitOn)
  }

  PowerPanelSwitchRow {
    visible: Battery.present && panel.limitSupported && panel.limitOn
    width: parent.width
    text: "Top up to 100% once"
    checked: Battery.topUpOnce
    busy: Battery.chargeLimitBusy
    onToggled: {
      if (Battery.topUpOnce) Battery.cancelTopUp()
      else Battery.topUp()
    }
  }

  Text {
    visible: Battery.chargeLimitError !== ""
    width: parent.width
    wrapMode: Text.WordWrap
    text: Battery.chargeLimitError + ". UPower's charge threshold may need polkit permission."
    color: Theme.warning
    font.family: Theme.fontFamily
    font.pixelSize: Ui.UiStyle.fontSmall
  }

  // ---------- profile ----------
  Ui.Separator {
    visible: Battery.present
    width: parent.width
  }

  Ui.SectionHeader {
    text: "POWER PROFILE"
  }

  Ui.ButtonGroup {
    visible: Power.available
    width: parent.width
    options: Power.profiles.map(function(name) {
      return { value: name, label: Power.profileLabel(name), icon: Glyphs.PROFILE[name] || "" }
    })
    value: Power.profile
    onChanged: (v) => Power.setProfile(v)
  }

  Text {
    visible: !Power.available
    width: parent.width
    wrapMode: Text.WordWrap
    text: "Install power-profiles-daemon to switch power profiles."
    color: Theme.muted
    font.family: Theme.fontFamily
    font.pixelSize: Ui.UiStyle.fontSmall
  }

  Text {
    visible: Power.available
    width: parent.width
    wrapMode: Text.WordWrap
    text: "Remembered for " + (Battery.onBattery ? "battery" : "AC power") + "."
    color: Theme.muted
    font.family: Theme.fontFamily
    font.pixelSize: Ui.UiStyle.fontSmall
  }
}
