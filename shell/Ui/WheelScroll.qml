import QtQuick

// Mouse-wheel and touchpad scrolling for a Flickable/ListView in a popup, in whole
// rows. Resets `gate` before moving so rows sliding under a still pointer do not steal
// the hover cursor.
// API: flickable (required), stepHeight (px per wheel notch row, 3 rows per notch),
//   gate (a PointerMoveGate, optional), touchpadFactor.
WheelHandler {
  id: root

  required property Flickable flickable
  property real stepHeight: UiStyle.popupRowHeight
  property PointerMoveGate gate: null
  property real touchpadFactor: 1

  acceptedDevices: PointerDevice.Mouse | PointerDevice.TouchPad
  target: null

  onWheel: (event) => {
    var f = root.flickable
    var delta = event.pixelDelta.y * root.touchpadFactor || event.angleDelta.y / 120 * root.stepHeight * 3
    if (delta === 0) {
      event.accepted = false
      return
    }
    var bottom = f.originY + Math.max(0, f.contentHeight - f.height)
    var next = Math.max(f.originY, Math.min(bottom, f.contentY - delta))
    if (next !== f.contentY) {
      if (root.gate) root.gate.reset()
      f.contentY = next
    }
    event.accepted = true
  }
}
