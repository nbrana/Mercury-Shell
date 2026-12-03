import QtQuick
import qs.Commons

// One row of a small popup menu (a dock or tray right-click menu): a label, a check
// mark when `checked`, a chevron when `submenu`.
// API: text, checked, highlighted (keyboard-walked; paints like hover), submenu,
//   submenuBefore (chevron points left), hovered (read-only), contentWidth (read-only:
//   the width the label needs, for menus that size to their widest row), enabled.
// Signal: triggered() on click. The owning menu closes itself in its handler.
Rectangle {
  id: row

  property string text: ""
  property bool checked: false
  property bool highlighted: false
  property bool submenu: false
  property bool submenuBefore: false
  readonly property bool hovered: rowMouse.containsMouse
  readonly property real contentWidth: label.implicitWidth + UiStyle.space(10) * 3 + UiStyle.fontBody

  signal triggered()

  width: parent ? parent.width : 0
  height: visible ? UiStyle.popupRowHeight : 0
  radius: Theme.radius - 2
  color: (rowMouse.containsMouse || row.highlighted) && row.enabled ? UiStyle.hoverFill : "transparent"
  opacity: row.enabled ? 1 : 0.5

  Text {
    id: label
    anchors.verticalCenter: parent.verticalCenter
    anchors.left: parent.left
    anchors.leftMargin: UiStyle.space(10)
    anchors.right: mark.visible ? mark.left : parent.right
    anchors.rightMargin: UiStyle.space(10)
    text: row.text
    textFormat: Text.PlainText
    elide: Text.ElideRight
    color: Theme.foreground
    font.family: Theme.fontFamily
    font.pixelSize: UiStyle.fontBody
  }

  Text {
    id: mark
    visible: row.checked || row.submenu
    anchors.verticalCenter: parent.verticalCenter
    anchors.right: parent.right
    anchors.rightMargin: UiStyle.space(10)
    text: row.submenu ? (row.submenuBefore ? "‹" : "›") : "✓"
    color: row.submenu ? Theme.foreground : Theme.accent
    font.family: Theme.fontFamily
    font.pixelSize: UiStyle.fontBody
  }

  MouseArea {
    id: rowMouse
    anchors.fill: parent
    enabled: row.enabled
    hoverEnabled: true
    cursorShape: Qt.PointingHandCursor
    onClicked: row.triggered()
  }
}
