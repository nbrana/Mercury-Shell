import QtQuick
import Quickshell
import Quickshell.Io
import Quickshell.Wayland
import qs.Commons
import qs.Services
import qs.Ui

// Toast stack for desktop notifications, drawn on the focused output (the first screen
// when niri reports none). The state and rules live in Services/Notifier.qml; this file
// only draws it. A click runs the default action, closes the toast, and marks it read.
// IPC target `notifications`:  notifications toggleDnd | clear
Item {
  id: root

  readonly property real toastWidth: Theme.barHeight * 12
  readonly property int pad: Theme.radius * 2
  readonly property var output: Niri.focusedScreen || Quickshell.screens[0]
  readonly property int topOffset: Config.get("bar.position", "top") === "top"
    ? Number(Config.get("bar.height", Theme.barHeight)) + Theme.radius
    : Theme.radius

  IpcHandler {
    target: "notifications"

    function toggleDnd(): string {
      Notifier.toggleDnd()
      return "ok"
    }

    function clear(): string {
      Notifier.clear()
      return "ok"
    }
  }

  PanelWindow {
    id: panel
    screen: root.output
    visible: Notifier.toastModel.count > 0
    color: "transparent"
    anchors.top: true
    anchors.right: true
    margins.top: root.topOffset
    margins.right: Theme.radius
    exclusiveZone: 0
    implicitWidth: stack.width
    implicitHeight: stack.height
    WlrLayershell.namespace: "mercury-notifications"
    WlrLayershell.layer: WlrLayer.Overlay
    WlrLayershell.keyboardFocus: WlrKeyboardFocus.None
    // Only the toasts take clicks; the rest of the window is see-through to the desktop.
    mask: Region { item: stack }

    Column {
      id: stack
      width: root.toastWidth
      height: childrenRect.height
      spacing: Theme.radius / 2

      Repeater {
        model: Notifier.toastModel

        delegate: Card {
          id: card
          width: root.toastWidth
          height: content.height + 2 * root.pad / 2

          readonly property string key: model.key
          readonly property color accent: model.critical ? Theme.urgent : Theme.accent
          readonly property var actionList: {
            try {
              return JSON.parse(model.actions)
            } catch (e) {
              return []
            }
          }

          // Clicking anywhere on the toast runs its default action.
          MouseArea {
            id: hover
            anchors.fill: parent
            hoverEnabled: true
            onClicked: Notifier.activate(card.key)
          }

          // Sticky (critical) toasts never time out. Hovering pauses the timer.
          Timer {
            interval: model.duration
            running: model.duration > 0 && !hover.containsMouse
            onTriggered: Notifier.dismiss(card.key, "expired")
          }

          Rectangle {
            anchors.left: parent.left
            anchors.top: parent.top
            anchors.bottom: parent.bottom
            width: Theme.radius / 2
            color: card.accent
          }

          Row {
            id: content
            x: root.pad / 2 + Theme.radius / 2
            y: root.pad / 2
            width: card.width - x - root.pad / 2
            spacing: root.pad / 2

            Image {
              id: picture
              width: Theme.barHeight
              height: Theme.barHeight
              visible: source !== ""
              source: model.image !== "" ? model.image : model.icon
              fillMode: Image.PreserveAspectFit
              asynchronous: true
            }

            Column {
              width: content.width - (picture.visible ? picture.width + content.spacing : 0) - close.width - content.spacing
              spacing: Theme.radius / 4

              Text {
                width: parent.width
                text: model.app
                visible: text !== ""
                color: Theme.muted
                font.family: Theme.fontFamily
                font.pixelSize: Theme.fontSize - 2
                elide: Text.ElideRight
              }

              Text {
                width: parent.width
                text: model.summary
                color: Theme.foreground
                font.family: Theme.fontFamily
                font.pixelSize: Theme.fontSize
                font.bold: true
                wrapMode: Text.Wrap
              }

              Text {
                width: parent.width
                visible: model.rich !== ""
                text: model.rich
                textFormat: Text.StyledText
                color: Theme.foreground
                linkColor: card.accent
                font.family: Theme.fontFamily
                font.pixelSize: Theme.fontSize
                wrapMode: Text.Wrap
                maximumLineCount: 6
                elide: Text.ElideRight
                onLinkActivated: (link) => Notifier.openLink(link)
              }

              Row {
                spacing: Theme.radius / 2
                visible: card.actionList.length > 0

                Repeater {
                  model: card.actionList

                  delegate: Rectangle {
                    required property var modelData
                    width: label.implicitWidth + Theme.radius * 2
                    height: label.implicitHeight + Theme.radius
                    radius: Theme.radius / 2
                    color: buttonArea.containsMouse ? Theme.overlay : Theme.surface

                    Text {
                      id: label
                      anchors.centerIn: parent
                      text: modelData.text
                      color: Theme.foreground
                      font.family: Theme.fontFamily
                      font.pixelSize: Theme.fontSize - 1
                    }

                    MouseArea {
                      id: buttonArea
                      anchors.fill: parent
                      hoverEnabled: true
                      onClicked: Notifier.invokeAction(card.key, modelData.id)
                    }
                  }
                }
              }
            }

            Rectangle {
              id: close
              width: Theme.barHeight * 0.75
              height: width
              radius: width / 2
              color: closeArea.containsMouse ? Theme.overlay : "transparent"

              Icon {
                anchors.centerIn: parent
                glyph: ""
                font.pixelSize: Theme.fontSize - 2
                color: Theme.muted
              }

              MouseArea {
                id: closeArea
                anchors.fill: parent
                hoverEnabled: true
                onClicked: {
                  Notifier.markRead(card.key)
                  Notifier.dismiss(card.key)
                }
              }
            }
          }
        }
      }
    }
  }
}
