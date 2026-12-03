import QtQuick

// Key dispatcher for keyboard-driven surfaces that are not a Ui.Panel (overlays,
// custom popups): wraps content and turns keys into semantic signals, so the owner
// keeps its own cursor state. Ui.Panel has this built in.
// API: blocked (true: every key passes through untouched, e.g. while an editor has
//   focus), reorderable (Ctrl+j/k/Up/Down emit reorderRequested), shiftHeld (read-only).
// Signals: moveRequested(dx, dy) for h/j/k/l and arrows, reorderRequested(dy),
//   activateRequested(modifiers) for Enter/Space, returnRequested() for Enter only,
//   closeRequested() for Esc, deleteRequested() for Delete/x, tabRequested(direction),
//   textKey(text, modifiers) for any other printable key.
Item {
  id: root

  property bool blocked: false
  property bool reorderable: false
  property bool shiftHeld: false

  signal moveRequested(int dx, int dy)
  signal reorderRequested(int dy)
  signal activateRequested(int modifiers)
  signal returnRequested()
  signal closeRequested()
  signal deleteRequested()
  signal tabRequested(int direction)
  signal textKey(string text, int modifiers)

  onActiveFocusChanged: if (!root.activeFocus) root.shiftHeld = false

  focus: true
  Keys.priority: Keys.BeforeItem
  Keys.onReleased: (event) => {
    if (event.key === Qt.Key_Shift) root.shiftHeld = false
  }
  Keys.onPressed: (event) => {
    root.shiftHeld = event.key === Qt.Key_Shift || !!(event.modifiers & Qt.ShiftModifier)
    if (root.blocked) return
    var k = event.key
    var t = event.text
    if (k === Qt.Key_Escape) root.closeRequested()
    else if (k === Qt.Key_Tab || k === Qt.Key_Backtab)
      root.tabRequested((event.modifiers & Qt.ShiftModifier) || k === Qt.Key_Backtab ? -1 : 1)
    else if (root.reorderable && (event.modifiers & Qt.ControlModifier) && (k === Qt.Key_Up || k === Qt.Key_K))
      root.reorderRequested(-1)
    else if (root.reorderable && (event.modifiers & Qt.ControlModifier) && (k === Qt.Key_Down || k === Qt.Key_J))
      root.reorderRequested(1)
    else if (k === Qt.Key_Down || t === "j") root.moveRequested(0, 1)
    else if (k === Qt.Key_Up || t === "k") root.moveRequested(0, -1)
    else if (k === Qt.Key_Right || t === "l") root.moveRequested(1, 0)
    else if (k === Qt.Key_Left || t === "h") root.moveRequested(-1, 0)
    else if (k === Qt.Key_Return || k === Qt.Key_Enter) {
      root.returnRequested()
      root.activateRequested(event.modifiers)
    } else if (k === Qt.Key_Space) root.activateRequested(event.modifiers)
    else if (k === Qt.Key_Delete || t === "x" || t === "X") root.deleteRequested()
    else if (t && t.length === 1) {
      root.textKey(t, event.modifiers)
      return
    } else return
    event.accepted = true
  }
}
