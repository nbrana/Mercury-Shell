pragma ComponentBehavior: Bound

import QtQuick
import Quickshell
import Quickshell.Io
import Quickshell.Wayland
import qs.Commons
import qs.Services
import qs.Services as S
import qs.Ui

// Idle handling, ported from omarchy/shell/plugins/services/idle. Every timeout counts
// from the moment the session goes idle (not from each other); 0 turns that step off.
//   idle.screensaver   (150 s)  screensaver on every monitor
//   idle.lock          (300 s)  lock the session (through the `lock` IPC target)
//   idle.displaysOff   (330 s)  power the monitors off (mercury-lock-displays off), which
//                               also dims the keyboard backlight; input wakes them
//   idle.screensaverStyle      "clock" (default: a clock drawn by the shell) or "tte" (a
//                               terminal text-effect screensaver, mercury-screensaver-launch;
//                               needs foot and tte, else the clock is used)
// Any input ends the cycle and puts things back. Nothing runs while:
//   - StayAwake is on (the coffee cup; `idle disable` turns it on),
//   - an app holds an org.freedesktop.ScreenSaver inhibit (browsers playing video), served
//     by bin/mercury-screensaver-inhibit, which this starts as a child process,
//   - an app holds a Wayland idle inhibitor (IdleMonitor respects those).
// The flag `screensaver-off` (Services Toggles) skips the idle screensaver only.
// The flag `long-run` (bin/mercury-long-run) skips the lock step only: the screensaver and
// displays-off still run, so the screen goes dark but the session stays unlocked.
// IPC target `idle`:
//   status                  JSON: enabled, stayAwake, appInhibitors, timeouts, cycle state
//   enable | disable        idle on (StayAwake off) or off (StayAwake on); return the state
//   toggle                  flip it; returns "enabled" or "disabled"
//   screensaver             show the screensaver now, even when the idle one is off;
//                           any input closes it
//   stopScreensaver         close it
Scope {
  id: root

  readonly property int screensaverSeconds: root.seconds(Config.get("idle.screensaver", 150), 150)
  readonly property bool longRun: S.Toggles.isOn("long-run")
  readonly property int lockSeconds: root.longRun ? 0 : root.seconds(Config.get("idle.lock", 300), 300)
  readonly property int displaysOffSeconds: root.seconds(Config.get("idle.displaysOff", 330), 330)
  readonly property string screensaverStyle: String(Config.get("idle.screensaverStyle", "clock")) === "tte" ? "tte" : "clock"
  // The style that actually runs: tte falls back to the clock without its commands.
  readonly property string effectiveStyle: root.screensaverStyle === "tte" && Util.has("tte") && Util.has("foot") ? "tte" : "clock"
  readonly property bool screensaverAllowed: root.screensaverSeconds > 0 && !S.Toggles.isOn("screensaver-off")
  readonly property bool anyStep: root.screensaverAllowed || root.lockSeconds > 0 || root.displaysOffSeconds > 0
  readonly property int firstSeconds: root.firstTimeout([root.screensaverAllowed ? root.screensaverSeconds : 0, root.lockSeconds, root.displaysOffSeconds])

  // Apps holding org.freedesktop.ScreenSaver inhibits: [{ app, reason }].
  property var appInhibitors: []
  readonly property bool appInhibited: root.appInhibitors.length > 0
  readonly property bool enabled: StayAwake.active !== true && !root.appInhibited
  readonly property bool armed: root.enabled && root.anyStep && root.firstSeconds > 0

  property bool idled: false
  property bool screensaverShown: false
  // Shown by `idle screensaver` rather than by idling; any input ends it.
  property bool forced: false
  property bool displaysOff: false
  property string lastEvent: "starting"

  function seconds(value, fallback) {
    if (value === null || value === undefined || value === "") return fallback
    var n = Number(value)
    if (!isFinite(n) || n < 0) return fallback
    return Math.floor(n)
  }

  // The earliest enabled timeout, or 0 when every step is off.
  function firstTimeout(list) {
    var best = 0
    for (let i = 0; i < list.length; i++) {
      if (list[i] > 0 && (best === 0 || list[i] < best)) best = list[i]
    }
    return best
  }

  function delayAfterFirst(timeout) {
    if (timeout <= 0) return -1
    return Math.max(0, timeout - root.firstSeconds)
  }

  function note(event) {
    root.lastEvent = event
  }

  // Sets each step's deadline once per cycle, so a settings change mid-cycle does not
  // restart a pending timer.
  function startCycle() {
    if (root.idled) return
    root.idled = true
    root.note("idle")
    root.arm(screensaverTimer, root.screensaverAllowed ? root.delayAfterFirst(root.screensaverSeconds) : -1, root.showScreensaver)
    root.arm(lockTimer, root.delayAfterFirst(root.lockSeconds), root.lockNow)
    root.arm(displaysTimer, root.delayAfterFirst(root.displaysOffSeconds), root.powerOffDisplays)
  }

  function arm(timer, delay, action) {
    if (delay < 0) return
    if (delay === 0) {
      action()
      return
    }
    timer.interval = delay * 1000
    timer.restart()
  }

  function endCycle(reason) {
    screensaverTimer.stop()
    lockTimer.stop()
    displaysTimer.stop()
    graceTimer.stop()
    var wasIdle = root.idled
    root.idled = false
    root.hideScreensaver()
    if (root.displaysOff) root.powerOnDisplays()
    if (wasIdle) root.note("active: " + (reason || "input"))
  }

  // Input while idle. Showing the screensaver can make the compositor report input, so
  // during the grace period it is ignored; graceTimer checks again when it ends.
  function onActivity() {
    if (root.screensaverShown && graceTimer.running) return
    if (root.idled) root.endCycle("input")
  }

  function showScreensaver() {
    if (root.screensaverShown) return
    // Behind the lock screen nobody would see it, and a terminal would only take focus.
    Util.capture(["qs", "-c", "mercury", "ipc", "call", "lock", "isLocked"], function(out) {
      if (String(out).trim() === "true") return
      if (!root.idled && !root.forced) return
      root.screensaverShown = true
      graceTimer.restart()
      if (root.effectiveStyle === "tte") Util.run([root.launcher, "start"])
      root.note("screensaver: " + root.effectiveStyle)
    })
  }

  function hideScreensaver() {
    root.forced = false
    if (!root.screensaverShown) return
    root.screensaverShown = false
    Util.run([root.launcher, "stop"])
  }

  function forceScreensaver() {
    root.forced = true
    forcedArm.restart()
    root.showScreensaver()
  }

  readonly property string launcher: Quickshell.shellDir + "/../bin/mercury-screensaver-launch"
  readonly property string displaysTool: Quickshell.shellDir + "/../bin/mercury-lock-displays"

  function lockNow() {
    lockTimer.stop()
    // Long-run mode turned on mid-cycle: the lock was already armed.
    if (root.longRun) return
    root.hideScreensaver()
    root.note("lock")
    // IPC into this shell, so Idle needs no reference to the Lock object.
    Util.run(["qs", "-c", "mercury", "ipc", "call", "lock", "lock"])
  }

  function powerOffDisplays() {
    displaysTimer.stop()
    root.displaysOff = true
    root.note("displays-off")
    Util.run([root.displaysTool, "off"])
  }

  function powerOnDisplays() {
    root.displaysOff = false
    Util.run([root.displaysTool, "on"])
  }

  function setIdleEnabled(on) {
    StayAwake.setActive(!on)
    if (!on) root.endCycle("disabled")
    return on ? "enabled" : "disabled"
  }

  function applyInhibitors(line) {
    var parsed
    try {
      parsed = JSON.parse(line)
    } catch (e) {
      return
    }
    if (!parsed || !Array.isArray(parsed.inhibitors)) return
    root.appInhibitors = parsed.inhibitors
  }

  function statusJson() {
    return JSON.stringify({
      enabled: root.enabled,
      stayAwake: StayAwake.active === true,
      appInhibitors: root.appInhibitors,
      inhibitService: inhibitService.running,
      idle: monitor.isIdle,
      inCycle: root.idled,
      screensaverShown: root.screensaverShown,
      screensaverStyle: root.screensaverStyle,
      effectiveStyle: root.effectiveStyle,
      screensaverOff: S.Toggles.isOn("screensaver-off"),
      longRun: root.longRun,
      displaysOff: root.displaysOff,
      screensaver: root.screensaverSeconds,
      lock: root.lockSeconds,
      displaysOffAfter: root.displaysOffSeconds,
      lastEvent: root.lastEvent
    })
  }

  onAppInhibitedChanged: if (root.appInhibited) root.endCycle("app inhibit")
  onArmedChanged: if (!root.armed) root.endCycle("disarmed")

  // Idle is reported by the compositor through ext-idle-notify. It respects Wayland idle
  // inhibitors from apps.
  IdleMonitor {
    id: monitor

    enabled: root.armed
    timeout: Math.max(1, root.firstSeconds)
    respectInhibitors: true

    onIsIdleChanged: {
      if (monitor.isIdle) root.startCycle()
      else root.onActivity()
    }
  }

  // A screensaver asked for by hand has no idle cycle to end it: this notices the first
  // input after it has been quiet for a moment.
  IdleMonitor {
    id: forcedMonitor

    enabled: root.forced && root.screensaverShown && !forcedArm.running
    timeout: 1
    respectInhibitors: false

    onIsIdleChanged: if (!forcedMonitor.isIdle && root.forced) root.hideScreensaver()
  }

  Timer {
    id: forcedArm
    interval: 1500
  }

  Timer {
    id: screensaverTimer
    onTriggered: if (root.idled) root.showScreensaver()
  }

  Timer {
    id: lockTimer
    onTriggered: if (root.idled) root.lockNow()
  }

  Timer {
    id: displaysTimer
    onTriggered: if (root.idled) root.powerOffDisplays()
  }

  // After the screensaver appears, input that was only the compositor reacting is
  // ignored. If the user really is back when the grace ends, the cycle ends here.
  Timer {
    id: graceTimer
    interval: 3000
    onTriggered: if (root.idled && !monitor.isIdle) root.endCycle("input")
  }

  // org.freedesktop.ScreenSaver. The helper exits when this pipe closes, so it cannot
  // outlive the shell. Exit 78 (no session bus) and 3 (an older helper's python-gobject missing) are final.
  Process {
    id: inhibitService
    command: ["python3", Quickshell.shellDir + "/../bin/mercury-screensaver-inhibit"]
    stdinEnabled: true
    running: true
    stdout: SplitParser {
      onRead: (line) => root.applyInhibitors(line)
    }
    onExited: (exitCode) => {
      root.appInhibitors = []
      if (exitCode === 78 || exitCode === 3) console.warn("mercury idle: screensaver inhibit service unavailable (exit " + exitCode + ")")
      else inhibitRestart.restart()
    }
  }

  Timer {
    id: inhibitRestart
    interval: 5000
    onTriggered: inhibitService.running = true
  }

  WallClock {
    id: clock
  }

  // The clock screensaver. It takes the keyboard so the key that wakes the machine does
  // not reach the app underneath; a key, a click or a real pointer move closes it.
  Variants {
    model: Quickshell.screens

    PanelWindow {
      id: shade

      required property var modelData

      screen: shade.modelData
      visible: root.screensaverShown && root.effectiveStyle === "clock"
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
      WlrLayershell.keyboardFocus: shade.visible ? WlrKeyboardFocus.OnDemand : WlrKeyboardFocus.None

      onVisibleChanged: if (shade.visible) gate.reset()

      PointerMoveGate {
        id: gate
        threshold: 12
      }

      Item {
        anchors.fill: parent
        focus: true
        Keys.onPressed: (event) => {
          event.accepted = true
          if (!graceTimer.running || root.forced) root.endCycle("key")
          root.hideScreensaver()
        }
      }

      MouseArea {
        anchors.fill: parent
        hoverEnabled: true
        cursorShape: Qt.BlankCursor
        onPositionChanged: (mouse) => {
          if (gate.moved(shade.contentItem, Qt.point(mouse.x, mouse.y)) && !graceTimer.running && !forcedArm.running) {
            root.endCycle("pointer")
            root.hideScreensaver()
          }
        }
        onClicked: {
          root.endCycle("click")
          root.hideScreensaver()
        }
      }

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

  IpcHandler {
    target: "idle"

    function status(): string {
      return root.statusJson()
    }

    function enable(): string {
      return root.setIdleEnabled(true)
    }

    function disable(): string {
      return root.setIdleEnabled(false)
    }

    function toggle(): string {
      return root.setIdleEnabled(StayAwake.active === true)
    }

    function screensaver(): string {
      root.forceScreensaver()
      return "ok"
    }

    function stopScreensaver(): string {
      root.endCycle("ipc")
      root.hideScreensaver()
      return "ok"
    }
  }
}
