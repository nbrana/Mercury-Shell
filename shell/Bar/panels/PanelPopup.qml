import QtQuick
import Quickshell
import qs.Commons
import qs.Ui

// Popup below a bar chip, shared by every status panel. It is open while
// bar.activePanel equals panelId. The compositor closes it on a click outside, and
// that clears activePanel. Panel rows go in the default slot.
PopupWindow {
  id: popup

  required property var bar
  required property var anchorItem
  required property string panelId
  property string title: ""

  default property alias body: content.data

  visible: !!popup.bar && popup.bar.activePanel === popup.panelId
  grabFocus: true
  color: "transparent"
  implicitWidth: 340
  implicitHeight: column.implicitHeight + 24

  anchor.window: popup.bar
  anchor.item: popup.anchorItem
  anchor.edges: Edges.Bottom
  anchor.gravity: Edges.Bottom
  anchor.adjustment: PopupAdjustment.SlideX

  onClosed: {
    if (popup.bar && popup.bar.activePanel === popup.panelId) popup.bar.activePanel = ""
  }

  Card {
    anchors.fill: parent

    Column {
      id: column
      anchors.fill: parent
      anchors.margins: 12
      spacing: 8

      Text {
        visible: popup.title !== ""
        text: popup.title
        color: Theme.foreground
        font.family: Theme.fontFamily
        font.pixelSize: Theme.fontSize + 2
        font.bold: true
      }

      Column {
        id: content
        width: parent.width
        spacing: 6
      }
    }
  }
}
