pragma ComponentBehavior: Bound

import QtQuick
import Quickshell
import Quickshell.Io
import Quickshell.Wayland

// The restart cover (as Omarchy's restart-cover.qml): a still of each screen, held over the
// desktop while bin/mercury-update-restart swaps the shell underneath, so a restart does not
// show the bar vanish, the wallpaper cut to black and every window jump into the bar's space
// and back. mercury-update-restart starts this small separate instance
// (qs -n -p shell/restart-cover.qml), waits for the socket below, which appears once every
// screen has its still, restarts the shell, and writes a line to the socket once the new
// shell's wallpaper is up; the still then fades out and this quits. The windows take no
// input. Standalone on purpose: it imports nothing from the shell, so a shell that fails to
// load cannot keep the cover from lifting.
ShellRoot {
  id: root

  property real coverOpacity: 1

  NumberAnimation {
    id: reveal
    target: root
    property: "coverOpacity"
    to: 0
    duration: 420
    easing.type: Easing.OutCubic
    onFinished: Qt.quit()
  }

  Variants {
    id: covers
    model: Quickshell.screens

    PanelWindow {
      id: coverWindow
      required property var modelData
      readonly property bool captured: still.hasContent

      screen: coverWindow.modelData
      color: "transparent"
      anchors { top: true; bottom: true; left: true; right: true }
      exclusionMode: ExclusionMode.Ignore
      mask: Region {}
      WlrLayershell.layer: WlrLayer.Overlay
      WlrLayershell.keyboardFocus: WlrKeyboardFocus.None
      WlrLayershell.namespace: "mercury-restart-cover"

      ScreencopyView {
        id: still
        anchors.fill: parent
        captureSource: coverWindow.modelData
        live: false
        // The compositor still draws the real pointer above the still.
        paintCursor: false
        opacity: root.coverOpacity
      }
    }
  }

  SocketServer {
    active: covers.instances.length > 0 && covers.instances.every(cover => cover.captured)
    path: Quickshell.env("XDG_RUNTIME_DIR") + "/mercury-restart-cover.sock"
    handler: Socket {
      parser: SplitParser {
        onRead: reveal.start()
      }
    }
  }

  // A frozen screen reads as a hang: a restart that drags on, or a caller that died, loses
  // the cover rather than keeping it.
  Timer {
    running: true
    interval: 4000
    onTriggered: reveal.start()
  }
}
