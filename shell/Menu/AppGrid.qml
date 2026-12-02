pragma ComponentBehavior: Bound

import QtQuick
import Quickshell.Widgets
import qs.Commons
import qs.Services

// Desktop applications as an icon grid. `entries` are DesktopEntry objects from
// Apps.search(). Hover and click report the cell index. `columns` lets Menu.qml make
// Up and Down step by a row.
GridView {
  id: grid

  property var entries: []
  property int selected: 0
  property int maxHeight: 440

  signal activated(int index)
  signal hovered(int index)

  readonly property int columns: Math.max(1, Math.floor(width / cellWidth))

  model: entries
  cellWidth: 104
  cellHeight: 104
  clip: true
  height: Math.min(contentHeight, maxHeight)
  boundsBehavior: Flickable.StopAtBounds

  onSelectedChanged: {
    if (selected >= 0 && selected < count) positionViewAtIndex(selected, GridView.Contain)
  }

  delegate: Item {
    id: cell

    required property var modelData
    required property int index

    width: grid.cellWidth
    height: grid.cellHeight

    Rectangle {
      anchors.fill: parent
      anchors.margins: 4
      radius: Theme.radius
      color: cell.index === grid.selected ? Theme.surface : "transparent"

      IconImage {
        anchors.horizontalCenter: parent.horizontalCenter
        y: 12
        width: 48
        height: 48
        source: Apps.iconSource(cell.modelData)
      }

      Text {
        anchors.left: parent.left
        anchors.right: parent.right
        anchors.bottom: parent.bottom
        anchors.margins: 6
        horizontalAlignment: Text.AlignHCenter
        text: cell.modelData.name || ""
        color: Theme.foreground
        font.family: Theme.fontFamily
        font.pixelSize: Theme.fontSize - 2
        elide: Text.ElideRight
      }
    }

    MouseArea {
      anchors.fill: parent
      hoverEnabled: true
      onEntered: grid.hovered(cell.index)
      onClicked: grid.activated(cell.index)
    }
  }
}
