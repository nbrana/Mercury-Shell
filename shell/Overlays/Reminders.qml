pragma ComponentBehavior: Bound

import QtQuick
import Quickshell
import Quickshell.Io
import Quickshell.Wayland
import qs.Commons
import qs.Services
import qs.Ui

// Reminder setup overlay (port of Omarchy's reminder flow). Step 1 asks for minutes,
// step 2 for the message. The due time is computed here and handed to ReminderStore,
// which sends the notification when it is due. Up/Down pick a pending reminder and
// Delete removes it. Escape closes.
// IPC (`qs -c mercury ipc call reminders <fn>`): toggle, pending (pending ones as a notification),
// clear (cancel all).
Item {
  id: root

  property bool opened: false
  property string step: "minutes"
  property int minutes: 0
  property string input: ""
  property string hint: ""
  property int selectedIndex: 0
  property var screenAtOpen: null
  // The open window's list; null while closed.
  property ListView listView: null

  function open() {
    root.screenAtOpen = Niri.focusedScreen
    root.step = "minutes"
    root.minutes = 0
    root.input = ""
    root.hint = ""
    root.selectedIndex = 0
    root.opened = true
  }

  function close() {
    root.opened = false
    root.step = "minutes"
    root.input = ""
    root.hint = ""
  }

  function toggle() {
    if (root.opened) root.close()
    else root.open()
  }

  function submit() {
    var text = root.input.trim()
    if (root.step === "minutes") {
      if (!/^[0-9]+$/.test(text) || Number(text) <= 0) {
        root.hint = "Enter a whole number of minutes"
        return
      }
      root.minutes = Number(text)
      root.input = ""
      root.hint = ""
      root.step = "message"
      return
    }
    var whenIso = new Date(Date.now() + root.minutes * 60000).toISOString()
    ReminderStore.add(text || "Reminder", whenIso)
    root.close()
  }

  function moveSelection(delta) {
    var n = ReminderStore.items.length
    if (n === 0) return
    root.selectedIndex = Math.max(0, Math.min(n - 1, root.selectedIndex + delta))
    if (root.listView) root.listView.positionViewAtIndex(root.selectedIndex, ListView.Contain)
  }

  function removeSelected() {
    var item = ReminderStore.items[root.selectedIndex]
    if (!item) return
    ReminderStore.remove(item.id)
    root.selectedIndex = Math.max(0, Math.min(root.selectedIndex, ReminderStore.items.length - 1))
  }

  function handleKey(event) {
    var plain = (event.modifiers & (Qt.ControlModifier | Qt.AltModifier | Qt.MetaModifier)) === 0
    var ch = event.text ? event.text.charCodeAt(0) : 0
    var printable = plain && event.text && event.text.length === 1 && ch >= 32 && ch !== 127
    var digitOnly = root.step !== "minutes" || /[0-9]/.test(event.text)

    if (event.key === Qt.Key_Escape) root.close()
    else if (event.key === Qt.Key_Return || event.key === Qt.Key_Enter) root.submit()
    else if (event.key === Qt.Key_Backspace) root.input = root.input.slice(0, -1)
    else if (event.key === Qt.Key_Up) root.moveSelection(-1)
    else if (event.key === Qt.Key_Down) root.moveSelection(1)
    else if (event.key === Qt.Key_Delete) root.removeSelected()
    else if (printable && digitOnly) {
      root.input += event.text
      root.hint = ""
    } else return false
    return true
  }

  // Built on open and destroyed on close (docs/ARCHITECTURE.md, Overlays).
  LazyLoader {
    active: root.opened

    PanelWindow {
      id: panel
      visible: true
      screen: root.screenAtOpen
      Component.onCompleted: {
        root.listView = list
        keyCatcher.forceActiveFocus()
      }
      color: "transparent"
      exclusionMode: ExclusionMode.Ignore
      anchors { top: true; bottom: true; left: true; right: true }
      WlrLayershell.namespace: "mercury-reminders"
      WlrLayershell.layer: WlrLayer.Overlay
      WlrLayershell.keyboardFocus: WlrKeyboardFocus.Exclusive

      Rectangle {
        anchors.fill: parent
        color: Qt.alpha(Theme.background, 0.6)
      }

      MouseArea {
        anchors.fill: parent
        onClicked: root.close()
      }

      Item {
        id: keyCatcher
        anchors.fill: parent
        focus: true
        Keys.onPressed: (event) => { event.accepted = root.handleKey(event) }
      }

      Card {
        anchors.centerIn: parent
        width: Math.min(460, panel.width - 32)
        height: Math.min(420, panel.height - 32)

        // Swallows clicks on the card so they do not reach the scrim.
        MouseArea { anchors.fill: parent }

        Column {
          id: form
          anchors.left: parent.left
          anchors.right: parent.right
          anchors.top: parent.top
          anchors.margins: 16
          spacing: 8

          Text {
            width: parent.width
            textFormat: Text.PlainText
            text: root.step === "minutes" ? "Remind me in how many minutes?" : "What should it say?"
            color: Theme.foreground
            font.family: Theme.fontFamily
            font.pixelSize: Theme.fontSize + 2
            elide: Text.ElideRight
          }

          Text {
            width: parent.width
            textFormat: Text.PlainText
            text: root.input + "|"
            color: Theme.accent
            font.family: Theme.fontFamily
            font.pixelSize: Theme.fontSize + 2
            elide: Text.ElideRight
          }

          Text {
            width: parent.width
            textFormat: Text.PlainText
            text: root.hint || (root.step === "minutes"
              ? "Enter next"
              : "Enter sets it (empty means \"Reminder\")")
            color: root.hint ? Theme.urgent : Theme.muted
            font.family: Theme.fontFamily
            font.pixelSize: Theme.fontSize - 1
            elide: Text.ElideRight
          }
        }

        Text {
          id: pendingTitle
          anchors.left: parent.left
          anchors.right: parent.right
          anchors.top: form.bottom
          anchors.margins: 16
          anchors.topMargin: 20
          textFormat: Text.PlainText
          text: ReminderStore.count > 0 ? "Pending (Delete removes)" : "No pending reminders"
          color: Theme.muted
          font.family: Theme.fontFamily
          font.pixelSize: Theme.fontSize - 1
        }

        ListView {
          id: list
          anchors.left: parent.left
          anchors.right: parent.right
          anchors.top: pendingTitle.bottom
          anchors.bottom: parent.bottom
          anchors.leftMargin: 16
          anchors.rightMargin: 16
          anchors.bottomMargin: 16
          anchors.topMargin: 6
          clip: true
          model: ReminderStore.items
          boundsBehavior: Flickable.StopAtBounds

          delegate: Rectangle {
            id: row
            required property var modelData
            required property int index
            width: list.width
            height: 34
            radius: Theme.radius
            color: row.index === root.selectedIndex ? Theme.surface : "transparent"

            Text {
              anchors.left: parent.left
              anchors.right: parent.right
              anchors.leftMargin: 10
              anchors.rightMargin: 10
              anchors.verticalCenter: parent.verticalCenter
              textFormat: Text.PlainText
              text: Qt.formatTime(new Date(row.modelData.at), "HH:mm") + "  " + row.modelData.text
              color: Theme.foreground
              font.family: Theme.fontFamily
              font.pixelSize: Theme.fontSize
              elide: Text.ElideRight
            }

            MouseArea {
              anchors.fill: parent
              hoverEnabled: true
              onEntered: root.selectedIndex = row.index
              onClicked: root.selectedIndex = row.index
            }
          }
        }
      }
    }
  }

  IpcHandler {
    target: "reminders"

    function toggle(): void {
      root.toggle()
    }

    function pending(): void {
      ReminderStore.summarize()
    }

    function clear(): void {
      ReminderStore.clear()
    }
  }
}
