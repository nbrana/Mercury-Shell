pragma ComponentBehavior: Bound

import QtQuick
import Quickshell.Widgets
import qs.Commons
import qs.Ui

// The menu's list rows, in Omarchy's look: tall rows, a wide icon column, a medium-weight
// label, a quiet chevron for submenus and a ✓ for the current choice. The cursor row is a
// faint tint with accent text. A second line (`sub`) shows while searching, or always in
// views that need it (`alwaysDetail`: keybindings, picks). Each row is an object with: label,
// sub (second line), icon (a glyph) or image (a file path, drawn instead of the glyph), hint
// (dim text at the right), key (accent text at the right, for keybindings), check (a ✓ at the
// right), disabled (dimmed; Menu.qml keeps the cursor off it) and marked (picked in a
// multi-select: a filled bar at the left). Hover (real pointer movement only) and click
// report the row index; the cursor row can show a trash button when `deletable` (apps).
Item {
  id: list

  property var rows: []
  property int selected: 0
  property int maxHeight: 440
  // Show the second line on every row that has one (otherwise only while `searching`).
  property bool alwaysDetail: false
  property bool searching: false
  // Rows of this kind may be uninstalled: a trash button shows on the cursor row.
  property bool deletable: false

  readonly property int rowHeight: Math.max(UiStyle.space(46), Theme.fontSize + UiStyle.space(28))
  readonly property int detailHeight: Math.max(UiStyle.space(54), Theme.fontSize + Theme.fontSize + UiStyle.space(22))
  readonly property bool detailShown: list.alwaysDetail || list.searching
  readonly property int iconColumn: UiStyle.space(36)

  signal activated(int index)
  signal hovered(int index)
  signal deleteRequested(int index)

  function resetPointer() {
    gate.reset()
  }

  implicitHeight: Math.min(view.contentHeight, maxHeight)
  height: implicitHeight

  onRowsChanged: gate.reset()
  onSelectedChanged: {
    if (selected >= 0 && selected < view.count) view.positionViewAtIndex(selected, ListView.Contain)
  }

  PointerMoveGate {
    id: gate
  }

  ListView {
    id: view

    anchors.fill: parent
    model: list.rows
    clip: true
    spacing: UiStyle.space(2)
    boundsBehavior: Flickable.StopAtBounds

    WheelHandler {
      acceptedDevices: PointerDevice.Mouse | PointerDevice.TouchPad
      target: null
      onWheel: (event) => {
        var step = list.rowHeight * 3
        var delta = event.pixelDelta.y !== 0 ? event.pixelDelta.y : (event.angleDelta.y / 120) * step
        var top = view.originY
        var bottom = Math.max(top, view.originY + view.contentHeight - view.height)
        view.contentY = Math.max(top, Math.min(bottom, view.contentY - delta))
      }
    }

    delegate: Rectangle {
      id: row

      required property var modelData
      required property int index

      readonly property bool hasCursor: row.index === list.selected
      readonly property bool hasSub: (row.modelData.sub || "") !== "" && list.detailShown
      readonly property bool hasGlyph: (row.modelData.icon || "") !== ""
      readonly property bool hasImage: !!row.modelData.image
      readonly property bool hasIcon: row.hasGlyph || row.hasImage
      readonly property color ink: row.hasCursor ? Theme.accent : Theme.foreground

      width: list.width
      height: row.hasSub ? list.detailHeight : list.rowHeight
      radius: Theme.radius
      color: row.hasCursor ? Util.alpha(Theme.foreground, 0.08) : "transparent"
      opacity: row.modelData.disabled ? 0.4 : 1

      // Multi-select mark.
      Rectangle {
        anchors.left: parent.left
        anchors.leftMargin: 2
        anchors.verticalCenter: parent.verticalCenter
        width: UiStyle.space(4)
        height: parent.height - UiStyle.space(18)
        radius: width / 2
        visible: row.modelData.marked === true
        color: Theme.accent
      }

      Icon {
        anchors.left: parent.left
        anchors.leftMargin: UiStyle.space(8)
        anchors.verticalCenter: parent.verticalCenter
        width: list.iconColumn
        horizontalAlignment: Text.AlignHCenter
        visible: row.hasGlyph && !row.hasImage
        glyph: row.modelData.icon || ""
        color: row.ink
        font.pixelSize: Theme.fontSize + 6
      }

      IconImage {
        anchors.left: parent.left
        anchors.leftMargin: UiStyle.space(8) + (list.iconColumn - width) / 2
        anchors.verticalCenter: parent.verticalCenter
        width: Theme.fontSize + 8
        height: width
        visible: row.hasImage
        source: row.modelData.image || ""
      }

      Column {
        anchors.left: parent.left
        anchors.leftMargin: row.hasIcon ? UiStyle.space(8) + list.iconColumn + UiStyle.space(6) : UiStyle.space(18)
        anchors.right: side.left
        anchors.rightMargin: UiStyle.space(6)
        anchors.verticalCenter: parent.verticalCenter
        spacing: UiStyle.space(3)

        Text {
          width: parent.width
          textFormat: Text.PlainText
          text: row.modelData.label || ""
          color: row.ink
          font.family: Theme.fontFamily
          font.pixelSize: Theme.fontSize + 2
          font.weight: Font.Medium
          elide: Text.ElideRight
        }

        Text {
          width: parent.width
          textFormat: Text.PlainText
          visible: row.hasSub
          text: row.modelData.sub || ""
          color: Theme.foreground
          opacity: 0.52
          font.family: Theme.fontFamily
          font.pixelSize: Theme.fontSize - 2
          elide: Text.ElideRight
        }
      }

      // The right edge: a keybinding, a ✓, a chevron or a hint, in that order of precedence.
      Text {
        id: side

        anchors.right: parent.right
        anchors.rightMargin: UiStyle.space(10)
        anchors.verticalCenter: parent.verticalCenter
        visible: !trash.visible
        textFormat: Text.PlainText
        text: row.modelData.key || ((row.modelData.check || row.modelData.marked) ? "✓" : "") || row.modelData.hint || ""
        color: row.modelData.key || row.modelData.check || row.modelData.marked ? Theme.accent : (row.hasCursor ? Theme.accent : Theme.foreground)
        opacity: row.modelData.key || row.modelData.check || row.modelData.marked ? 1 : 0.36
        font.family: Theme.fontFamily
        font.pixelSize: row.modelData.key ? Theme.fontSize - 1 : Theme.fontSize + 2
      }

      MouseArea {
        id: mouse

        anchors.fill: parent
        hoverEnabled: true
        cursorShape: row.modelData.disabled ? Qt.ArrowCursor : Qt.PointingHandCursor
        acceptedButtons: Qt.LeftButton
        onPositionChanged: (event) => {
          if (gate.moved(row, event)) list.hovered(row.index)
        }
        onClicked: list.activated(row.index)
      }

      // Uninstall, for app rows: shows on the cursor row under the pointer.
      PanelActionButton {
        id: trash

        anchors.right: parent.right
        anchors.rightMargin: UiStyle.space(8)
        anchors.verticalCenter: parent.verticalCenter
        visible: list.deletable && !!row.modelData.entry && row.hasCursor && !row.modelData.disabled && mouse.containsMouse
        iconText: "󰆴"
        tooltipText: "Uninstall"
        foreground: Util.alpha(Theme.accent, 0.7)
        hoverColor: Theme.urgent
        onClicked: list.deleteRequested(row.index)
      }
    }
  }

  // Fades at both edges once the list has been scrolled, so hidden rows read as hidden.
  Rectangle {
    anchors.left: parent.left
    anchors.right: parent.right
    anchors.top: parent.top
    height: Math.min(UiStyle.space(28), parent.height / 2)
    z: 5
    visible: opacity > 0
    opacity: view.contentHeight > view.height ? Math.max(0, Math.min(1, (view.contentY - view.originY) / height)) : 0
    gradient: Gradient {
      GradientStop { position: 0; color: Theme.background }
      GradientStop { position: 1; color: Util.alpha(Theme.background, 0) }
    }
  }

  Rectangle {
    anchors.left: parent.left
    anchors.right: parent.right
    anchors.bottom: parent.bottom
    height: Math.min(UiStyle.space(28), parent.height / 2)
    z: 5
    visible: opacity > 0
    opacity: view.contentHeight > view.height
      ? Math.max(0, Math.min(1, (view.originY + view.contentHeight - view.height - view.contentY) / height)) : 0
    gradient: Gradient {
      GradientStop { position: 0; color: Util.alpha(Theme.background, 0) }
      GradientStop { position: 1; color: Theme.background }
    }
  }
}
