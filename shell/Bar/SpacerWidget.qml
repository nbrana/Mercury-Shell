// Empty space on the bar (Omarchy's spacer). Setting: size, in pixels along the bar
// (default 12; 0 hides it).

import QtQuick
import qs.Commons

Item {
  id: root

  property var bar: null
  property var settings: ({})
  property int orientation: Qt.Horizontal

  readonly property int span: root.settings && root.settings.size !== undefined ? Math.max(0, Number(root.settings.size) || 0) : 12
  readonly property int thickness: root.bar && root.bar.thickness ? root.bar.thickness : Theme.barHeight

  visible: root.span > 0
  implicitWidth: root.orientation === Qt.Vertical ? root.thickness : root.span
  implicitHeight: root.orientation === Qt.Vertical ? root.span : root.thickness
}
