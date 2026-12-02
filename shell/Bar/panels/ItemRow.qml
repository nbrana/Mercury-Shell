import QtQuick
import qs.Commons

// A clickable row for the lists in the panels: a glyph, a line of text, an optional
// detail line, and an optional trailing note. Left click emits activated(), right
// click emits secondaryActivated(). Set width from the list it sits in.
Rectangle {
  id: row

  property string glyph: ""
  property string text: ""
  property string detail: ""
  property string trailing: ""
  // Marks the current item in a list (e.g. the default device).
  property bool selected: false
  signal activated()
  signal secondaryActivated()

  implicitHeight: Math.max(28, content.implicitHeight + 8)
  radius: 6
  color: area.containsMouse ? Theme.surface : "transparent"

  Row {
    id: content
    anchors.left: parent.left
    anchors.right: parent.right
    anchors.leftMargin: 8
    anchors.rightMargin: 8
    anchors.verticalCenter: parent.verticalCenter
    spacing: 10

    Text {
      id: icon
      visible: row.glyph !== ""
      width: visible ? 18 : 0
      text: row.glyph
      color: row.selected ? Theme.accent : Theme.foreground
      font.family: Theme.iconFamily
      font.pixelSize: Theme.fontSize + 2
      anchors.verticalCenter: parent.verticalCenter
    }

    Column {
      width: parent.width - icon.width - trailingText.implicitWidth - 20
      anchors.verticalCenter: parent.verticalCenter

      Text {
        width: parent.width
        text: row.text
        color: row.selected ? Theme.accent : Theme.foreground
        font.family: Theme.fontFamily
        font.pixelSize: Theme.fontSize
        elide: Text.ElideRight
      }

      Text {
        visible: row.detail !== ""
        width: parent.width
        text: row.detail
        color: Theme.muted
        font.family: Theme.fontFamily
        font.pixelSize: Theme.fontSize - 2
        elide: Text.ElideRight
      }
    }

    Text {
      id: trailingText
      visible: row.trailing !== ""
      text: row.trailing
      color: Theme.muted
      font.family: Theme.fontFamily
      font.pixelSize: Theme.fontSize - 1
      anchors.verticalCenter: parent.verticalCenter
    }
  }

  MouseArea {
    id: area
    anchors.fill: parent
    hoverEnabled: true
    cursorShape: Qt.PointingHandCursor
    acceptedButtons: Qt.LeftButton | Qt.RightButton
    onClicked: (mouse) => {
      if (mouse.button === Qt.RightButton) row.secondaryActivated()
      else row.activated()
    }
  }
}
