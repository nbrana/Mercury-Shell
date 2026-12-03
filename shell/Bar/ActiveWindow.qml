// Title of the focused window, hidden when there is none and on vertical bars. Port of
// omarchy/shell/plugins/bar/widgets/ActiveWindow.qml; the window comes from niri
// (Niri.focusedWindow). Left click focuses it, middle or right click closes it.
// Setting: maxWidth (px, default 280). A full title shows as a tooltip on hover.

import QtQuick
import qs.Commons
import qs.Services

Item {
  id: root

  property var bar: null
  property var settings: ({})
  property int orientation: Qt.Horizontal

  readonly property var window: Niri.focusedWindow
  readonly property string title: root.window ? String(root.window.title || root.window.appId || "") : ""
  readonly property int maxLabelWidth: Number(root.settings.maxWidth) > 0 ? Number(root.settings.maxWidth) : 280
  readonly property bool shown: root.title !== "" && root.orientation !== Qt.Vertical

  visible: root.shown
  implicitWidth: root.shown ? Math.min(root.maxLabelWidth, label.implicitWidth) + 16 : 0
  implicitHeight: root.shown ? (root.bar && root.bar.thickness ? root.bar.thickness : Theme.barHeight) : 0

  Behavior on implicitWidth {
    NumberAnimation { duration: 180; easing.type: Easing.OutCubic }
  }

  Item {
    anchors.fill: parent
    anchors.leftMargin: 8
    anchors.rightMargin: 8
    clip: true

    Text {
      id: label
      anchors.verticalCenter: parent.verticalCenter
      anchors.left: parent.left
      width: parent.width
      text: root.title
      textFormat: Text.PlainText
      color: Theme.foreground
      opacity: 0.85
      font.family: Theme.fontFamily
      font.pixelSize: Theme.fontSize
      elide: Text.ElideRight
    }
  }

  MouseArea {
    id: area
    anchors.fill: parent
    hoverEnabled: true
    cursorShape: Qt.PointingHandCursor
    acceptedButtons: Qt.LeftButton | Qt.MiddleButton | Qt.RightButton

    onClicked: (mouse) => {
      var w = root.window
      if (!w) return
      if (mouse.button === Qt.LeftButton) Niri.focusWindow(w.id)
      else Niri.closeWindow(w.id)
    }
  }

  BarTooltip {
    target: root
    bar: root.bar
    text: root.title
    shown: area.containsMouse && label.truncated
  }
}
