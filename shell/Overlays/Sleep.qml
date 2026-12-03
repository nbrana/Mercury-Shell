pragma ComponentBehavior: Bound

import QtQuick
import Quickshell
import Quickshell.Io
import qs.Commons
import qs.Ui

// Lock before sleep. logind waits for a "delay" inhibitor before it suspends or hibernates,
// and lid close is one of those sleeps. This keeps such an inhibitor, locks the session
// when logind announces sleep, and drops the inhibitor once the lock is up, so the machine
// sleeps locked (the lock counts as up once the compositor confirms it: Lock.secure). On
// resume it takes the inhibitor again and tells the lock (noteResume), which then keeps the
// displays on for a moment and restarts the fingerprint reader.
//
// logind stops waiting after InhibitDelayMaxSec (5 s by default, 15 s on this machine), so
// the lock must engage within that. lockWaitMs gives up sooner and lets the sleep go ahead.
// If there is no lock to show (for example the PAM service is missing), the sleep also goes
// ahead, and a notification says so. Config: lockscreen.beforeSuspend (false turns it off).
//
// MERCURY_SLEEP_BUS=session watches the session bus instead of the system bus. Tests use it to
// send PrepareForSleep without suspending the machine.
Scope {
  id: root

  // The Lock overlay (shell.qml sets it).
  property var lock: null

  readonly property bool enabled: Config.get("lockscreen.beforeSuspend", true) !== false
  readonly property int lockWaitMs: 10000
  // True from PrepareForSleep(true) until the lock is up or the wait ends.
  property bool sleeping: false

  // Called with true when sleep is about to start, false on resume.
  function onPrepareForSleep(goingToSleep) {
    // Clocks counted down through the sleep: read the time again.
    if (!goingToSleep) WallClockSync.resync()
    if (!root.enabled) return
    if (goingToSleep) {
      root.sleeping = true
      if (root.lock) root.lock.noteSleep()
      const result = root.lock ? root.lock.lock() : "no-lock"
      if (result !== "ok") {
        Util.run(["notify-send", "Mercury Shell", "Sleeping without a lock screen (" + result + ")"])
        root.release()
      } else if (root.lock.secure) {
        root.release()
      } else {
        waitForLock.restart()
      }
    } else {
      root.sleeping = false
      waitForLock.stop()
      inhibitor.running = root.enabled
      if (root.lock && root.lock.locked) root.lock.noteResume()
    }
  }

  // Let logind go ahead with the sleep.
  function release() {
    root.sleeping = false
    waitForLock.stop()
    inhibitor.running = false
  }

  // The lock came up while sleep was waiting for it.
  Connections {
    target: root.lock

    function onSecureChanged() {
      if (root.sleeping && root.lock.secure) root.release()
    }
  }

  Timer {
    id: waitForLock

    interval: root.lockWaitMs
    repeat: false
    onTriggered: root.release()
  }

  // Holds the delay inhibitor. systemd-inhibit keeps it for as long as its command runs, so
  // stopping this process releases it. `sleep infinity` is that command. Both children get
  // setpriv --pdeathsig: when the one above them dies, they die too. Quickshell does not stop
  // a Process's children when the shell exits, so without this a crash or a logout would
  // leave the inhibitor behind and sleep would wait for it.
  Process {
    id: inhibitor

    running: root.enabled
    command: ["setpriv", "--pdeathsig", "TERM", "systemd-inhibit", "--what=sleep", "--mode=delay",
      "--who=Mercury Shell", "--why=Lock the screen before sleep",
      "setpriv", "--pdeathsig", "TERM", "sleep", "infinity"]
  }

  // Watches logind's PrepareForSleep signal. dbus-monitor prints the signal's arguments on
  // the line after its header, as `boolean true` or `boolean false`.
  Process {
    id: watcher

    running: root.enabled
    command: ["setpriv", "--pdeathsig", "TERM", "dbus-monitor",
      Quickshell.env("MERCURY_SLEEP_BUS") === "session" ? "--session" : "--system",
      "type='signal',interface='org.freedesktop.login1.Manager',member='PrepareForSleep'"]

    stdout: SplitParser {
      onRead: (line) => {
        var match = line.match(/^\s+boolean (true|false)\s*$/)
        if (match) root.onPrepareForSleep(match[1] === "true")
      }
    }
  }
}
