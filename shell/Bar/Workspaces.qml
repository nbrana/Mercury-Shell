import QtQuick
import qs.Commons
import qs.Services

// Workspace numbers for one monitor. Click a number to focus it.
Row {
  id: workspaces

  property string outputName: ""
  // The owning bar, set by WidgetSlot. Unused here, but WidgetSlot sets it on every widget.
  property var bar: null

  spacing: 4

  readonly property var shown: {
    var list = Niri.workspaces.filter(function(w) { return w.output === workspaces.outputName })
    list.sort(function(a, b) { return a.idx - b.idx })
    return list
  }

  Repeater {
    model: workspaces.shown

    Rectangle {
      id: chip

      required property var modelData

      width: label.implicitWidth + 14
      height: 22
      radius: 4
      color: chip.modelData.isActive ? Theme.accent : (chip.modelData.isUrgent ? Theme.urgent : "transparent")

      Text {
        id: label
        anchors.centerIn: parent
        text: chip.modelData.idx
        color: chip.modelData.isActive ? Theme.background : Theme.foreground
        font.family: Theme.fontFamily
        font.pixelSize: Theme.fontSize
      }

      MouseArea {
        anchors.fill: parent
        onClicked: Niri.focusWorkspace(chip.modelData)
      }
    }
  }
}
