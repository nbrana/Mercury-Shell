pragma ComponentBehavior: Bound

import QtQuick
import Quickshell
import Quickshell.Io
import Quickshell.Services.Pam
import Quickshell.Wayland
import qs.Commons
import qs.Services
import qs.Ui
import "LockFingerprint.js" as Fingerprint

// Lock screen: a Wayland session lock with one LockSurface per screen. Port of
// omarchy/shell/plugins/lock (Service.qml), on niri:
//   - Password through PAM service `mercury-lock` (/etc/pam.d/mercury-lock, from
//     pam/mercury-lock). Without that file lock() refuses, so the session is never locked
//     with no way back.
//   - Fingerprint through `mercury-lock-fingerprint`, used only while that file exists,
//     fprintd-list is installed and it lists an enrolled finger. It runs beside the password
//     and retries with backoff; three misses in a row cross the mark out ("unavailable").
//   - Wallpaper: the path in ~/.config/mercury/theme/background, blurred. A video shows a
//     still frame (bin/mercury-background-thumbs, needs ffmpegthumbnailer).
//   - A wrong password shakes the field and counts the failures.
//   - Displays off: after lockscreen.displaysOffAfter seconds (default 5, 0 = never) of no
//     input, bin/mercury-lock-displays off (niri power-off-monitors, keyboard backlight
//     off). Any input wakes them; a resume holds them on for 15 s.
//   - The keyboard layout resets to the first one (niri switch-layout 0) when locking.
//   - Orphan recovery: $XDG_RUNTIME_DIR/mercury/lock-active marks a lock this shell holds.
//     niri keeps a session locked when its locker dies, so a shell that starts and finds
//     the mark (left by a crash, not by another running shell) locks again at once.
// API: locked (requested or held), secure (the compositor confirmed it), lock() -> "ok" |
//   "missing-pam", noteSleep(), noteResume() (Sleep.qml calls these), wake().
// IPC target `lock`: lock, isLocked ("true"/"false"), status (JSON), preview, hidePreview,
//   wake.
Scope {
  id: root

  readonly property string pamService: "mercury-lock"
  readonly property string fingerprintService: "mercury-lock-fingerprint"
  readonly property string userName: Quickshell.env("USER") || Quickshell.env("LOGNAME")
  readonly property string runtimeDir: (Quickshell.env("XDG_RUNTIME_DIR") || "/tmp") + "/mercury"
  readonly property string markerFile: root.runtimeDir + "/lock-active"
  readonly property string pointerFile: Quickshell.env("HOME") + "/.config/mercury/theme/background"
  readonly property string displaysTool: Quickshell.shellDir + "/../bin/mercury-lock-displays"
  readonly property string thumbsTool: Quickshell.shellDir + "/../bin/mercury-background-thumbs"
  readonly property int displaysOffSeconds: {
    var n = Number(Config.get("lockscreen.displaysOffAfter", 5))
    return isFinite(n) && n >= 0 ? Math.floor(n) : 5
  }
  readonly property int resumeHoldMs: 15000

  property bool passwordPamConfigured: false
  property bool fingerprintPamInstalled: false
  property bool fingerprintEnrolled: false
  readonly property bool fingerprintConfigured: root.fingerprintPamInstalled && root.fingerprintEnrolled

  property bool lockRequested: false
  readonly property bool locked: root.lockRequested || sessionLock.locked
  readonly property bool secure: sessionLock.secure
  property bool previewVisible: false

  property string enteredPassword: ""
  property string pendingPassword: ""
  property bool authenticatingPassword: false
  property string failureMessage: ""
  property int failedAttempts: 0

  property bool fingerprintAuthenticating: false
  property bool fingerprintReached: false
  property double fingerprintPromptedAt: 0
  property int fingerprintStreak: 0
  property bool fingerprintPaused: false
  readonly property bool fingerprintUnavailable: root.fingerprintConfigured && Fingerprint.isUnavailable(root.fingerprintStreak)

  property bool displaysOff: false
  property double resumedAt: 0

  property string backgroundPath: ""
  property string posterPath: ""
  readonly property bool videoBackground: /\.(mp4|m4v|mov|webm|mkv|avi)$/i.test(root.backgroundPath)
  readonly property string wallpaperPath: root.videoBackground ? root.posterPath : root.backgroundPath
  readonly property url wallpaperUrl: root.wallpaperPath.charAt(0) === "/"
    ? "file://" + root.wallpaperPath.split("/").map(encodeURIComponent).join("/") : ""

  property bool orphanChecked: false
  property string lastEvent: "init"

  function note(event) {
    root.lastEvent = event
    console.log("mercury lock: " + event)
  }

  function realScreenCount() {
    var n = 0
    var screens = Quickshell.screens || []
    for (let i = 0; i < screens.length; i++) {
      if (screens[i] && screens[i].width > 0 && screens[i].height > 0) n++
    }
    return n
  }

  // ---- locking ----

  function lock() {
    if (!root.passwordPamConfigured) {
      root.note("lock refused: /etc/pam.d/" + root.pamService + " missing")
      return "missing-pam"
    }
    if (root.locked) return "ok"
    root.resetAuth()
    root.lockRequested = true
    root.note("lock requested")
    // Passwords are typed in the first layout, whatever was active before.
    Niri.switchLayout(0)
    Util.run(["bash", "-c", "mkdir -p -m 700 -- \"$1\" && printf '%s\\n' \"$2\" > \"$3\"", "_",
      root.runtimeDir, String(Quickshell.processId), root.markerFile])
    pointer.reload()
    root.probeFingerprint()
    root.requestSessionLock()
    return "ok"
  }

  // ext-session-lock needs an output to put a surface on; wait for one.
  function requestSessionLock() {
    if (!root.lockRequested || sessionLock.locked) return
    if (root.realScreenCount() === 0) {
      pendingLock.start()
      return
    }
    pendingLock.stop()
    sessionLock.locked = true
  }

  function finishUnlock() {
    if (!root.locked) return
    root.lockRequested = false
    pendingLock.stop()
    root.resetAuth()
    sessionLock.locked = false
    Util.run(["rm", "-f", "--", root.markerFile])
    root.note("unlocked")
    root.wake()
  }

  function resetAuth() {
    root.enteredPassword = ""
    root.pendingPassword = ""
    root.failureMessage = ""
    root.failedAttempts = 0
    root.authenticatingPassword = false
    root.fingerprintAuthenticating = false
    root.fingerprintStreak = 0
    root.fingerprintPaused = false
    fingerprintRetry.stop()
    fingerprintReach.stop()
    if (passwordPam.active) passwordPam.abort()
    if (fingerprintPam.active) fingerprintPam.abort()
  }

  // ---- password ----

  function submitPassword(text) {
    var password = String(text || "")
    if (!root.lockRequested || root.authenticatingPassword || password.length === 0) return
    root.wake()
    root.pendingPassword = password
    root.failureMessage = ""
    root.authenticatingPassword = true
    if (!passwordPam.start()) root.passwordFailed()
    else Qt.callLater(root.answerPassword)
  }

  function answerPassword() {
    if (root.authenticatingPassword && passwordPam.active && passwordPam.responseRequired) passwordPam.respond(root.pendingPassword)
  }

  // onCompleted and onError can both fire, so each attempt settles once.
  function passwordFailed() {
    if (!root.authenticatingPassword) return
    root.authenticatingPassword = false
    root.pendingPassword = ""
    if (!root.lockRequested) return
    root.enteredPassword = ""
    root.failedAttempts += 1
    root.failureMessage = root.failedAttempts > 1 ? "Authentication failed (" + root.failedAttempts + ")" : "Authentication failed"
  }

  // ---- fingerprint ----

  function probeFingerprint() {
    if (!fingerprintProbe.running) fingerprintProbe.running = true
  }

  function applyProbe(text) {
    var status = Fingerprint.classifyProbe(text)
    if (status === "unknown") return
    root.fingerprintEnrolled = status === "yes"
    if (!root.fingerprintConfigured) {
      if (fingerprintPam.active) fingerprintPam.abort()
      root.fingerprintAuthenticating = false
      fingerprintRetry.stop()
    } else if (!fingerprintRetry.running) {
      root.startFingerprint()
    }
  }

  function startFingerprint() {
    if (!root.lockRequested || !sessionLock.secure || !root.fingerprintConfigured || root.fingerprintPaused) return
    if (fingerprintPam.active || root.fingerprintAuthenticating) return
    root.fingerprintAuthenticating = true
    root.fingerprintReached = false
    root.fingerprintPromptedAt = 0
    if (!fingerprintPam.start()) {
      root.settleFingerprint(true)
      return
    }
    fingerprintReach.restart()
  }

  function fingerprintPrompted() {
    if (root.fingerprintReached) return
    root.fingerprintReached = true
    root.fingerprintPromptedAt = Date.now()
    fingerprintReach.stop()
  }

  function settleFingerprint(deviceError) {
    if (!root.fingerprintAuthenticating) return
    root.fingerprintAuthenticating = false
    fingerprintReach.stop()
    if (!root.lockRequested || !root.fingerprintConfigured) return
    var fastError = !!deviceError && root.fingerprintReached && Date.now() - root.fingerprintPromptedAt < Fingerprint.FAST_ERROR_MS
    var usable = root.fingerprintReached && !fastError
    if (Date.now() - root.resumedAt < 5000) usable = true
    var before = root.fingerprintStreak
    root.fingerprintStreak = Fingerprint.nextStreak(before, usable)
    if (!Fingerprint.isUnavailable(before) && Fingerprint.isUnavailable(root.fingerprintStreak)) root.note("fingerprint unavailable")
    fingerprintRetry.interval = Fingerprint.retryDelayMs(root.fingerprintStreak)
    if (!root.fingerprintPaused) fingerprintRetry.restart()
  }

  function pauseFingerprint() {
    root.fingerprintPaused = true
    fingerprintRetry.stop()
  }

  function resumeFingerprint() {
    if (!root.fingerprintPaused) return
    root.fingerprintPaused = false
    if (root.lockRequested && root.fingerprintConfigured && !root.fingerprintAuthenticating) {
      fingerprintRetry.interval = Fingerprint.MATCH_RETRY_MS
      fingerprintRetry.restart()
    }
  }

  // ---- displays ----

  function blank() {
    if (!root.lockRequested || root.authenticatingPassword || root.displaysOff || root.displaysOffSeconds <= 0) return
    if (Date.now() - root.resumedAt < root.resumeHoldMs) return
    root.displaysOff = true
    root.pauseFingerprint()
    root.note("displays off")
    Util.run([root.displaysTool, "off"])
  }

  // Input, an unlock or a resume: displays on, fingerprint back, the countdown again.
  function wake() {
    if (root.displaysOff) {
      root.displaysOff = false
      Util.run([root.displaysTool, "on"])
    }
    root.resumeFingerprint()
    if (root.lockRequested && root.displaysOffSeconds > 0) blankTimer.restart()
  }

  function noteSleep() {
    root.note("sleep")
  }

  function noteResume() {
    root.resumedAt = Date.now()
    root.note("resume")
    if (root.fingerprintAuthenticating || fingerprintPam.active) {
      if (fingerprintPam.active) fingerprintPam.abort()
      root.settleFingerprint(false)
    }
    root.fingerprintStreak = 0
    root.wake()
  }

  // ---- background ----

  function loadPointer(text) {
    var next = String(text || "").split("\n")[0].trim()
    if (next === root.backgroundPath) return
    root.backgroundPath = next
    root.posterPath = ""
    if (root.videoBackground) {
      Util.capture([root.thumbsTool, "--size", "1920", next], function(out) {
        var cols = String(out || "").split("\n")[0].split("\t")
        if (cols[0] === root.backgroundPath) root.posterPath = cols[1] || ""
      })
    }
  }

  // ---- orphan recovery ----

  // Exit 0: the mark is ours to take (no shell holds it). 1: no mark, or another live
  // shell holds it. A crash may re-exec in place, so our own pid counts as stale too.
  function checkOrphan() {
    if (root.orphanChecked || !root.passwordPamConfigured) return
    root.orphanChecked = true
    if (root.locked) return
    Util.capture(["bash", "-c",
      "[[ -f $1 ]] || exit 1; pid=$(head -n1 -- \"$1\"); [[ $pid =~ ^[0-9]+$ ]] || exit 0; " +
      "[[ $pid == \"$2\" ]] && exit 0; [[ -d /proc/$pid ]] || exit 0; " +
      "case $(cat /proc/$pid/comm 2>/dev/null) in qs|quickshell|.quickshell-wra*) exit 1 ;; esac; exit 0",
      "_", root.markerFile, String(Quickshell.processId)], function(out, code) {
      if (code !== 0 || root.locked) return
      root.note("recovering a lock left by a shell that died")
      root.lock()
    })
  }

  onPasswordPamConfiguredChanged: if (root.passwordPamConfigured) root.checkOrphan()

  Component.onCompleted: {
    root.probeFingerprint()
    orphanDelay.start()
  }

  // Outputs may still be appearing at start; give them a moment before the check.
  Timer {
    id: orphanDelay
    interval: 1500
    onTriggered: root.checkOrphan()
  }

  Timer {
    id: pendingLock
    interval: 100
    repeat: true
    onTriggered: root.requestSessionLock()
  }

  Timer {
    id: fingerprintRetry
    interval: Fingerprint.MATCH_RETRY_MS
    onTriggered: root.startFingerprint()
  }

  Timer {
    id: fingerprintReach
    interval: Fingerprint.REACH_TIMEOUT_MS
    onTriggered: {
      root.note("fingerprint reader did not answer")
      if (fingerprintPam.active) fingerprintPam.abort()
      root.settleFingerprint(true)
    }
  }

  // Timers stand still through a suspend; a late tick means the machine slept.
  Timer {
    id: sleepWatch
    interval: 1000
    repeat: true
    running: root.lockRequested
    property double lastTick: 0
    onRunningChanged: sleepWatch.lastTick = Date.now()
    onTriggered: {
      var now = Date.now()
      var slept = Fingerprint.spannedSleep(now - sleepWatch.lastTick, sleepWatch.interval)
      sleepWatch.lastTick = now
      if (slept) root.noteResume()
    }
  }

  Timer {
    id: blankTimer
    interval: Math.max(1, root.displaysOffSeconds) * 1000
    onTriggered: root.blank()
  }

  // Bound keys (volume, brightness) never reach the lock surface, so the compositor's idle
  // state is what tells quiet from activity here.
  IdleMonitor {
    enabled: root.lockRequested && root.displaysOffSeconds > 0
    timeout: Math.max(1, root.displaysOffSeconds)
    respectInhibitors: false
    onIsIdleChanged: {
      if (isIdle) {
        if (!blankTimer.running) root.blank()
      } else {
        root.wake()
      }
    }
  }

  onAuthenticatingPasswordChanged: {
    if (!root.lockRequested) return
    if (root.authenticatingPassword) blankTimer.stop()
    else if (root.displaysOffSeconds > 0) blankTimer.restart()
  }

  Connections {
    target: Quickshell
    function onScreensChanged() {
      root.requestSessionLock()
      if (root.lockRequested) root.wake()
    }
  }

  FileView {
    path: "/etc/pam.d/" + root.pamService
    watchChanges: true
    printErrors: false
    onLoaded: root.passwordPamConfigured = true
    onLoadFailed: root.passwordPamConfigured = false
    onFileChanged: reload()
  }

  FileView {
    path: "/etc/pam.d/" + root.fingerprintService
    watchChanges: true
    printErrors: false
    onLoaded: {
      root.fingerprintPamInstalled = true
      root.probeFingerprint()
    }
    onLoadFailed: root.fingerprintPamInstalled = false
    onFileChanged: reload()
  }

  FileView {
    id: pointer
    path: root.pointerFile
    watchChanges: true
    printErrors: false
    onFileChanged: reload()
    onLoaded: root.loadPointer(text())
    onLoadFailed: root.loadPointer("")
  }

  // "no" when fprintd-list is missing; enrolled fingers show as "- #0: ...".
  Process {
    id: fingerprintProbe
    command: ["bash", "-c", "if command -v fprintd-list >/dev/null 2>&1; then LC_ALL=C fprintd-list \"$1\" 2>&1; else echo no; fi", "_", root.userName]
    stdout: StdioCollector {
      id: probeOut
      waitForEnd: true
    }
    onExited: root.applyProbe(probeOut.text)
  }

  PamContext {
    id: passwordPam
    config: root.pamService
    user: root.userName

    onPamMessage: root.answerPassword()
    onResponseRequiredChanged: root.answerPassword()
    onCompleted: function(result) {
      if (!root.authenticatingPassword) return
      if (result === PamResult.Success && root.lockRequested) {
        root.authenticatingPassword = false
        root.pendingPassword = ""
        root.finishUnlock()
      } else {
        root.passwordFailed()
      }
    }
    onError: function(error) { root.passwordFailed() }
  }

  PamContext {
    id: fingerprintPam
    config: root.fingerprintService
    user: root.userName

    onPamMessage: if (!fingerprintPam.messageIsError) root.fingerprintPrompted()
    onCompleted: function(result) {
      if (result === PamResult.Success && root.lockRequested) root.finishUnlock()
      else root.settleFingerprint(result === PamResult.Error)
    }
    onError: function(error) { root.settleFingerprint(true) }
  }

  WlSessionLock {
    id: sessionLock

    locked: false

    onSecureStateChanged: {
      root.note("secure=" + sessionLock.secure)
      if (sessionLock.secure) {
        root.startFingerprint()
        if (root.displaysOffSeconds > 0) blankTimer.restart()
      }
    }

    // The compositor dropped the lock without us (should not happen): clean up.
    onLockStateChanged: {
      if (!sessionLock.locked && root.lockRequested) {
        root.lockRequested = false
        root.resetAuth()
        Util.run(["rm", "-f", "--", root.markerFile])
        root.wake()
      }
    }

    WlSessionLockSurface {
      id: surface
      color: Theme.background

      LockSurface {
        anchors.fill: parent
        wallpaperUrl: root.wallpaperUrl
        fingerprintShown: root.fingerprintConfigured
        fingerprintUnavailable: root.fingerprintUnavailable
        authenticating: root.authenticatingPassword
        failureMessage: root.failureMessage
        failedAttempts: root.failedAttempts
        inputEnabled: root.lockRequested
        passwordText: root.enteredPassword
        onPasswordEdited: (text) => root.enteredPassword = text
        onSubmitted: (text) => root.submitPassword(text)
        onActivity: {
          if (root.failureMessage !== "" && root.enteredPassword !== "") root.failureMessage = ""
          root.wake()
        }
      }
    }
  }

  // `lock preview`: the lock as it would look, on the focused screen. Any click or key
  // closes it; nothing is locked.
  OverlayWindow {
    id: preview
    shown: root.previewVisible
    layerNamespace: "mercury-lock-preview"

    LockSurface {
      anchors.fill: parent
      wallpaperUrl: root.wallpaperUrl
      fingerprintShown: root.fingerprintConfigured
      fingerprintUnavailable: root.fingerprintUnavailable
      inputEnabled: false
    }

    MouseArea {
      anchors.fill: parent
      acceptedButtons: Qt.LeftButton | Qt.RightButton
      onClicked: root.previewVisible = false
    }

    Item {
      anchors.fill: parent
      focus: true
      Keys.onPressed: (event) => {
        event.accepted = true
        root.previewVisible = false
      }
    }
  }

  IpcHandler {
    target: "lock"

    function lock(): string {
      return root.lock()
    }

    function isLocked(): string {
      return root.locked ? "true" : "false"
    }

    function wake(): string {
      if (!root.locked) return "unlocked"
      root.wake()
      return "ok"
    }

    function status(): string {
      return JSON.stringify({
        locked: root.locked,
        requested: root.lockRequested,
        sessionLocked: sessionLock.locked,
        secure: sessionLock.secure,
        screens: root.realScreenCount(),
        passwordPam: root.passwordPamConfigured,
        fingerprintPam: root.fingerprintPamInstalled,
        fingerprintEnrolled: root.fingerprintEnrolled,
        fingerprint: root.fingerprintConfigured,
        fingerprintUnavailable: root.fingerprintUnavailable,
        authenticating: root.authenticatingPassword || root.fingerprintAuthenticating,
        failedAttempts: root.failedAttempts,
        displaysOff: root.displaysOff,
        displaysOffAfter: root.displaysOffSeconds,
        background: root.backgroundPath,
        lastEvent: root.lastEvent
      })
    }

    function preview(): string {
      pointer.reload()
      root.probeFingerprint()
      root.previewVisible = true
      return "ok"
    }

    function hidePreview(): string {
      root.previewVisible = false
      return "ok"
    }
  }
}
