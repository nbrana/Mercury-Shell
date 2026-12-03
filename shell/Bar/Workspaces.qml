// Workspace numbers for one monitor (Omarchy's workspaces widget, on niri's dynamic
// workspaces). Left click focuses a workspace on this monitor. The wheel steps to the
// next or previous workspace, one per notch (touchpad deltas add up), clamped at the
// ends. Empty workspaces are dimmed, the active one is filled, urgent ones are red.
// niri's trailing empty workspace and named helper workspaces (`settings.hidden`,
// default minimized, scratch and console) are left out unless they are active.
// A vertical bar stacks the numbers.

pragma ComponentBehavior: Bound

import QtQuick
import qs.Commons
import qs.Services
import qs.Ui

Item {
  id: workspaces

  property string outputName: ""
  property var bar: null
  property var settings: ({})
  property int orientation: Qt.Horizontal

  readonly property bool vertical: workspaces.orientation === Qt.Vertical
  readonly property var hiddenNames: Array.isArray(workspaces.settings.hidden) ? workspaces.settings.hidden : ["minimized", "scratch", "console"]
  readonly property int thickness: workspaces.bar && workspaces.bar.thickness ? workspaces.bar.thickness : Theme.barHeight
  property real wheelAccumulator: 0

  readonly property var shown: {
    var list = Niri.workspaces.filter(function(w) { return w.output === workspaces.outputName })
    list.sort(function(a, b) { return a.idx - b.idx })
    var hidden = workspaces.hiddenNames
    var out = []
    for (let i = 0; i < list.length; i++) {
      let w = list[i]
      let empty = w.activeWindowId === null
      if (!w.isActive && w.name !== "" && hidden.indexOf(w.name) !== -1) continue
      // niri always keeps one empty workspace at the end; Omarchy shows no such slot.
      if (!w.isActive && empty && i === list.length - 1 && list.length > 1) continue
      out.push(w)
    }
    return out
  }

  function scroll(delta) {
    delta = Math.max(-120, Math.min(120, delta))
    if (workspaces.wheelAccumulator * delta < 0) workspaces.wheelAccumulator = 0
    var total = workspaces.wheelAccumulator + delta
    var steps = total < 0 ? Math.ceil(total / 120) : Math.floor(total / 120)
    workspaces.wheelAccumulator = total - steps * 120
    if (steps === 0) return
    var list = workspaces.shown
    var index = -1
    for (let i = 0; i < list.length; i++) {
      if (list[i].isActive) index = i
    }
    if (index < 0) return
    var target = Math.max(0, Math.min(list.length - 1, index - steps))
    if (target !== index) Niri.focusWorkspace(list[target])
  }

  implicitWidth: grid.implicitWidth + (workspaces.vertical ? 0 : UiStyle.space(2))
  implicitHeight: grid.implicitHeight

  Grid {
    id: grid
    anchors.centerIn: parent
    columns: workspaces.vertical ? 1 : Math.max(1, workspaces.shown.length)
    columnSpacing: UiStyle.space(2)
    rowSpacing: UiStyle.space(2)

    Repeater {
      model: workspaces.shown

      Rectangle {
        id: chip

        required property var modelData

        readonly property bool occupied: chip.modelData.activeWindowId !== null
        readonly property string label: chip.modelData.name !== "" ? chip.modelData.name.substring(0, workspaces.vertical ? 2 : 8) : String(chip.modelData.idx)

        width: workspaces.vertical ? Math.max(UiStyle.space(20), workspaces.thickness - UiStyle.space(8)) : Math.max(UiStyle.space(20), labelText.implicitWidth + UiStyle.space(12))
        height: workspaces.vertical ? UiStyle.space(22) : Math.max(UiStyle.space(20), Math.min(UiStyle.space(22), workspaces.thickness - UiStyle.space(8)))
        radius: 4
        color: chip.modelData.isActive ? Theme.accent
          : chip.modelData.isUrgent ? Theme.urgent
          : area.containsMouse ? Theme.surface
          : "transparent"
        opacity: chip.occupied || chip.modelData.isActive || chip.modelData.isUrgent ? 1 : 0.5

        Text {
          id: labelText
          anchors.centerIn: parent
          text: chip.label
          textFormat: Text.PlainText
          color: chip.modelData.isActive || chip.modelData.isUrgent ? Theme.background : Theme.foreground
          font.family: Theme.fontFamily
          font.pixelSize: Theme.fontSize
        }

        MouseArea {
          id: area
          anchors.fill: parent
          hoverEnabled: true
          cursorShape: Qt.PointingHandCursor
          onClicked: Niri.focusWorkspace(chip.modelData)
        }
      }
    }
  }

  // Over the whole widget, so the gaps between numbers scroll too.
  WheelHandler {
    acceptedDevices: PointerDevice.Mouse | PointerDevice.TouchPad
    onWheel: (event) => workspaces.scroll(event.angleDelta.y !== 0 ? event.angleDelta.y : event.angleDelta.x)
  }
}
