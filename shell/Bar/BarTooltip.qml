// Hover tooltip for a bar chip. The bar window is only as thick as the bar, so a Qt
// ToolTip would be clipped; this one is an xdg-popup hung off the chip, on the side
// of the bar that faces the screen (below a top bar, right of a left bar ...).
// API: target (the hovered item), bar (the bar window; reads bar.position), text,
//   shown (bind to the hover state), delay (ms before it appears, 500).
// Declare it inside the widget: BarTooltip { target: chip; bar: chip.bar; text: "..";
//   shown: area.containsMouse }.

pragma ComponentBehavior: Bound

import QtQuick
import Quickshell
import qs.Commons
import qs.Ui

Item {
  id: root

  property Item target: null
  property var bar: null
  property string text: ""
  property bool shown: false
  property int delay: 500

  property bool armed: false
  readonly property string position: root.bar && root.bar.position ? String(root.bar.position) : "top"
  readonly property int gap: UiStyle.gapSm
  // The side of the chip that faces into the screen.
  readonly property int edge: root.position === "bottom" ? Edges.Top
    : root.position === "left" ? Edges.Right
    : root.position === "right" ? Edges.Left
    : Edges.Bottom

  onShownChanged: {
    if (root.shown) armTimer.restart()
    else {
      armTimer.stop()
      root.armed = false
    }
  }

  Timer {
    id: armTimer
    interval: root.delay
    onTriggered: root.armed = root.shown
  }

  LazyLoader {
    active: root.armed && root.text !== "" && !!root.target && root.target.visible

    PopupWindow {
      id: popup

      anchor.item: root.target
      anchor.edges: root.edge
      anchor.gravity: root.edge
      visible: true
      color: "transparent"
      implicitWidth: card.width + (root.position === "left" || root.position === "right" ? root.gap : 0)
      implicitHeight: card.height + (root.position === "top" || root.position === "bottom" ? root.gap : 0)

      Rectangle {
        id: card
        x: root.position === "left" ? root.gap : 0
        y: root.position === "top" ? root.gap : 0
        width: Math.min(label.implicitWidth, UiStyle.space(360)) + UiStyle.gapMd * 2
        height: label.implicitHeight + UiStyle.gapSm * 2
        radius: Theme.radius - 2
        color: Theme.background
        border.color: Theme.overlay
        border.width: UiStyle.borderWidth

        Text {
          id: label
          anchors.centerIn: parent
          width: Math.min(implicitWidth, UiStyle.space(360))
          text: root.text
          textFormat: Text.PlainText
          wrapMode: Text.Wrap
          color: Theme.foreground
          font.family: Theme.fontFamily
          font.pixelSize: UiStyle.fontSmall
        }
      }
    }
  }
}
