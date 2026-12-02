pragma ComponentBehavior: Bound

import QtQuick
import Quickshell
import Quickshell.Wayland
import qs.Commons
import qs.Services

// Idle handling. Both timeouts count from the moment the session goes idle. After
// idle.screensaver seconds a clock screensaver shows on every screen. After idle.lock
// seconds the session locks, through the lock IPC target. Any input ends the cycle.
// Nothing runs while StayAwake is active. A timeout of 0 disables that step.
Scope {
  id: root

  readonly property int screensaverSeconds: root.seconds(Config.get("idle.screensaver", 150), 150)
  readonly property int lockSeconds: root.seconds(Config.get("idle.lock", 300), 300)
  // IdleMonitor reports idle at the earlier enabled timeout. The other step waits for the rest.
  readonly property int firstSeconds: root.firstTimeout(root.screensaverSeconds, root.lockSeconds)
  readonly property int screensaverDelay: root.delayAfterFirst(root.screensaverSeconds)
  readonly property int lockDelay: root.delayAfterFirst(root.lockSeconds)
  readonly property bool armed: root.firstSeconds > 0 && !StayAwake.active

  property bool idled: false
  property bool screensaverShown: false

  function seconds(value, fallback) {
    if (value === null || value === undefined || value === "") return fallback
    var n = Number(value)
    if (!isFinite(n) || n < 0) return fallback
    return Math.floor(n)
  }

  function firstTimeout(a, b) {
    if (a > 0 && b > 0) return Math.min(a, b)
    return Math.max(a, b)
  }

  function delayAfterFirst(timeout) {
    if (timeout <= 0) return 0
    return Math.max(0, timeout - root.firstSeconds)
  }

  function startCycle() {
    if (root.idled) return
    root.idled = true

    if (root.screensaverSeconds > 0) {
      if (root.screensaverDelay === 0) {
        root.showScreensaver()
      } else {
        screensaverTimer.interval = root.screensaverDelay * 1000
        screensaverTimer.restart()
      }
    }

    if (root.lockSeconds > 0) {
      if (root.lockDelay === 0) {
        root.lockNow()
      } else {
        lockTimer.interval = root.lockDelay * 1000
        lockTimer.restart()
      }
    }
  }

  function endCycle() {
    screensaverTimer.stop()
    lockTimer.stop()
    graceTimer.stop()
    root.idled = false
    root.screensaverShown = false
  }

  // Input while idle. Showing the screensaver can make the compositor report input,
  // so during the grace period this is ignored. graceTimer checks again when it ends.
  function onActivity() {
    if (root.screensaverShown && graceTimer.running) return
    if (root.idled) root.endCycle()
  }

  function showScreensaver() {
    root.screensaverShown = true
    graceTimer.restart()
  }

  function lockNow() {
    lockTimer.stop()
    root.screensaverShown = false
    // IPC into this shell, so Idle needs no reference to the Lock object.
    Util.run(["qs", "-c", "mercury", "ipc", "call", "lock", "lock"])
  }

  // Idle is reported by the compositor through ext-idle-notify. It respects Wayland idle
  // inhibitors from apps (video players, browsers).
  IdleMonitor {
    id: monitor

    enabled: root.armed
    timeout: Math.max(1, root.firstSeconds)
    respectInhibitors: true

    onIsIdleChanged: {
      if (monitor.isIdle) root.startCycle()
      else root.onActivity()
    }
    onEnabledChanged: if (!monitor.enabled) root.endCycle()
  }

  Timer {
    id: screensaverTimer
    repeat: false
    onTriggered: if (root.idled) root.showScreensaver()
  }

  Timer {
    id: lockTimer
    repeat: false
    onTriggered: if (root.idled) root.lockNow()
  }

  // After the screensaver appears, input that was only the compositor reacting is
  // ignored. If the user really is back when the grace ends, the cycle ends here.
  Timer {
    id: graceTimer
    interval: 3000
    repeat: false
    onTriggered: if (root.idled && !monitor.isIdle) root.endCycle()
  }

  SystemClock {
    id: clock
    precision: SystemClock.Minutes
  }

  Variants {
    model: Quickshell.screens

    PanelWindow {
      id: shade

      required property var modelData

      screen: shade.modelData
      visible: root.screensaverShown
      color: Theme.background
      anchors {
        top: true
        bottom: true
        left: true
        right: true
      }
      exclusionMode: ExclusionMode.Ignore

      WlrLayershell.namespace: "mercury-screensaver"
      WlrLayershell.layer: WlrLayer.Overlay

      Column {
        anchors.centerIn: parent
        spacing: 16

        Text {
          anchors.horizontalCenter: parent.horizontalCenter
          text: Qt.formatDateTime(clock.date, "HH:mm")
          color: Theme.foreground
          font.family: Theme.fontFamily
          font.pixelSize: Theme.fontSize * 10
        }

        Text {
          anchors.horizontalCenter: parent.horizontalCenter
          text: Qt.formatDateTime(clock.date, "dddd, MMMM d")
          color: Theme.muted
          font.family: Theme.fontFamily
          font.pixelSize: Theme.fontSize * 2
        }
      }
    }
  }
}
