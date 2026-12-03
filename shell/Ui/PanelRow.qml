import QtQuick
import qs.Commons

// A keyboard-navigable row for panel lists: glyph (or iconSource image), a line of
// text, an optional detail line, an optional trailing note or trailingControl.
// API: glyph, iconSource, text, detail, trailing, selected (marks the current item,
// e.g. the default device), busy (dims, ignores clicks), trailingControl (Component),
// hasCursor (set by the panel), panelFocusable (true), ownerPanel (found automatically).
// Signals: activated() on left click / Enter / Space, secondaryActivated() on right
// click or Shift+Enter, middleActivated() on middle click.
// Set width from the list it sits in.
CursorSurface {
  id: row

  property string glyph: ""
  property string iconSource: ""
  property string text: ""
  property string detail: ""
  property string trailing: ""
  property bool selected: false
  property bool busy: false
  property Component trailingControl: null
  property bool panelFocusable: true
  property var ownerPanel: null

  signal activated()
  signal secondaryActivated()
  signal middleActivated()

  function panelActivate(modifiers) {
    if (row.busy) return
    if (modifiers & Qt.ShiftModifier) row.secondaryActivated()
    else row.activated()
  }


  onParentChanged: if (!row.ownerPanel) row.ownerPanel = PanelRegistry.panelFor(row)
  Component.onCompleted: if (!row.ownerPanel) row.ownerPanel = PanelRegistry.panelFor(row)

  current: row.selected
  // Without a panel (a row used elsewhere) hover paints directly.
  readonly property bool lit: row.hasCursor || (!row.ownerPanel && area.containsMouse)
  color: row.lit ? UiStyle.hoverFill : (row.selected ? UiStyle.selectedFill : "transparent")
  opacity: row.busy ? 0.6 : 1

  implicitWidth: 300
  implicitHeight: Math.max(UiStyle.rowHeight - 2, content.implicitHeight + 8)

  MouseArea {
    id: area
    anchors.fill: parent
    hoverEnabled: true
    cursorShape: row.busy ? Qt.BusyCursor : Qt.PointingHandCursor
    acceptedButtons: Qt.LeftButton | Qt.RightButton | Qt.MiddleButton
    onPositionChanged: (mouse) => {
      if (row.ownerPanel) row.ownerPanel.hoverRow(row, mouse)
    }
    onClicked: (mouse) => {
      if (row.busy) return
      if (mouse.button === Qt.RightButton) row.secondaryActivated()
      else if (mouse.button === Qt.MiddleButton) row.middleActivated()
      else row.activated()
    }
  }

  Row {
    id: content
    anchors.left: parent.left
    anchors.right: parent.right
    anchors.leftMargin: 8
    anchors.rightMargin: 8
    anchors.verticalCenter: parent.verticalCenter
    spacing: 10

    Item {
      id: icon
      visible: row.glyph !== "" || row.iconSource !== ""
      width: visible ? 18 : 0
      height: 18
      anchors.verticalCenter: parent.verticalCenter

      Text {
        anchors.centerIn: parent
        visible: row.iconSource === ""
        text: row.glyph
        color: row.selected ? Theme.accent : Theme.foreground
        font.family: Theme.iconFamily
        font.pixelSize: UiStyle.iconSize
      }

      Image {
        anchors.fill: parent
        visible: row.iconSource !== ""
        source: row.iconSource
        sourceSize: Qt.size(36, 36)
        fillMode: Image.PreserveAspectFit
        asynchronous: true
      }
    }

    Column {
      width: parent.width - icon.width - trailingBox.width - (icon.visible ? content.spacing : 0) - (trailingBox.width > 0 ? content.spacing : 0)
      anchors.verticalCenter: parent.verticalCenter

      Text {
        width: parent.width
        text: row.text
        textFormat: Text.PlainText
        color: row.selected ? Theme.accent : Theme.foreground
        font.family: Theme.fontFamily
        font.pixelSize: UiStyle.fontBody
        elide: Text.ElideRight
      }

      Text {
        visible: row.detail !== ""
        width: parent.width
        text: row.detail
        textFormat: Text.PlainText
        color: Theme.muted
        font.family: Theme.fontFamily
        font.pixelSize: UiStyle.fontSmall
        elide: Text.ElideRight
      }
    }

    Item {
      id: trailingBox
      width: Math.max(trailingText.visible ? trailingText.implicitWidth : 0, trailingLoader.implicitWidth)
      height: Math.max(trailingText.implicitHeight, trailingLoader.implicitHeight)
      anchors.verticalCenter: parent.verticalCenter

      Text {
        id: trailingText
        visible: row.trailing !== "" && !row.trailingControl
        anchors.right: parent.right
        anchors.verticalCenter: parent.verticalCenter
        text: row.trailing
        textFormat: Text.PlainText
        color: Theme.muted
        font.family: Theme.fontFamily
        font.pixelSize: UiStyle.fontBody - 1
      }

      Loader {
        id: trailingLoader
        anchors.right: parent.right
        anchors.verticalCenter: parent.verticalCenter
        sourceComponent: row.trailingControl
      }
    }
  }
}
