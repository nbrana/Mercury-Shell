pragma ComponentBehavior: Bound

import QtQuick
import Quickshell
import Quickshell.Io
import Quickshell.Wayland
import qs.Commons
import qs.Services
import qs.Ui

// Capture menu (Omarchy manual ch. 12). Screenshots use niri's screenshot actions, which
// save to disk and copy to the clipboard themselves. Recording goes through the Recording
// service. IPC: `capture screenshot <region|window|screen>` and `capture record`.
Item {
  id: menu

  property bool opened: false
  property int selected: 0
  readonly property var entries: menu.buildEntries(Recording.active)

  // Maps a screenshot kind to a niri action. Empty for unknown kinds.
  function shotAction(kind) {
    switch (kind) {
      case "region": return "screenshot"
      case "window": return "screenshot-window"
      case "screen": return "screenshot-screen"
      default: return ""
    }
  }

  function shoot(kind) {
    var action = menu.shotAction(kind)
    if (action === "") return "unknown kind"
    Niri.action([action])
    return "ok"
  }

  // Start a recording, or stop the one running.
  function toggleRecording() {
    if (Recording.active) Recording.stop()
    else Recording.start("screen")
  }

  function buildEntries(recording) {
    var list = [
      { label: "Screenshot region", run: function() { menu.shoot("region") } },
      { label: "Screenshot window", run: function() { menu.shoot("window") } },
      { label: "Screenshot screen", run: function() { menu.shoot("screen") } },
      { label: "Record screen", run: function() { Recording.start("screen") } },
      { label: "Record region", run: function() { Recording.start("region") } }
    ]
    if (recording) list.push({ label: "Stop recording", run: function() { Recording.stop() } })
    return list
  }

  function open() {
    menu.selected = 0
    menu.opened = true
  }

  function close() {
    menu.opened = false
  }

  function toggle() {
    if (menu.opened) menu.close()
    else menu.open()
  }

  // The menu leaves the screen before its action runs, so a screenshot or recording
  // does not capture the menu.
  function activate(index) {
    var entry = menu.entries[index]
    if (!entry) return
    menu.close()
    delay.pending = entry.run
    delay.restart()
  }

  function moveSelection(step) {
    menu.selected = Math.max(0, Math.min(menu.entries.length - 1, menu.selected + step))
  }

  Timer {
    id: delay
    interval: 200
    repeat: false
    property var pending: null
    onTriggered: {
      var run = delay.pending
      delay.pending = null
      if (run) run()
    }
  }

  IpcHandler {
    target: "capture"

    function screenshot(kind: string): string {
      return menu.shoot(kind)
    }

    function record(): void {
      menu.toggleRecording()
    }

    // Opens the capture menu (Super+Ctrl+C in the manual).
    function openMenu(): void {
      menu.open()
    }
  }

  // Built on open and destroyed on close (docs/ARCHITECTURE.md, Overlays).
  LazyLoader {
    active: menu.opened

    PanelWindow {
      color: Qt.alpha(Theme.background, 0.5)
      screen: Niri.focusedScreen || Quickshell.screens[0]
      anchors {
        top: true
        bottom: true
        left: true
        right: true
      }

      WlrLayershell.namespace: "mercury-capture"
      WlrLayershell.layer: WlrLayer.Overlay
      WlrLayershell.keyboardFocus: WlrKeyboardFocus.Exclusive
      Component.onCompleted: keys.forceActiveFocus()

      // Focus target for keys. The Esc and Up/Down/Enter handling lives here.
      Item {
        id: keys
        anchors.fill: parent
        focus: true

        Keys.onPressed: (event) => {
          if (event.key === Qt.Key_Escape) menu.close()
          else if (event.key === Qt.Key_Down) menu.moveSelection(1)
          else if (event.key === Qt.Key_Up) menu.moveSelection(-1)
          else if (event.key === Qt.Key_Return || event.key === Qt.Key_Enter) menu.activate(menu.selected)
          else return
          event.accepted = true
        }

        // Clicking outside the card closes the menu.
        MouseArea {
          anchors.fill: parent
          onClicked: menu.close()
        }
      }

      Card {
        id: card

        anchors.horizontalCenter: parent.horizontalCenter
        anchors.top: parent.top
        anchors.topMargin: 120
        width: 320
        height: column.implicitHeight + 24

        // Clicks on the card do not reach the backdrop.
        MouseArea {
          anchors.fill: parent
        }

        Column {
          id: column
          x: 12
          y: 12
          width: card.width - 24
          spacing: 4

          Text {
            text: "Capture"
            color: Theme.muted
            font.family: Theme.fontFamily
            font.pixelSize: Theme.fontSize
            leftPadding: 10
            bottomPadding: 4
          }

          Repeater {
            model: menu.entries

            delegate: Rectangle {
              id: row

              required property var modelData
              required property int index

              width: column.width
              height: 36
              radius: 6
              color: row.index === menu.selected ? Theme.surface : "transparent"

              Text {
                anchors.verticalCenter: parent.verticalCenter
                anchors.left: parent.left
                anchors.leftMargin: 10
                text: row.modelData.label
                color: Theme.foreground
                font.family: Theme.fontFamily
                font.pixelSize: Theme.fontSize + 1
              }

              MouseArea {
                anchors.fill: parent
                hoverEnabled: true
                onEntered: menu.selected = row.index
                onClicked: menu.activate(row.index)
              }
            }
          }
        }
      }
    }
  }
}
