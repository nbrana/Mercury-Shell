import QtQuick
import QtQuick.Controls.Basic as T
import qs.Commons

// Labelled integer spin box.
// API: label, value, from, to, stepSize, foreground, accent, fontFamily, fontSize,
//   fieldWidth, hasCursor, field (the SpinBox), panelFocusable (true: h/l step the
//   value, Enter focuses the text), ownerPanel.
// Signals: modified(int value) for user edits only; hovered(bool on).
Column {
  id: root

  property string label: ""
  property int value: 0
  property int from: 0
  property int to: 100
  property int stepSize: 1
  property color foreground: Theme.foreground
  property color accent: Theme.accent
  property string fontFamily: Theme.fontFamily
  property real fontSize: UiStyle.fontBody
  property real fieldWidth: UiStyle.space(110)
  property bool hasCursor: false
  property bool panelFocusable: true
  property var ownerPanel: null
  property bool isHovered: false
  property alias field: spin

  signal modified(int value)
  signal hovered(bool on)

  function panelAdjust(step) {
    var next = Math.max(root.from, Math.min(root.to, spin.value + step * root.stepSize))
    if (next === spin.value) return
    spin.value = next
    root.modified(next)
  }

  function panelActivate(modifiers) {
    spin.contentItem.forceActiveFocus()
  }

  spacing: UiStyle.gapSm

  Text {
    visible: root.label !== ""
    text: root.label
    textFormat: Text.PlainText
    color: Theme.muted
    font.family: root.fontFamily
    font.pixelSize: UiStyle.fontSmall
  }

  T.SpinBox {
    id: spin

    readonly property bool hot: root.isHovered || root.hasCursor

    width: root.fieldWidth
    implicitHeight: UiStyle.controlHeight
    from: root.from
    to: root.to
    stepSize: root.stepSize
    value: root.value
    editable: true
    font.family: root.fontFamily
    font.pixelSize: root.fontSize
    onValueModified: root.modified(spin.value)

    background: Rectangle {
      radius: Theme.radius - 2
      color: spin.activeFocus ? UiStyle.focusFill : (spin.hot ? UiStyle.hoverFill : UiStyle.normalFill)
      border.width: UiStyle.borderWidth
      border.color: spin.activeFocus ? UiStyle.focusBorder : (spin.hot ? UiStyle.hoverBorder : UiStyle.normalBorder)

      HoverHandler {
        onHoveredChanged: {
          root.isHovered = hovered
          root.hovered(hovered)
        }
      }
    }

    contentItem: TextInput {
      text: spin.displayText
      font: spin.font
      color: root.foreground
      selectionColor: Util.alpha(root.accent, 0.35)
      selectedTextColor: root.foreground
      horizontalAlignment: Qt.AlignHCenter
      verticalAlignment: Qt.AlignVCenter
      readOnly: !spin.editable
      validator: spin.validator
      inputMethodHints: Qt.ImhFormattedNumbersOnly
    }

    up.indicator: Text {
      x: spin.width - width - UiStyle.gapSm
      height: spin.height
      verticalAlignment: Text.AlignVCenter
      text: "+"
      color: spin.up.pressed ? root.accent : root.foreground
      font.family: root.fontFamily
      font.pixelSize: root.fontSize
    }

    down.indicator: Text {
      x: UiStyle.gapSm
      height: spin.height
      verticalAlignment: Text.AlignVCenter
      text: "−"
      color: spin.down.pressed ? root.accent : root.foreground
      font.family: root.fontFamily
      font.pixelSize: root.fontSize
    }
  }

  Component.onCompleted: if (!root.ownerPanel) root.ownerPanel = PanelRegistry.panelFor(root)
}
