import QtQuick
import QtQuick.Controls.Basic as T
import qs.Commons

// Single-line text input with the kit's focus and hover styling. It is a Qt Quick
// Controls TextField, so text, placeholderText, accepted(), editingFinished(),
// validator, maximumLength, ... all work.
// API added: foreground, accent, password (masked), revealed (show the password),
//   horizontalPadding, verticalPadding, trailingPadding (room for an inline button),
//   hasCursor, panelFocusable (true: a panel row; Enter/Space focuses it, Esc leaves),
//   ownerPanel.
T.TextField {
  id: root

  property color foreground: Theme.foreground
  property color accent: Theme.accent
  property bool password: false
  property bool revealed: false
  property real horizontalPadding: UiStyle.space(10)
  property real verticalPadding: UiStyle.space(6)
  property real trailingPadding: 0
  property bool hasCursor: false
  property bool panelFocusable: true
  property var ownerPanel: null

  readonly property bool masked: root.password && !root.revealed
  readonly property bool hot: root.hovered || root.hasCursor

  function panelActivate(modifiers) {
    root.forceActiveFocus()
  }

  echoMode: root.masked ? TextInput.Password : TextInput.Normal
  passwordCharacter: "●"
  font.family: Theme.fontFamily
  font.pixelSize: UiStyle.fontBody
  font.letterSpacing: root.masked && root.text.length > 0 ? Math.round(font.pixelSize * 0.25) : 0
  color: root.foreground
  selectionColor: Util.alpha(root.accent, 0.35)
  selectedTextColor: root.foreground
  placeholderTextColor: Theme.muted
  verticalAlignment: TextInput.AlignVCenter
  hoverEnabled: true

  leftPadding: root.horizontalPadding + 1
  rightPadding: Math.max(root.horizontalPadding, root.trailingPadding) + 1
  topPadding: root.verticalPadding + 1
  bottomPadding: root.verticalPadding + 1
  implicitWidth: 200

  background: Rectangle {
    radius: Theme.radius - 2
    color: root.activeFocus ? UiStyle.focusFill : (root.hot ? UiStyle.hoverFill : UiStyle.normalFill)
    border.width: UiStyle.borderWidth
    border.color: root.activeFocus ? UiStyle.focusBorder : (root.hot ? UiStyle.hoverBorder : UiStyle.normalBorder)
  }

  Component.onCompleted: if (!root.ownerPanel) root.ownerPanel = PanelRegistry.panelFor(root)
}
