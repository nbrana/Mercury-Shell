pragma ComponentBehavior: Bound

import QtQuick
import qs.Commons
import qs.Ui as Ui

// The display panel's arrangement map: one box per display, to scale, the shown one in the
// accent. Drag a box to move that display (it snaps against the side of another, see
// Model.dropDisplay); click picks it; right click asks to rotate it. A panel row: h/l move the
// shown display left/right of the others (Shift+J/K below/above, handled by the panel).
// API: rects ([{ name, x, y, w, h }]), currentName, movable, mirrorTargets ({ name: source }),
//   busy, hasCursor, panelFocusable (movable), ownerPanel, hovered (read-only).
// Signals: picked(name), dropped(name, x, y, snap) (layout coordinates), placeRequested(side),
//   rotateRequested(name).
Item {
  id: map

  property var rects: []
  property string currentName: ""
  property bool movable: false
  property var mirrorTargets: ({})
  property bool busy: false
  property bool hasCursor: false
  readonly property bool panelFocusable: map.movable
  property var ownerPanel: null
  readonly property bool hovered: hover.hovered

  signal picked(string name)
  signal dropped(string name, real x, real y, real snap)
  signal placeRequested(string side)
  signal rotateRequested(string name)

  function panelAdjust(step) {
    map.placeRequested(step < 0 ? "left" : "right")
  }

  onParentChanged: if (!map.ownerPanel) map.ownerPanel = Ui.PanelRegistry.panelFor(map)
  Component.onCompleted: if (!map.ownerPanel) map.ownerPanel = Ui.PanelRegistry.panelFor(map)

  readonly property var bounds: {
    var b = { x: Infinity, y: Infinity }
    var right = -Infinity
    var bottom = -Infinity
    for (var i = 0; i < map.rects.length; i++) {
      b.x = Math.min(b.x, map.rects[i].x)
      b.y = Math.min(b.y, map.rects[i].y)
      right = Math.max(right, map.rects[i].x + map.rects[i].w)
      bottom = Math.max(bottom, map.rects[i].y + map.rects[i].h)
    }
    if (map.rects.length === 0) return { x: 0, y: 0, w: 1, h: 1 }
    b.w = Math.max(1, right - b.x)
    b.h = Math.max(1, bottom - b.y)
    return b
  }
  // Room either side for a display dragged past the edge, and no taller than a few rows.
  readonly property real ratio: Math.min(map.width * 0.7 / map.bounds.w, Ui.UiStyle.space(96) / map.bounds.h)
  readonly property real offsetX: (map.width - map.bounds.w * map.ratio) / 2
  readonly property real offsetY: (map.height - map.bounds.h * map.ratio) / 2

  implicitHeight: map.bounds.h * map.ratio + Ui.UiStyle.space(16)

  Ui.CursorSurface {
    anchors.fill: parent
    hasCursor: map.hasCursor
  }

  HoverHandler {
    id: hover
    onPointChanged: {
      if (hovered && map.movable && map.ownerPanel) map.ownerPanel.hoverRow(map, { x: point.position.x, y: point.position.y })
    }
  }

  Repeater {
    model: map.rects

    delegate: Rectangle {
      id: box

      required property var modelData
      readonly property bool isCurrent: box.modelData.name === map.currentName
      readonly property string mirrorOf: map.mirrorTargets[box.modelData.name] || ""
      property real dragX: 0
      property real dragY: 0
      property real pressX: 0
      property real pressY: 0
      readonly property bool dragging: box.dragX !== 0 || box.dragY !== 0

      x: map.offsetX + (box.modelData.x - map.bounds.x) * map.ratio + box.dragX
      y: map.offsetY + (box.modelData.y - map.bounds.y) * map.ratio + box.dragY
      width: Math.max(4, box.modelData.w * map.ratio - 2)
      height: Math.max(4, box.modelData.h * map.ratio - 2)
      z: box.dragging ? 1 : 0
      radius: Math.min(Theme.radius, Ui.UiStyle.space(3))
      color: box.isCurrent ? Util.mix(Theme.background, Theme.accent, 0.22) : Util.mix(Theme.background, Theme.foreground, 0.08)
      border.width: box.isCurrent && map.hasCursor ? 2 : 1
      border.color: box.isCurrent ? Theme.accent : Ui.UiStyle.normalBorder

      Column {
        anchors.centerIn: parent
        width: parent.width - Ui.UiStyle.space(6)

        Text {
          width: parent.width
          horizontalAlignment: Text.AlignHCenter
          text: box.modelData.name
          textFormat: Text.PlainText
          elide: Text.ElideRight
          color: Theme.foreground
          font.family: Theme.fontFamily
          font.pixelSize: Ui.UiStyle.fontSmall
          font.bold: box.isCurrent
        }

        Text {
          visible: box.mirrorOf !== ""
          width: parent.width
          horizontalAlignment: Text.AlignHCenter
          text: "mirrors " + box.mirrorOf
          textFormat: Text.PlainText
          elide: Text.ElideRight
          color: Theme.muted
          font.family: Theme.fontFamily
          font.pixelSize: Ui.UiStyle.fontSmall
        }
      }

      MouseArea {
        readonly property bool canDrag: map.movable && !map.busy
        anchors.fill: parent
        hoverEnabled: true
        preventStealing: true
        acceptedButtons: Qt.LeftButton | Qt.RightButton
        cursorShape: !canDrag ? Qt.PointingHandCursor : (pressed ? Qt.ClosedHandCursor : Qt.OpenHandCursor)

        onPressed: (mouse) => {
          if (mouse.button === Qt.RightButton) {
            map.rotateRequested(box.modelData.name)
            return
          }
          var point = mapToItem(map, mouse.x, mouse.y)
          box.pressX = point.x
          box.pressY = point.y
        }
        onPositionChanged: (mouse) => {
          if (map.movable && map.ownerPanel) map.ownerPanel.hoverRow(map, mouse)
          if (!canDrag || !(pressedButtons & Qt.LeftButton)) return
          var point = mapToItem(map, mouse.x, mouse.y)
          box.dragX = point.x - box.pressX
          box.dragY = point.y - box.pressY
        }
        onReleased: (mouse) => {
          if (mouse.button === Qt.RightButton) return
          var name = box.modelData.name
          var moved = Math.abs(box.dragX) + Math.abs(box.dragY) > 3
          // Back into layout space; snap within about 8 map pixels.
          var lx = map.bounds.x + (box.x - map.offsetX) / map.ratio
          var ly = map.bounds.y + (box.y - map.offsetY) / map.ratio
          box.dragX = 0
          box.dragY = 0
          if (moved) map.dropped(name, lx, ly, Ui.UiStyle.space(8) / map.ratio)
          else map.picked(name)
        }
        onCanceled: {
          box.dragX = 0
          box.dragY = 0
        }
      }
    }
  }
}
