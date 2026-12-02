import QtQuick
import qs.Commons

// A 0 to 1 slider with a label on the left and a percentage on the right. Dragging
// or clicking the track sets the value and emits moved(value) for the user's
// changes only, so the owner's binding is not overwritten by its own updates.
Item {
  id: slider

  property string label: ""
  property real value: 0
  signal moved(real value)

  implicitWidth: 300
  implicitHeight: 24

  function setFrom(x) {
    var v = Math.max(0, Math.min(1, x / track.width))
    slider.moved(v)
  }

  Text {
    id: name
    anchors.left: parent.left
    anchors.verticalCenter: parent.verticalCenter
    width: 72
    text: slider.label
    elide: Text.ElideRight
    color: Theme.muted
    font.family: Theme.fontFamily
    font.pixelSize: Theme.fontSize
  }

  Text {
    id: readout
    anchors.right: parent.right
    anchors.verticalCenter: parent.verticalCenter
    width: 40
    horizontalAlignment: Text.AlignRight
    text: Math.round(slider.value * 100) + "%"
    color: Theme.foreground
    font.family: Theme.fontFamily
    font.pixelSize: Theme.fontSize
  }

  Rectangle {
    id: track
    anchors.left: name.right
    anchors.leftMargin: 8
    anchors.right: readout.left
    anchors.rightMargin: 8
    anchors.verticalCenter: parent.verticalCenter
    height: 6
    radius: 3
    color: Theme.surface

    Rectangle {
      width: track.width * Math.max(0, Math.min(1, slider.value))
      height: parent.height
      radius: 3
      color: slider.enabled ? Theme.accent : Theme.overlay
    }

    MouseArea {
      anchors.fill: parent
      anchors.margins: -8
      preventStealing: true
      onPressed: (mouse) => slider.setFrom(mouse.x - 8)
      onPositionChanged: (mouse) => {
        if (pressed) slider.setFrom(mouse.x - 8)
      }
    }
  }
}
