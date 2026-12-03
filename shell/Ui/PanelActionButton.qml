import QtQuick
import qs.Commons

// Small square icon button for inline actions at the right edge of panel rows (forget
// network, unpair, refresh).
// API: iconText (glyph), iconSource (image instead of the glyph), tooltipText,
//   foreground, hoverColor (Theme.urgent for destructive actions), fontSize, size,
//   spinning (rotates the glyph while busy), focusable (Tab stop), hasCursor (paint as
//   hovered), bordered, outlined (accent outline instead of a fill when lit),
//   panelFocusable (false; set true when the button itself is a panel cursor row),
//   ownerPanel, enabled.
// Signals: clicked(), hovered(bool).
Rectangle {
  id: root

  property string iconText: ""
  property string iconSource: ""
  property string tooltipText: ""
  property color foreground: Theme.foreground
  property color hoverColor: root.foreground
  property real fontSize: UiStyle.iconSize
  property real size: (Math.round(Math.max(UiStyle.space(22), root.fontSize + UiStyle.gapSm * 2)) | 1)
  property bool spinning: false
  property bool focusable: false
  property bool hasCursor: false
  property bool bordered: false
  property bool outlined: false
  property bool panelFocusable: false
  property var ownerPanel: null

  signal clicked()
  signal hovered(bool isHovered)

  function panelActivate(modifiers) {
    if (root.enabled) root.clicked()
  }

  readonly property bool focusRing: root.focusable && root.activeFocus
  readonly property bool hot: (mouse.containsMouse || root.hasCursor) && root.enabled

  activeFocusOnTab: root.focusable
  Keys.onReturnPressed: if (root.focusable) root.clicked()
  Keys.onEnterPressed: if (root.focusable) root.clicked()
  Keys.onSpacePressed: if (root.focusable) root.clicked()

  implicitWidth: root.size
  implicitHeight: root.size
  radius: Theme.radius - 2
  color: root.focusRing ? UiStyle.focusFill
    : (root.hot && !root.outlined ? Util.alpha(root.hoverColor, 0.14) : "transparent")
  border.width: (root.focusRing || (root.hot && (root.outlined || root.bordered)) || root.bordered) ? UiStyle.borderWidth : 0
  border.color: root.focusRing ? UiStyle.focusBorder
    : (root.hot && root.outlined ? Theme.accent : (root.hot ? Util.alpha(root.hoverColor, 0.4) : UiStyle.normalBorder))

  Behavior on color {
    ColorAnimation { duration: UiStyle.duration(60) }
  }

  Image {
    visible: root.iconSource !== ""
    anchors.centerIn: parent
    width: Math.round(root.fontSize * 1.15)
    height: width
    sourceSize: Qt.size(width * 2, height * 2)
    source: root.iconSource
    fillMode: Image.PreserveAspectFit
    smooth: true
    opacity: root.enabled ? 1 : 0.5
  }

  Text {
    id: glyph
    visible: root.iconSource === ""
    x: Math.round((root.width - width) / 2)
    y: Math.round((root.height - height) / 2)
    text: root.iconText
    textFormat: Text.PlainText
    color: !root.enabled ? Theme.overlay : (root.hot ? (root.outlined ? Theme.accent : root.hoverColor) : root.foreground)
    font.family: Theme.iconFamily
    font.pixelSize: root.fontSize

    RotationAnimation on rotation {
      running: root.spinning && !UiStyle.reduceMotion
      from: 0
      to: 360
      duration: 900
      loops: Animation.Infinite
      onRunningChanged: if (!running) glyph.rotation = 0
    }
  }

  MouseArea {
    id: mouse
    anchors.fill: parent
    hoverEnabled: true
    enabled: root.enabled
    cursorShape: root.enabled ? Qt.PointingHandCursor : Qt.ArrowCursor
    onContainsMouseChanged: root.hovered(containsMouse)
    onPositionChanged: (m) => {
      if (root.panelFocusable && root.ownerPanel) root.ownerPanel.hoverRow(root, m)
    }
    onClicked: {
      if (root.focusable) root.forceActiveFocus()
      root.clicked()
    }
  }

  ToolTip {
    visible: root.tooltipText !== "" && mouse.containsMouse
    text: root.tooltipText
  }

  Component.onCompleted: if (!root.ownerPanel) root.ownerPanel = PanelRegistry.panelFor(root)
}
