import QtQuick
import qs.Commons

// Bare on/off switch: a track with a sliding knob, no label. The caller owns the value:
// bind `checked` to real state and flip it in onToggled.
// API: checked, busy (operation in flight: clicks ignored), interactive (false when a
//   surrounding row owns the click), hasCursor (panel cursor), cursorRing (draw the
//   cursor ring outside the track; follows interactive), rounded (pill vs square;
//   follows Theme.radius), trackHeight, trackWidth, foreground, accent, containsMouse,
//   hot, panelFocusable (false; set true to make the switch itself a panel row),
//   ownerPanel.
// Signals: toggled(), hovered(bool).
Item {
  id: root

  property bool checked: false
  property bool busy: false
  property bool interactive: true
  property bool hasCursor: false
  property bool cursorRing: root.interactive
  property bool rounded: Theme.radius > 0
  property color foreground: Theme.foreground
  property color accent: Theme.accent
  property int trackHeight: UiStyle.space(20)
  property int trackWidth: Math.round(root.trackHeight * 1.8)
  property bool panelFocusable: false
  property var ownerPanel: null

  signal toggled()
  signal hovered(bool isHovered)

  readonly property alias containsMouse: mouse.containsMouse
  readonly property bool hot: root.hasCursor || mouse.containsMouse
  readonly property int pad: root.cursorRing ? UiStyle.space(4) : 0
  readonly property int knobInset: Math.max(2, Math.round(root.trackHeight * 0.14))
  readonly property int knobSize: Math.max(4, root.trackHeight - root.knobInset * 2)

  function panelActivate(modifiers) {
    if (!root.busy) root.toggled()
  }

  implicitWidth: root.trackWidth + root.pad * 2
  implicitHeight: root.trackHeight + root.pad * 2
  opacity: root.enabled ? 1 : 0.5

  Rectangle {
    anchors.fill: parent
    visible: root.cursorRing && root.hot
    color: "transparent"
    radius: Theme.radius
    border.width: UiStyle.borderWidth
    border.color: UiStyle.hoverBorder
  }

  Rectangle {
    id: track
    width: root.trackWidth
    height: root.trackHeight
    anchors.centerIn: parent
    radius: root.rounded ? height / 2 : 2
    color: root.checked ? Util.alpha(root.accent, 0.35) : UiStyle.normalFill
    border.width: UiStyle.borderWidth
    border.color: root.checked ? root.accent : UiStyle.normalBorder

    Behavior on color {
      ColorAnimation { duration: UiStyle.duration(120) }
    }

    Rectangle {
      width: root.knobSize
      height: root.knobSize
      radius: root.rounded ? height / 2 : 1
      x: root.checked ? track.width - width - root.knobInset : root.knobInset
      y: root.knobInset
      color: root.checked ? root.accent : Theme.muted
      opacity: root.busy ? 0.6 : 1

      Behavior on x {
        NumberAnimation { duration: UiStyle.duration(120); easing.type: Easing.OutCubic }
      }
      Behavior on color {
        ColorAnimation { duration: UiStyle.duration(120) }
      }
    }
  }

  MouseArea {
    id: mouse
    anchors.fill: parent
    enabled: root.interactive && root.enabled
    hoverEnabled: true
    cursorShape: root.busy ? Qt.BusyCursor : Qt.PointingHandCursor
    onContainsMouseChanged: root.hovered(containsMouse)
    onPositionChanged: (m) => {
      if (root.panelFocusable && root.ownerPanel) root.ownerPanel.hoverRow(root, m)
    }
    onClicked: if (!root.busy) root.toggled()
  }

  Component.onCompleted: if (!root.ownerPanel) root.ownerPanel = PanelRegistry.panelFor(root)
}
