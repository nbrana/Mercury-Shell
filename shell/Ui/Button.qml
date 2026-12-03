import QtQuick
import qs.Commons

// The button: one component for every clickable labelled thing. States paint in
// priority order: pressed, Tab focus, cursor/hover, selected, active, idle.
// API: text, iconText (Nerd Font glyph), tooltipText, selected, active, hasCursor,
//   focusable (Tab stop; Enter/Space click), bordered, foreground, background, accent,
//   fontFamily, fontSize, iconSize, iconRotation, iconSpinning, horizontalPadding,
//   verticalPadding, leftAlign, panelFocusable (false: set true to make the button a
//   row of the panel's keyboard cursor), ownerPanel, hot (read-only).
// Signals: clicked(), rightClicked(), hovered(bool).
Rectangle {
  id: root

  property string text: ""
  property string iconText: ""
  property string tooltipText: ""
  property bool selected: false
  property bool active: false
  property bool hasCursor: false
  property bool focusable: false
  property bool bordered: false
  property color foreground: Theme.foreground
  property color background: "transparent"
  property color accent: Theme.accent
  property string fontFamily: Theme.fontFamily
  property real fontSize: UiStyle.fontBody
  property real iconSize: UiStyle.iconSize
  property real iconRotation: 0
  property bool iconSpinning: false
  property real horizontalPadding: UiStyle.space(10)
  property real verticalPadding: UiStyle.space(5)
  property bool leftAlign: false
  property bool panelFocusable: false
  property var ownerPanel: null

  signal clicked()
  signal rightClicked()
  signal hovered(bool isHovered)

  function panelActivate(modifiers) {
    if (root.enabled) root.clicked()
  }

  readonly property bool hot: mouseArea.containsMouse || root.hasCursor
  readonly property bool focusRing: root.focusable && root.activeFocus

  activeFocusOnTab: root.focusable
  Keys.onReturnPressed: if (root.focusable) root.clicked()
  Keys.onEnterPressed: if (root.focusable) root.clicked()
  Keys.onSpacePressed: if (root.focusable) root.clicked()

  implicitWidth: (root.iconText !== "" ? iconGlyph.implicitWidth : 0)
    + (root.iconText !== "" && root.text !== "" ? row.spacing : 0)
    + (root.text !== "" ? label.implicitWidth : 0)
    + root.horizontalPadding * 2 + 2
  implicitHeight: row.implicitHeight + root.verticalPadding * 2 + 2
  radius: Theme.radius - 2
  opacity: root.enabled ? 1 : 0.5

  color: mouseArea.pressed ? UiStyle.pressedFill
    : root.focusRing ? UiStyle.focusFill
    : root.hot ? UiStyle.hoverFill
    : (root.selected || root.active) ? UiStyle.selectedFill
    : root.background
  border.width: (root.focusRing || root.hot || root.bordered || root.selected) ? UiStyle.borderWidth : 0
  border.color: root.focusRing ? UiStyle.focusBorder
    : root.hot ? UiStyle.hoverBorder
    : root.selected ? root.accent
    : UiStyle.normalBorder

  Behavior on color {
    ColorAnimation { duration: UiStyle.duration(120) }
  }

  scale: mouseArea.pressed ? 0.97 : 1
  Behavior on scale {
    NumberAnimation { duration: UiStyle.duration(140); easing.type: Easing.OutCubic }
  }

  Row {
    id: row
    anchors.verticalCenter: parent.verticalCenter
    anchors.left: root.leftAlign ? parent.left : undefined
    anchors.leftMargin: root.leftAlign ? root.horizontalPadding + 1 : 0
    anchors.horizontalCenter: root.leftAlign ? undefined : parent.horizontalCenter
    spacing: UiStyle.gapSm + 2

    Text {
      id: iconGlyph
      visible: root.iconText !== ""
      text: root.iconText
      textFormat: Text.PlainText
      color: root.selected ? root.accent : root.foreground
      font.family: Theme.iconFamily
      font.pixelSize: root.iconSize
      rotation: root.iconSpinning ? 0 : root.iconRotation
      anchors.verticalCenter: parent.verticalCenter

      RotationAnimation on rotation {
        from: 0
        to: 360
        duration: 900
        loops: Animation.Infinite
        running: root.iconSpinning && !UiStyle.reduceMotion
      }
    }

    Text {
      id: label
      visible: root.text !== ""
      text: root.text
      textFormat: Text.PlainText
      color: root.selected ? root.accent : root.foreground
      font.family: root.fontFamily
      font.pixelSize: root.fontSize
      font.bold: root.selected
      width: Math.max(0, Math.min(implicitWidth, root.width - root.horizontalPadding * 2 - 2
        - (iconGlyph.visible ? iconGlyph.implicitWidth + row.spacing : 0)))
      elide: Text.ElideRight
      anchors.verticalCenter: parent.verticalCenter
    }
  }

  MouseArea {
    id: mouseArea
    anchors.fill: parent
    scale: 1 / root.scale
    enabled: root.enabled
    hoverEnabled: true
    cursorShape: Qt.PointingHandCursor
    acceptedButtons: Qt.LeftButton | Qt.RightButton
    onContainsMouseChanged: root.hovered(containsMouse)
    onPositionChanged: (mouse) => {
      if (root.panelFocusable && root.ownerPanel) root.ownerPanel.hoverRow(root, mouse)
    }
    onClicked: (mouse) => {
      if (root.focusable) root.forceActiveFocus()
      if (mouse.button === Qt.RightButton) root.rightClicked()
      else root.clicked()
    }
  }

  ToolTip {
    visible: root.tooltipText !== "" && mouseArea.containsMouse
    text: root.tooltipText
  }

  Component.onCompleted: if (!root.ownerPanel) root.ownerPanel = PanelRegistry.panelFor(root)
}
