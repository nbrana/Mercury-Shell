pragma ComponentBehavior: Bound

// The notification history view: every card from the recent past, newest first,
// on a scrim on the focused monitor. Opened by IPC `notifications showHistory`
// (Notifier.openHistory). A click or Enter on a row puts that card back on the deck;
// the buttons replay the last few cards or clear everything. Esc, the scrim or the
// close button closes it. Keys: Up/Down or k/j move the selection.
import QtQuick
import Quickshell.Wayland
import qs.Commons
import qs.Services
import qs.Ui

OverlayWindow {
  id: root

  shown: Notifier.historyOpen
  layerNamespace: "mercury-notification-history"
  shownKeyboardFocus: WlrKeyboardFocus.Exclusive

  property var rows: []
  property int selected: 0

  function refresh() {
    rows = Notifier.currentHistory()
    selected = Math.max(0, Math.min(selected, rows.length - 1))
  }

  function move(step) {
    if (rows.length === 0) return
    selected = Math.max(0, Math.min(rows.length - 1, selected + step))
    list.positionViewAtIndex(selected, ListView.Contain)
  }

  // Nothing for the first minute, then minutes, then the clock time, then "Yesterday",
  // then the weekday. Reads Notifier.nowTick so the labels keep up.
  function ago(ts) {
    var now = Notifier.nowTick
    var t = Number(ts || 0) * 1000
    if (!t) return ""
    var s = Math.max(0, (now - t) / 1000)
    if (s < 60) return "just now"
    if (s < 3600) return Math.round(s / 60) + " min ago"
    var then = new Date(t)
    if (new Date(now).toDateString() === then.toDateString()) return Qt.formatTime(then, "HH:mm")
    if (new Date(now - 86400000).toDateString() === then.toDateString()) return "Yesterday"
    return Qt.formatDate(then, "ddd")
  }

  onShownChanged: {
    if (!root.shown) return
    selected = 0
    refresh()
    Qt.callLater(function() {
      if (root.shown) keyCatcher.forceActiveFocus()
    })
  }

  Connections {
    target: Notifier
    function onHistoryCountChanged() { if (root.shown) root.refresh() }
  }

  Rectangle {
    anchors.fill: parent
    color: UiStyle.scrim

    MouseArea {
      anchors.fill: parent
      onClicked: Notifier.closeHistory()
    }
  }

  Item {
    id: keyCatcher
    anchors.fill: parent
    focus: true

    Keys.onEscapePressed: Notifier.closeHistory()
    Keys.onPressed: function(event) {
      if (event.key === Qt.Key_Down || event.key === Qt.Key_J) {
        root.move(1)
        event.accepted = true
      } else if (event.key === Qt.Key_Up || event.key === Qt.Key_K) {
        root.move(-1)
        event.accepted = true
      } else if (event.key === Qt.Key_Return || event.key === Qt.Key_Enter || event.key === Qt.Key_Space) {
        Notifier.restoreEntry(root.selected)
        event.accepted = true
      }
    }

    Rectangle {
      id: card

      anchors.centerIn: parent
      width: Math.min(keyCatcher.width - UiStyle.space(32), UiStyle.space(440))
      height: Math.min(keyCatcher.height - UiStyle.space(32), content.implicitHeight + 2 * UiStyle.space(16))
      color: Theme.background
      border.color: Theme.surface
      border.width: UiStyle.borderWidth
      radius: Theme.radius

      // Clicks on the card do not reach the scrim.
      MouseArea {
        anchors.fill: parent
      }

      Column {
        id: content

        anchors.fill: parent
        anchors.margins: UiStyle.space(16)
        spacing: UiStyle.gapMd

        Item {
          width: parent.width
          height: UiStyle.controlHeight

          Text {
            anchors.left: parent.left
            anchors.verticalCenter: parent.verticalCenter
            text: "HISTORY" + (root.rows.length > 0 ? "  " + root.rows.length : "")
            textFormat: Text.PlainText
            color: Theme.muted
            font.family: Theme.fontFamily
            font.pixelSize: UiStyle.fontSmall
            font.letterSpacing: 1
          }

          PanelActionButton {
            anchors.right: parent.right
            anchors.verticalCenter: parent.verticalCenter
            iconText: "\u{f0156}"
            tooltipText: "Close"
            onClicked: Notifier.closeHistory()
          }
        }

        Text {
          visible: root.rows.length === 0
          width: parent.width
          wrapMode: Text.WordWrap
          text: "Nothing in the last day."
          textFormat: Text.PlainText
          color: Theme.muted
          font.family: Theme.fontFamily
          font.pixelSize: UiStyle.fontBody
        }

        ListView {
          id: list

          visible: root.rows.length > 0
          width: parent.width
          height: Math.min(contentHeight, UiStyle.space(420))
          clip: true
          boundsBehavior: Flickable.StopAtBounds
          model: root.rows
          spacing: UiStyle.gapSm

          delegate: Rectangle {
            id: entry

            required property var modelData
            required property int index

            width: ListView.view.width
            height: entryColumn.implicitHeight + 2 * UiStyle.gapSm
            radius: Theme.radius
            color: entry.index === root.selected ? UiStyle.selectedFill
                 : pick.containsMouse ? UiStyle.hoverFill : "transparent"

            MouseArea {
              id: pick
              anchors.fill: parent
              hoverEnabled: true
              cursorShape: Qt.PointingHandCursor
              onEntered: root.selected = entry.index
              onClicked: Notifier.restoreEntry(entry.index)
            }

            Column {
              id: entryColumn

              anchors.left: parent.left
              anchors.right: parent.right
              anchors.verticalCenter: parent.verticalCenter
              anchors.leftMargin: UiStyle.gapMd
              anchors.rightMargin: UiStyle.gapMd
              spacing: 2

              Text {
                width: parent.width
                text: [String(entry.modelData.app || ""), root.ago(entry.modelData.ts)].filter(function(p) { return p !== "" }).join("  ·  ")
                textFormat: Text.PlainText
                elide: Text.ElideRight
                color: Theme.muted
                font.family: Theme.fontFamily
                font.pixelSize: UiStyle.fontSmall
              }

              Text {
                width: parent.width
                text: String(entry.modelData.summary || "")
                textFormat: Text.PlainText
                elide: Text.ElideRight
                color: Theme.foreground
                font.family: Theme.fontFamily
                font.pixelSize: UiStyle.fontBody
              }

              Text {
                visible: String(entry.modelData.body || "") !== ""
                width: parent.width
                text: String(entry.modelData.body || "")
                textFormat: Text.PlainText
                wrapMode: Text.WordWrap
                maximumLineCount: 2
                elide: Text.ElideRight
                color: Theme.muted
                font.family: Theme.fontFamily
                font.pixelSize: UiStyle.fontSmall
              }
            }
          }
        }

        Row {
          spacing: UiStyle.gapSm

          Button {
            text: "Replay last few"
            bordered: true
            enabled: root.rows.length > 0
            onClicked: {
              Notifier.replayHistory()
              Notifier.closeHistory()
            }
          }

          Button {
            text: "Clear all"
            bordered: true
            enabled: root.rows.length > 0 || Notifier.count > 0
            onClicked: Notifier.clear()
          }
        }
      }
    }
  }
}
