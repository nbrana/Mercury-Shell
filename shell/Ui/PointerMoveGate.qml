import QtQuick

// Filters synthetic hover from rows that move under a still pointer (a list that
// scrolls or grows), so only real pointer movement takes the keyboard cursor.
// API: referenceItem, threshold; reset() after keyboard moves or list changes;
// moved(item, mouse) -> bool from a MouseArea's onPositionChanged;
// allowInitialSample() lets the next first sample count as movement.
QtObject {
  id: root

  property Item referenceItem: null
  property real threshold: 1
  property bool primed: false
  property bool initialSampleAllowed: false
  property real lastX: 0
  property real lastY: 0

  function reset() {
    root.primed = false
    root.initialSampleAllowed = false
  }

  function allowInitialSample() {
    root.reset()
    root.initialSampleAllowed = true
  }

  function moved(item, mouse) {
    if (!item || !mouse) {
      root.reset()
      return false
    }
    var target = root.referenceItem || item
    var point = item.mapToItem(target, mouse.x, mouse.y)
    var first = !root.primed
    var didMove = first
      ? root.initialSampleAllowed
      : Math.abs(point.x - root.lastX) > root.threshold || Math.abs(point.y - root.lastY) > root.threshold
    if (first || didMove) {
      root.lastX = point.x
      root.lastY = point.y
    }
    root.primed = true
    root.initialSampleAllowed = false
    return didMove
  }
}
