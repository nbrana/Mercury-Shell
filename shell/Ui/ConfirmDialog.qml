pragma ComponentBehavior: Bound

import QtQuick
import qs.Commons

// In-window confirmation: a scrim over its parent (anchor it to fill a panel or an
// overlay) with a message and Cancel / Confirm buttons.
// API: opened, message, cancelText ("Cancel"), confirmText ("Confirm"), destructive
//   (true: the confirm button is drawn in Theme.urgent), selectedIndex (0 cancel,
//   1 confirm; default 1), handleKey(event) -> bool for hosts that keep the keyboard
//   themselves. While opened it also takes focus itself: h/l/Left/Right/Tab switch,
//   Enter picks, Esc cancels.
// Signals: canceled(), confirmed(). The host sets opened false in its handlers.
Item {
  id: root

  property bool opened: false
  property string message: ""
  property string cancelText: "Cancel"
  property string confirmText: "Confirm"
  property bool destructive: true
  property int selectedIndex: 1

  signal canceled()
  signal confirmed()

  function handleKey(event) {
    if (!root.opened) return false
    if (event.key === Qt.Key_Escape) {
      root.canceled()
      return true
    }
    if (event.key === Qt.Key_Left || event.key === Qt.Key_Right || event.text === "h" || event.text === "l"
        || event.key === Qt.Key_Tab || event.key === Qt.Key_Backtab) {
      root.selectedIndex = root.selectedIndex === 0 ? 1 : 0
      return true
    }
    if (event.key === Qt.Key_Return || event.key === Qt.Key_Enter || event.key === Qt.Key_Space) {
      if (root.selectedIndex === 0) root.canceled()
      else root.confirmed()
      return true
    }
    return false
  }

  visible: root.opened
  z: 100
  onOpenedChanged: {
    if (!root.opened) return
    root.selectedIndex = 1
    Qt.callLater(function() {
      if (root.opened) keys.forceActiveFocus()
    })
  }

  Item {
    id: keys
    focus: true
    Keys.onPressed: (event) => {
      if (root.handleKey(event)) event.accepted = true
    }
  }

  Rectangle {
    anchors.fill: parent
    color: UiStyle.scrim
    radius: Theme.radius

    MouseArea {
      anchors.fill: parent
      onClicked: root.canceled()
    }

    Rectangle {
      id: card
      width: Math.min(parent.width - UiStyle.space(32), UiStyle.space(370))
      height: messageText.implicitHeight + buttons.height + UiStyle.space(18) * 2 + UiStyle.space(20)
      anchors.centerIn: parent
      color: Theme.background
      border.color: root.destructive ? Theme.urgent : Theme.accent
      border.width: UiStyle.borderWidth
      radius: Theme.radius

      MouseArea {
        anchors.fill: parent
      }

      Text {
        id: messageText
        anchors.left: parent.left
        anchors.right: parent.right
        anchors.top: parent.top
        anchors.margins: UiStyle.space(18)
        text: root.message
        textFormat: Text.PlainText
        color: Theme.foreground
        font.family: Theme.fontFamily
        font.pixelSize: UiStyle.fontTitle
        wrapMode: Text.WordWrap
      }

      Row {
        id: buttons
        anchors.right: parent.right
        anchors.bottom: parent.bottom
        anchors.margins: UiStyle.space(18)
        spacing: UiStyle.space(10)

        Repeater {
          model: [root.cancelText, root.confirmText]

          delegate: Rectangle {
            id: choice
            required property int index
            required property string modelData
            readonly property bool selected: root.selectedIndex === choice.index
            readonly property color tone: choice.index === 1 && root.destructive ? Theme.urgent : Theme.accent

            width: Math.max(UiStyle.space(88), choiceText.implicitWidth + UiStyle.space(20))
            height: UiStyle.space(32)
            radius: Theme.radius - 2
            color: choice.selected ? Util.alpha(choice.tone, 0.2) : "transparent"
            border.width: UiStyle.borderWidth
            border.color: choice.selected ? choice.tone : UiStyle.normalBorder

            Text {
              id: choiceText
              anchors.centerIn: parent
              text: choice.modelData
              textFormat: Text.PlainText
              color: choice.selected ? choice.tone : Theme.foreground
              font.family: Theme.fontFamily
              font.pixelSize: UiStyle.fontBody
            }

            MouseArea {
              anchors.fill: parent
              hoverEnabled: true
              cursorShape: Qt.PointingHandCursor
              onEntered: root.selectedIndex = choice.index
              onClicked: {
                if (choice.index === 0) root.canceled()
                else root.confirmed()
              }
            }
          }
        }
      }
    }
  }
}
