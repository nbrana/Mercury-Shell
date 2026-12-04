pragma ComponentBehavior: Bound

import QtQuick
import Quickshell
import Quickshell.Io
import Quickshell.Wayland
import qs.Ui

// Full-screen fingerprint setup (port of Omarchy's fingerprint panel): a big fingerprint on a
// darkened scrim with one status line. Opening it registers the next free finger, running the
// whole setup in one pkexec run of mercury-fingerprint-enroll (packages, enrolment, a verifying
// touch, then PAM for sudo, polkit and the lock screen). The authorization prompt comes first and
// alone; the panel maps once the helper is running. Once a finger is registered it signs off and
// closes. Esc, or a click while idle, closes it; closing mid-run stops the run.
// A failure the status line can't explain closes the panel and opens the run's log in a terminal.
// IPC (`qs -c mercury ipc call fingerprint <fn>`): open, close, demo, demoFail (the same events
// on a timer, touching neither root nor the reader, for looking at the panel).
Item {
  id: root

  property bool opened: false
  // Fades the whole panel out after the sign-off.
  property real veil: 1

  NumberAnimation {
    id: fadeOut
    target: root
    property: "veil"
    to: 0
    duration: UiStyle.duration(240)
    easing.type: Easing.OutCubic
    onFinished: root.close()
  }

  function open(mode) {
    enrollment.demo = mode === "demo" || mode === "fail"
    enrollment.demoFails = mode === "fail"
    enrollment.cancel()
    fadeOut.stop()
    root.veil = 1
    root.opened = true
    enrollment.begin()
  }

  function close() {
    root.opened = false
    enrollment.cancel()
    fadeOut.stop()
  }

  FingerprintEnrollment {
    id: enrollment
    reason: "Set up fingerprint authentication"
    // A dismissed authorization prompt ends it there: nothing was shown yet.
    onDismissedChanged: if (dismissed && root.opened) Qt.callLater(root.close)
    onFailureKindChanged: {
      if (!root.opened || failureKind === "" || failureKind === "line") return
      // What the commands said, at the end, where the error is.
      Quickshell.execDetached(["xdg-terminal-exec", "less", "+G", logPath])
      // Closing resets the failure this handler is answering, so let the change settle first.
      Qt.callLater(root.close)
    }
  }

  // Built on open and destroyed on close (docs/ARCHITECTURE.md, Overlays).
  LazyLoader {
    active: root.opened

    PanelWindow {
      id: window

      // The authorization prompt comes first, on its own: map once the helper is running.
      visible: root.opened && enrollment.phase !== "idle" && enrollment.phase !== "auth"
      onVisibleChanged: {
        if (visible) Qt.callLater(function () {
          if (root.opened && window.visible) view.transmit()
        })
      }
      anchors { top: true; bottom: true; left: true; right: true }
      color: "transparent"
      exclusionMode: ExclusionMode.Ignore
      WlrLayershell.namespace: "mercury-fingerprint"
      WlrLayershell.layer: WlrLayer.Overlay
      WlrLayershell.keyboardFocus: WlrKeyboardFocus.Exclusive

      Rectangle {
        anchors.fill: parent
        color: Qt.rgba(0, 0, 0, 0.82)
        opacity: root.veil

        // A stray click must not throw away a scan in flight.
        MouseArea {
          anchors.fill: parent
          onClicked: if (!enrollment.busy) root.close()
        }
      }

      FingerprintView {
        id: view
        anchors.fill: parent
        ctl: enrollment
        onCloseRequested: root.close()
        onSignedOff: if (root.opened) fadeOut.restart()
        opacity: root.veil
      }
    }
  }

  IpcHandler {
    target: "fingerprint"

    function open(): void { root.open("") }
    function demo(): void { root.open("demo") }
    function demoFail(): void { root.open("fail") }
    function close(): void { root.close() }
  }
}
