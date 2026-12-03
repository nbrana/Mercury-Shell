pragma Singleton

import QtQuick
import Quickshell
import Quickshell.Io
import Quickshell.Services.UPower
import qs.Commons

// Battery state, warnings, charge limit and usage history (UPower displayDevice). Ported
// from Omarchy's battery service. Power.qml keeps the power profiles. Owned by B.
//   present, level (0-100), charging, discharging, fullyCharged, onBattery
//   timeToEmpty, timeToFull (seconds, 0 when unknown), rate (W, positive), energy,
//   energyCapacity (Wh), health (0-100, -1 when unknown), healthSupported, pendingCharge,
//   holding (the charge limit is holding the level while plugged in)
//   Low-battery notification (notify-send) at 10% and a critical one at 5%, each once per
//   discharge cycle (re-armed once the battery charges or rises above the level).
//   chargeLimit: "on" | "off" | "mixed" | "unsupported" | "" (unknown) via bin/mercury-power-battery
//   chargeEndThreshold (%, 0 unknown), chargeLimitBusy, chargeLimitError ("" when fine)
//   setChargeLimit(on), refreshChargeLimit()
//   topUpOnce (bool), topUp(), cancelTopUp(): lift the limit for one full charge. The limit comes back
//       when the battery is full or power is unplugged (after 2 s, so PD renegotiation
//       blips do not end the charge). Flag file: ~/.local/state/mercury/battery/top-up-once
//   usage: hourly tallies for the last 24 h, saved in ~/.local/state/mercury/battery/usage.json
//       as { "<hour epoch s>": { screen, plugged, used, level } } (seconds screen on,
//       seconds plugged in, % used, last %).
//   history: the same as a sorted list [{ at, screen, plugged, used, level }]
//   setScreenOn(bool): the display scripts report the screen going off and on
// IPC target "battery": status (JSON), refreshChargeLimit, screen <on|off>.
Singleton {
  id: root

  readonly property int lowThreshold: Config.get("battery.lowThreshold", 10)
  readonly property int criticalThreshold: Config.get("battery.criticalThreshold", 5)

  readonly property var device: UPower.displayDevice
  readonly property bool present: !!root.device && root.device.isPresent === true
  readonly property int level: root.present ? Math.round(Number(root.device.percentage) * (Number(root.device.percentage) <= 1 ? 100 : 1)) : 0
  readonly property bool charging: root.present && root.device.state === UPowerDeviceState.Charging
  readonly property bool discharging: root.present && root.device.state === UPowerDeviceState.Discharging
  readonly property bool fullyCharged: root.present && root.device.state === UPowerDeviceState.FullyCharged
  readonly property bool onBattery: UPower.onBattery === true
  readonly property int timeToEmpty: root.present ? Math.max(0, Math.round(Number(root.device.timeToEmpty) || 0)) : 0
  readonly property int timeToFull: root.present ? Math.max(0, Math.round(Number(root.device.timeToFull) || 0)) : 0
  readonly property real rate: root.present ? Math.abs(Number(root.device.changeRate) || 0) : 0
  readonly property real energy: root.present ? Number(root.device.energy) || 0 : 0
  readonly property real energyCapacity: root.present ? Number(root.device.energyCapacity) || 0 : 0
  readonly property bool pendingCharge: root.present && root.device.state === UPowerDeviceState.PendingCharge
  // The charge limit is holding the level (plugged in, below full, not charging). Ported from
  // Omarchy's chargeThresholdActive; the rate only counts once it was measured on AC (90 s).
  readonly property bool holding: {
    if (!root.present || root.onBattery || root.discharging) return false
    if (root.pendingCharge) return true
    if (root.fullyCharged && root.level < 99) return true
    if (!root.charging || root.level >= 99 || !root.rateFresh || root.topUpOnce || root.chargeLimit === "off") return false
    return root.rate <= 0.2 || root.timeToFull >= 8 * 3600
  }
  property bool rateFresh: true
  readonly property bool healthSupported: root.present && root.device.healthSupported === true
  readonly property int health: root.healthSupported ? Math.round(Number(root.device.healthPercentage) || 0) : -1

  readonly property string stateDir: {
    var state = Quickshell.env("XDG_STATE_HOME")
    if (!state) state = Quickshell.env("HOME") + "/.local/state"
    return state + "/mercury/battery"
  }
  readonly property string topUpPath: root.stateDir + "/top-up-once"
  readonly property string batteryTool: Quickshell.shellDir + "/../bin/mercury-power-battery"

  property bool dirReady: false
  property string chargeLimit: ""
  // The charge stops here while the limit is on (%), 0 when unknown.
  property int chargeEndThreshold: 0
  property bool chargeLimitBusy: false
  property string chargeLimitError: ""
  property bool topUpOnce: false
  property bool lastOnBattery: UPower.onBattery === true

  property var usage: ({})
  property var usageHeld: null
  property bool screenOn: true
  readonly property var history: {
    var out = []
    for (var key in root.usage) {
      var h = root.usage[key]
      out.push({ at: Number(key), screen: h.screen || 0, plugged: h.plugged || 0, used: h.used || 0, level: h.level })
    }
    out.sort(function(a, b) { return a.at - b.at })
    return out
  }

  PersistentProperties {
    id: persisted
    reloadableId: "mercury-battery"
    property bool notifiedLow: false
    property bool notifiedCritical: false
  }

  // --- warnings --------------------------------------------------------------

  function checkBattery() {
    if (!root.present) return
    var lvl = root.level
    // Charging (or back above a level) re-arms that warning for the next discharge.
    if (!root.discharging || lvl > root.lowThreshold) persisted.notifiedLow = false
    if (!root.discharging || lvl > root.criticalThreshold) persisted.notifiedCritical = false
    if (!root.discharging) return

    if (lvl <= root.criticalThreshold && !persisted.notifiedCritical) {
      persisted.notifiedCritical = true
      persisted.notifiedLow = true
      root.notify("critical", "Battery critically low", "Battery at " + lvl + "%. Plug in now or save your work.")
    } else if (lvl <= root.lowThreshold && !persisted.notifiedLow) {
      persisted.notifiedLow = true
      root.notify("normal", "Battery low", "Battery at " + lvl + "%. Plug in soon.")
    }
  }

  function notify(urgency, title, body) {
    if (!Util.has("notify-send")) {
      console.warn("Battery:", title, "(notify-send is missing; install libnotify)")
      return
    }
    Util.run(["notify-send", "-u", urgency, "-a", "Mercury", "-i", "battery-caution",
      "-t", urgency === "critical" ? "0" : "30000", title, body])
  }

  // --- charge limit ------------------------------------------------------------

  function refreshChargeLimit() {
    Util.capture([root.batteryTool, "status"], function(out, code) {
      var m = /Charge limit:\s*(\S+)/.exec(String(out))
      root.chargeLimit = code === 0 && m ? m[1] : "unsupported"
      var end = /End threshold:\s*(\d+)/.exec(String(out))
      root.chargeEndThreshold = end ? Number(end[1]) : 0
    })
    Util.capture(["test", "-e", root.topUpPath], function(out, code) {
      root.topUpOnce = code === 0
      root.checkTopUpRearm()
    })
  }

  function setChargeLimit(on) {
    root.chargeLimitBusy = true
    root.chargeLimitError = ""
    Util.capture([root.batteryTool, on ? "on" : "off"], function(out, code) {
      root.chargeLimitBusy = false
      if (code !== 0) root.chargeLimitError = "Could not update the charge limit"
      if (on) root.clearTopUp()
      root.refreshChargeLimit()
    })
  }

  // Charge to 100% once: lift the limit and leave a flag so it comes back afterwards.
  function topUp() {
    if (root.chargeLimit !== "on" && root.chargeLimit !== "mixed") return
    root.topUpOnce = true
    root.chargeLimitBusy = true
    root.chargeLimitError = ""
    Util.run(["sh", "-c", "mkdir -p -- \"$1\" && : > \"$2\"", "sh", root.stateDir, root.topUpPath])
    Util.capture([root.batteryTool, "off"], function(out, code) {
      root.chargeLimitBusy = false
      if (code !== 0) {
        root.chargeLimitError = "Could not lift the charge limit"
        root.clearTopUp()
      }
      root.refreshChargeLimit()
    })
  }

  // Ends a top-up early: the limit comes back now.
  function cancelTopUp() {
    if (!root.topUpOnce) return
    root.setChargeLimit(true)
  }

  function clearTopUp() {
    root.topUpOnce = false
    Util.run(["rm", "-f", "--", root.topUpPath])
  }

  function rearmChargeLimit() {
    if (!root.topUpOnce) return
    root.setChargeLimit(true)
  }

  function checkTopUpRearm() {
    if (!root.topUpOnce || !root.present || root.onBattery) return
    if (root.fullyCharged || root.level >= 100) root.rearmChargeLimit()
  }

  Timer {
    id: topUpRearmDebounce
    interval: 2000
    onTriggered: if (root.topUpOnce && root.onBattery) root.rearmChargeLimit()
  }

  // --- usage history -----------------------------------------------------------

  FileView {
    id: usageFile
    path: root.dirReady ? root.stateDir + "/usage.json" : ""
    blockLoading: true
    atomicWrites: true
    printErrors: false
  }

  function parseUsage(text) {
    try {
      var parsed = JSON.parse(text)
      return parsed && typeof parsed === "object" && !Array.isArray(parsed) ? parsed : {}
    } catch (e) {
      return {}
    }
  }

  // Ported from Omarchy's BatteryModel.recordUsage. `held` is what has been true since the
  // last record, `now` what is true at this one: { at, plugged, screenOn, level }. Records
  // further apart than maxGap span a suspend: the screen was off for it, and it was on
  // external power only if it was at both ends.
  function tally(hours, held, now, maxGap) {
    var current = now.at - now.at % 3600
    var oldest = current - 23 * 3600
    var next = {}
    for (var key in hours) {
      if (Number(key) >= oldest && Number(key) <= current) next[key] = hours[key]
    }
    var slept = held && now.at - held.at > maxGap
    var plugged = held && held.plugged && (!slept || now.plugged)
    var screenOn = held && held.screenOn && !slept
    if (plugged || screenOn) {
      var end
      for (var t = Math.max(held.at, oldest); t < now.at; t = end) {
        var start = t - t % 3600
        end = Math.min(start + 3600, now.at)
        var hour = next[start] || { screen: 0, plugged: 0 }
        next[start] = {
          screen: hour.screen + (screenOn ? end - t : 0),
          plugged: hour.plugged + (plugged ? end - t : 0),
          used: hour.used,
          level: hour.level
        }
      }
    }
    var last = next[current] || { screen: 0, plugged: 0 }
    next[current] = {
      screen: last.screen,
      plugged: last.plugged,
      used: (last.used || 0) + (held && held.at >= oldest ? Math.max(0, held.level - now.level) : 0),
      level: now.level
    }
    return next
  }

  function recordUsage(save) {
    if (!root.present || !root.dirReady) return
    var lvl = Math.round(Number(root.device.percentage) * (Number(root.device.percentage) <= 1 ? 1000 : 10)) / 10
    if (!root.usageHeld) root.usage = root.parseUsage(usageFile.text())
    var now = { at: Math.floor(Date.now() / 1000), plugged: !root.onBattery, screenOn: root.screenOn, level: lvl }
    var newHour = !root.usageHeld || Math.floor(now.at / 3600) !== Math.floor(root.usageHeld.at / 3600)
    root.usage = root.tally(root.usage, root.usageHeld, now, 90)
    root.usageHeld = now
    if (save || newHour) usageFile.setText(JSON.stringify(root.usage) + "\n")
  }

  function setScreenOn(on) {
    if (root.screenOn === on) return
    root.screenOn = on
    root.recordUsage(true)
  }

  // --- wiring ----------------------------------------------------------------

  Timer {
    interval: 30000
    running: root.dirReady
    repeat: true
    triggeredOnStart: true
    onTriggered: {
      root.checkBattery()
      root.recordUsage(false)
    }
  }

  Timer {
    id: rateSettle
    interval: 90000
    onTriggered: root.rateFresh = true
  }

  Connections {
    target: UPower
    function onOnBatteryChanged() {
      root.rateFresh = UPower.onBattery === true
      if (root.rateFresh) rateSettle.stop()
      else rateSettle.restart()
      var was = root.lastOnBattery
      root.lastOnBattery = UPower.onBattery === true
      root.recordUsage(true)
      root.checkBattery()
      if (root.topUpOnce) {
        if (!was && root.lastOnBattery) topUpRearmDebounce.restart()
        else if (!root.lastOnBattery) {
          topUpRearmDebounce.stop()
          root.checkTopUpRearm()
        }
      }
    }
  }

  Connections {
    target: root.device
    function onStateChanged() {
      root.checkBattery()
      root.checkTopUpRearm()
    }
    function onPercentageChanged() {
      root.checkBattery()
      root.checkTopUpRearm()
      root.recordUsage(false)
    }
  }

  Component.onCompleted: {
    Util.capture(["mkdir", "-p", "--", root.stateDir], function() {
      root.dirReady = true
      root.refreshChargeLimit()
    })
  }

  Component.onDestruction: root.recordUsage(true)

  IpcHandler {
    target: "battery"

    function status(): string {
      return JSON.stringify({
        present: root.present,
        level: root.level,
        charging: root.charging,
        onBattery: root.onBattery,
        timeToEmpty: root.timeToEmpty,
        timeToFull: root.timeToFull,
        rate: root.rate,
        health: root.health,
        chargeLimit: root.chargeLimit,
        topUpOnce: root.topUpOnce
      })
    }

    function refreshChargeLimit(): void {
      root.refreshChargeLimit()
    }

    function screen(state: string): void {
      root.setScreenOn(state !== "off")
    }
  }
}
