pragma ComponentBehavior: Bound

import QtQuick
import Quickshell
import Quickshell.Io
import Quickshell.Wayland
import qs.Commons
import qs.Services
import qs.Ui

// Toggles menu (Omarchy manual ch. 13): night light, stay awake, animations and
// notification silencing. The menu stays open so each row shows its state live.
// IPC: `toggles toggle`.
Item {
  id: menu

  property bool opened: false
  property int selected: 0

  function onOff(value) {
    return value ? "on" : "off"
  }

  readonly property var entries: [
    {
      label: "Night light: " + menu.onOff(NightLight.active),
      run: function() { NightLight.toggle() }
    },
    {
      label: "Stay awake: " + menu.onOff(StayAwake.active),
      run: function() { StayAwake.toggle() }
    },
    {
      label: "Animations",
      run: function() { Util.run(["mercury-niri-animations", "toggle"]) }
    },
    {
      label: "Silence notifications: " + menu.onOff(Notifier.dnd === true),
      run: function() { Notifier.toggleDnd() }
    }
  ]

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

  function activate(index) {
    var entry = menu.entries[index]
    if (entry) entry.run()
  }

  function moveSelection(step) {
    menu.selected = Math.max(0, Math.min(menu.entries.length - 1, menu.selected + step))
  }

  IpcHandler {
    target: "toggles"

    function toggle(): void {
      menu.toggle()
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

      WlrLayershell.namespace: "mercury-toggles"
      WlrLayershell.layer: WlrLayer.Overlay
      WlrLayershell.keyboardFocus: WlrKeyboardFocus.Exclusive
      Component.onCompleted: keys.forceActiveFocus()

      // Focus target for keys, and the backdrop that closes the menu on a click.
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
            text: "Toggles"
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
