pragma ComponentBehavior: Bound

import QtQuick
import Quickshell.Widgets
import qs.Commons
import qs.Ui

// The menu's list rows. Each row is an object with: label, sub (second line), icon (a
// glyph) or image (a file path, drawn instead of the glyph), hint (dim text at the
// right), key (accent text at the right, for keybindings), check (a ✓ at the right),
// disabled (dimmed; Menu.qml keeps the cursor off it) and marked (picked in a
// multi-select: a filled box at the left). Hover and click report the row index.
ListView {
  id: list

  property var rows: []
  property int selected: 0
  property int maxHeight: 440

  signal activated(int index)
  signal hovered(int index)

  model: rows
  clip: true
  height: Math.min(contentHeight, maxHeight)
  boundsBehavior: Flickable.StopAtBounds

  onSelectedChanged: {
    if (selected >= 0 && selected < count) positionViewAtIndex(selected, ListView.Contain)
  }

  delegate: Rectangle {
    id: row

    required property var modelData
    required property int index

    width: list.width
    height: 40
    radius: 6
    color: row.index === list.selected ? Theme.surface : "transparent"
    opacity: row.modelData.disabled ? 0.45 : 1

    // Multi-select mark.
    Rectangle {
      anchors.left: parent.left
      anchors.leftMargin: 2
      anchors.verticalCenter: parent.verticalCenter
      width: 4
      height: parent.height - 12
      radius: 2
      visible: row.modelData.marked === true
      color: Theme.accent
    }

    Icon {
      anchors.left: parent.left
      anchors.leftMargin: 12
      anchors.verticalCenter: parent.verticalCenter
      width: 20
      horizontalAlignment: Text.AlignHCenter
      glyph: row.modelData.icon || ""
    }

    IconImage {
      anchors.left: parent.left
      anchors.leftMargin: 12
      anchors.verticalCenter: parent.verticalCenter
      width: 20
      height: 20
      visible: !!row.modelData.image
      source: row.modelData.image || ""
    }

    Column {
      anchors.left: parent.left
      anchors.leftMargin: 44
      anchors.right: side.left
      anchors.rightMargin: 12
      anchors.verticalCenter: parent.verticalCenter

      Text {
        width: parent.width
        text: row.modelData.label || ""
        color: Theme.foreground
        font.family: Theme.fontFamily
        font.pixelSize: Theme.fontSize
        elide: Text.ElideRight
      }

      Text {
        width: parent.width
        visible: text !== ""
        text: row.modelData.sub || ""
        color: Theme.muted
        font.family: Theme.fontFamily
        font.pixelSize: Theme.fontSize - 2
        elide: Text.ElideRight
      }
    }

    Text {
      id: side

      anchors.right: parent.right
      anchors.rightMargin: 12
      anchors.verticalCenter: parent.verticalCenter
      text: row.modelData.key || (row.modelData.check ? "✓" : "") || (row.modelData.marked ? "✓" : "") || row.modelData.hint || ""
      color: row.modelData.key || row.modelData.check || row.modelData.marked ? Theme.accent : Theme.muted
      font.family: Theme.fontFamily
      font.pixelSize: Theme.fontSize - 1
    }

    MouseArea {
      anchors.fill: parent
      hoverEnabled: true
      onEntered: list.hovered(row.index)
      onClicked: list.activated(row.index)
    }
  }
}
