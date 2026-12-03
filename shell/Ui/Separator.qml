import QtQuick
import qs.Commons

// 1px horizontal rule between panel sections (vertical: true for a vertical rule).
// API: foreground (tint, Theme.foreground), strength (alpha, 0.12), vertical.
Rectangle {
  id: root

  property color foreground: Theme.foreground
  property real strength: 0.12
  property bool vertical: false

  width: root.vertical ? 1 : (parent ? parent.width : implicitWidth)
  height: root.vertical ? (parent ? parent.height : implicitHeight) : 1
  implicitWidth: root.vertical ? 1 : 100
  implicitHeight: root.vertical ? 100 : 1
  color: Util.alpha(root.foreground, root.strength)
}
