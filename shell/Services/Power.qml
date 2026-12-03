pragma Singleton

import QtQuick
import Quickshell
import Quickshell.Io
import Quickshell.Services.UPower as QsUPower
import qs.Commons

// Power profiles (power-profiles-daemon through Quickshell's PowerProfiles), remembered per
// power source by bin/mercury-power-profile: picking a profile on AC saves it for AC, on
// battery for battery, and plugging in or unplugging switches to the one saved for the new
// source. Profile names are "power-saver", "balanced", "performance".
//   profiles, profile, hasPerformanceProfile, available (power-profiles-daemon is running),
//   setProfile(name), cycleProfile(), busy.
//   showPercentage (Config "power.showPercentage"), togglePercentage(): the battery chip's
//   percentage label, toggled by a right click on the chip.
//   Battery properties forwarded from Battery (one source of truth): hasBattery, percentage,
//   charging, fullyCharged, onBattery, timeToEmpty, timeToFull.
// IPC target "power": status (JSON), setProfile <name>, cycleProfile, togglePercentage.
Singleton {
  id: root

  readonly property string profileTool: Quickshell.shellDir + "/../bin/mercury-power-profile"

  readonly property bool hasBattery: Battery.present
  readonly property int percentage: Battery.level
  readonly property bool charging: Battery.charging
  readonly property bool fullyCharged: Battery.fullyCharged
  readonly property bool onBattery: Battery.onBattery
  readonly property int timeToEmpty: Battery.timeToEmpty
  readonly property int timeToFull: Battery.timeToFull

  readonly property bool available: Util.has("powerprofilesctl")
  readonly property bool hasPerformanceProfile: QsUPower.PowerProfiles.hasPerformanceProfile === true
  readonly property var profiles: root.hasPerformanceProfile
    ? ["power-saver", "balanced", "performance"]
    : ["power-saver", "balanced"]
  readonly property string daemonProfile: root.profileName(QsUPower.PowerProfiles.profile)
  // Shows the pick at once; the daemon's value wins when the script is done.
  property string pendingProfile: ""
  readonly property string profile: root.pendingProfile !== "" ? root.pendingProfile : root.daemonProfile
  property bool busy: false

  readonly property bool showPercentage: Config.get("power.showPercentage", false) === true

  function profileName(p) {
    if (p === QsUPower.PowerProfile.PowerSaver) return "power-saver"
    if (p === QsUPower.PowerProfile.Performance) return "performance"
    return "balanced"
  }

  function profileEnum(name) {
    if (name === "power-saver") return QsUPower.PowerProfile.PowerSaver
    if (name === "performance") return QsUPower.PowerProfile.Performance
    return QsUPower.PowerProfile.Balanced
  }

  function profileLabel(name) {
    if (name === "power-saver") return "Power saver"
    if (name === "performance") return "Performance"
    return "Balanced"
  }

  // Sets the profile and remembers it for the current power source.
  function setProfile(name) {
    if (root.profiles.indexOf(name) === -1) return
    root.pendingProfile = name
    root.busy = true
    Util.capture([root.profileTool, "set", root.onBattery ? "battery" : "ac", name], function(out, code) {
      root.busy = false
      root.pendingProfile = ""
      // Without the script (or the daemon refusing it), set it directly for this session.
      if (code !== 0) QsUPower.PowerProfiles.profile = root.profileEnum(name)
    })
  }

  // Steps to the next profile in `profiles`, wrapping around.
  function cycleProfile() {
    var i = root.profiles.indexOf(root.profile)
    root.setProfile(root.profiles[(i + 1) % root.profiles.length])
  }

  function togglePercentage() {
    Config.set("power.showPercentage", !root.showPercentage)
  }

  // The saved profile follows the power source. Debounced: a USB-C PD renegotiation can flap.
  Timer {
    id: applyTimer
    interval: 1500
    onTriggered: if (root.available) Util.run([root.profileTool, "apply"])
  }

  Connections {
    target: QsUPower.UPower
    function onOnBatteryChanged() { applyTimer.restart() }
  }

  IpcHandler {
    target: "power"

    function status(): string {
      return JSON.stringify({
        profile: root.profile,
        profiles: root.profiles,
        onBattery: root.onBattery,
        showPercentage: root.showPercentage
      })
    }

    function setProfile(name: string): void {
      root.setProfile(name)
    }

    function cycleProfile(): void {
      root.cycleProfile()
    }

    function togglePercentage(): void {
      root.togglePercentage()
    }
  }
}
