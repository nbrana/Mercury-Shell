pragma ComponentBehavior: Bound

import QtQuick
import Quickshell
import Quickshell.Io
import Quickshell.Wayland
import qs.Commons
import qs.Ui

// Full-screen covers that hide a jolt while the desktop changes underneath (ported in spirit
// from Omarchy's startup-cover.qml and BackgroundIntro.qml, without its Plymouth and video-intro
// parts). Both are Overlay-layer windows that take no input, so clicks and keys reach the
// desktop all along.
//   startup  The theme background and an accent progress bar, from the shell's first frame
//            until the desktop is ready (`ready`, set by shell.qml once the wallpaper is up,
//            and at least 700 ms), then a fade. Shown once per login: a marker in
//            $XDG_RUNTIME_DIR, which logout clears, so restarting the shell mid-session
//            shows nothing. Gives up after 10 s.
//   theme    A still of each screen taken before a theme switch, held while the palette and
//            wallpaper change underneath, then faded out: the switch cross-fades instead of
//            snapping. bin/mercury-theme-set calls `capture` first and `release` last.
//            Gives up after 4 s.
//   shutdown The theme background fading in over the desktop before a logout, reboot or
//            power-off (bin/mercury-system calls `shutdown` once the windows are closed),
//            so the session ends on a calm screen instead of a half-torn-down desktop.
//            Lifts again after 15 s, or on `release`, when the power-off did not happen.
// The restart cover for shell restarts is a separate instance: shell/restart-cover.qml.
// IPC target `cover`: capture, release, shutdown, ready ("true" once the wallpaper is up,
// for bin/mercury-update-restart), startup (play the startup cover again, for testing).
Scope {
  id: root

  // Set by shell.qml: the wallpaper is on screen.
  property bool ready: false

  // "" | "startup" | "theme" | "shutdown"
  property string kind: ""
  // 1 while a cover is fully up, falling to 0 as it fades.
  property real level: 0
  property real progress: 0
  property bool minShown: false
  property bool released: false

  readonly property string marker: Quickshell.env("XDG_RUNTIME_DIR") + "/mercury-startup-cover"

  NumberAnimation {
    id: fade
    target: root
    property: "level"
    to: 0
    duration: UiStyle.duration(root.kind === "startup" ? 420 : 600)
    easing.type: Easing.OutCubic
    onFinished: root.kind = ""
  }

  function show(kind) {
    fade.stop()
    giveUp.stop()
    root.kind = kind
    root.level = kind === "shutdown" ? 0 : 1
    root.progress = 0
    root.minShown = false
    root.released = false
    giveUp.interval = kind === "startup" ? 10000 : kind === "shutdown" ? 15000 : 4000
    giveUp.restart()
    if (kind === "shutdown") fadeIn.restart()
    if (kind === "startup") {
      creep.restart()
      minTimer.restart()
    }
  }

  function dismiss() {
    giveUp.stop()
    fadeIn.stop()
    creep.stop()
    if (root.kind === "" || fade.running) return
    root.progress = 1
    if (UiStyle.duration(1) <= 0) { root.level = 0; root.kind = ""; return }
    fade.restart()
  }

  // The startup cover lifts when the wallpaper is up and it has been shown long enough.
  readonly property bool startupDone: root.kind === "startup" && root.ready && root.minShown
  onStartupDoneChanged: if (startupDone) dismiss()

  Timer { id: giveUp; onTriggered: root.dismiss() }
  NumberAnimation {
    id: fadeIn
    target: root
    property: "level"
    to: 1
    duration: UiStyle.duration(360)
    easing.type: Easing.OutCubic
  }
  Timer { id: minTimer; interval: 700; onTriggered: root.minShown = true }
  // The bar creeps toward 90% so it reads as progress, then snaps full on dismiss.
  NumberAnimation {
    id: creep
    target: root
    property: "progress"
    from: 0
    to: 0.9
    duration: 1600
    easing.type: Easing.OutCubic
  }
  // After a theme switch the palette lands, then the wallpaper reveal runs: hold, then fade.
  Timer { id: settle; interval: 600; onTriggered: root.dismiss() }

  // Startup: once per login.
  FileView {
    id: markerFile
    path: root.marker
    printErrors: false
    onLoaded: {}
    onLoadFailed: {
      Util.run(["touch", root.marker])
      root.show("startup")
    }
  }

  Variants {
    model: root.kind !== "" ? Quickshell.screens : []

    PanelWindow {
      id: win
      required property var modelData

      screen: win.modelData
      color: "transparent"
      anchors { top: true; bottom: true; left: true; right: true }
      exclusionMode: ExclusionMode.Ignore
      mask: Region {}
      WlrLayershell.layer: WlrLayer.Overlay
      WlrLayershell.keyboardFocus: WlrKeyboardFocus.None
      WlrLayershell.namespace: "mercury-cover"

      Rectangle {
        anchors.fill: parent
        visible: root.kind === "startup" || root.kind === "shutdown"
        color: Theme.background
        opacity: root.level

        Rectangle {
          visible: root.kind === "startup"
          anchors.horizontalCenter: parent.horizontalCenter
          anchors.verticalCenter: parent.verticalCenter
          width: UiStyle.space(220)
          height: Math.max(2, UiStyle.space(3))
          radius: height / 2
          color: Qt.rgba(1, 1, 1, 0.12)

          Rectangle {
            width: parent.width * root.progress
            height: parent.height
            radius: parent.radius
            color: Theme.accent
          }
        }
      }

      ScreencopyView {
        anchors.fill: parent
        visible: root.kind === "theme"
        captureSource: win.modelData
        live: false
        // The compositor still draws the real pointer above the still.
        paintCursor: false
        opacity: root.level
      }
    }
  }

  IpcHandler {
    target: "cover"

    function capture(): void { root.show("theme") }

    function release(): void {
      if (root.kind === "theme") settle.restart()
      else if (root.kind === "shutdown") root.dismiss()
    }

    function shutdown(): void { root.show("shutdown") }

    function ready(): string { return root.ready ? "true" : "false" }

    function startup(): void { root.show("startup") }
  }
}
