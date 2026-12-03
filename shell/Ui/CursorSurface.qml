import QtQuick
import qs.Commons

// Shared chrome for keyboard-and-mouse navigable items in a panel. Paint comes only
// from the state flags, never from hover directly, so there is one highlight on screen:
// the panel moves `hasCursor` for both the keys and the pointer.
// API: hasCursor (cursor fill + border), current (selected fill, e.g. the default
// device), bordered (normal border at rest). Colours from UiStyle/Theme.
Rectangle {
  id: root

  property bool hasCursor: false
  property bool current: false
  property bool bordered: false

  radius: Theme.radius - 2
  color: root.hasCursor ? UiStyle.hoverFill : (root.current ? UiStyle.selectedFill : "transparent")
  border.width: (root.hasCursor || root.bordered) ? UiStyle.borderWidth : 0
  border.color: root.hasCursor ? UiStyle.hoverBorder : UiStyle.normalBorder

  Behavior on color {
    ColorAnimation { duration: UiStyle.duration(60) }
  }
}
