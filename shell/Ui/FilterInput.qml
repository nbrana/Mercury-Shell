import QtQuick
import qs.Commons

// The search line of a keyboard-driven list (launcher-style). A TextInput, so input
// methods (fcitx5 composition) work. Append-only: the caret stays at the end and the
// list owns Left/Right.
// API: everything TextInput has, plus keyHandler (an Item that sees every key first via
// Keys.forwardTo; what it leaves unaccepted is typed here). Alt and Super chords are
// swallowed as shortcuts, never typed.
TextInput {
  id: root

  property Item keyHandler: null

  focus: true
  clip: true
  color: Theme.foreground
  selectionColor: Util.alpha(Theme.accent, 0.35)
  font.family: Theme.fontFamily
  font.pixelSize: UiStyle.fontBody
  Keys.priority: Keys.BeforeItem
  Keys.forwardTo: root.keyHandler ? [root.keyHandler] : []
  Keys.onPressed: (event) => {
    if (event.modifiers & (Qt.AltModifier | Qt.MetaModifier)) event.accepted = true
  }

  cursorDelegate: Item {}
  onCursorPositionChanged: if (root.cursorPosition !== root.length) root.cursorPosition = root.length
  onSelectedTextChanged: if (root.selectedText) root.deselect()
}
