pragma Singleton

import QtQuick
import Quickshell
import Quickshell.Services.UPower as QsUPower

// Battery (UPower displayDevice) and power profiles (PowerProfiles, which talks to
// power-profiles-daemon). Profiles are named "power-saver", "balanced", "performance".
// Charge limits are not ported.
Singleton {
  id: root

  readonly property var device: QsUPower.UPower.displayDevice
  readonly property bool hasBattery: !!root.device && root.device.isPresent === true
  // 0 to 100. UPower reports a fraction, so scale it.
  readonly property int percentage: root.hasBattery ? Math.round(Number(root.device.percentage) * (Number(root.device.percentage) <= 1 ? 100 : 1)) : 0
  readonly property bool charging: root.hasBattery && root.device.state === QsUPower.UPowerDeviceState.Charging
  readonly property bool fullyCharged: root.hasBattery && root.device.state === QsUPower.UPowerDeviceState.FullyCharged
  readonly property bool onBattery: QsUPower.UPower.onBattery === true
  // Seconds, 0 when unknown.
  readonly property int timeToEmpty: root.hasBattery ? Math.max(0, Math.round(Number(root.device.timeToEmpty) || 0)) : 0
  readonly property int timeToFull: root.hasBattery ? Math.max(0, Math.round(Number(root.device.timeToFull) || 0)) : 0

  readonly property bool hasPerformanceProfile: QsUPower.PowerProfiles.hasPerformanceProfile === true
  readonly property var profiles: root.hasPerformanceProfile
    ? ["power-saver", "balanced", "performance"]
    : ["power-saver", "balanced"]
  readonly property string profile: root.profileName(QsUPower.PowerProfiles.profile)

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

  function setProfile(name) {
    if (root.profiles.indexOf(name) === -1) return
    QsUPower.PowerProfiles.profile = root.profileEnum(name)
  }

  // Steps to the next profile in `profiles`, wrapping around.
  function cycleProfile() {
    var i = root.profiles.indexOf(root.profile)
    root.setProfile(root.profiles[(i + 1) % root.profiles.length])
  }
}
