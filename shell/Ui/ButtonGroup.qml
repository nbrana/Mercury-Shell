pragma ComponentBehavior: Bound

import QtQuick
import qs.Commons

// Pick-one-of-N row of bordered Buttons (bar position, presets, ...).
// API: options (string[] or [{ value, label, icon?, tooltip? }]), value, foreground,
//   background, accent, fontFamily, fontSize, focusable (one Tab stop; h/l/Left/Right
//   walk chips, Enter/Space pick), cursorIndex (-1: driven by an outside cursor),
//   hasCursor / panelFocusable (true) / ownerPanel: as a panel row, h/l walk the chips
//   and Enter/Space pick.
// Signals: changed(string value) when the user picks; hovered(int index, bool on).
Row {
  id: root

  property var options: []
  property string value: ""
  property color foreground: Theme.foreground
  property color background: "transparent"
  property color accent: Theme.accent
  property string fontFamily: Theme.fontFamily
  property real fontSize: UiStyle.fontBody
  property bool focusable: true
  property int cursorIndex: -1
  property bool hasCursor: false
  property bool panelFocusable: true
  property var ownerPanel: null
  property int focusedIndex: -1

  signal changed(string value)
  signal hovered(int index, bool isHovered)

  spacing: UiStyle.gapMd
  activeFocusOnTab: root.focusable

  function optionValue(o) {
    return (o && typeof o === "object") ? String(o.value) : String(o)
  }
  function optionLabel(o) {
    return (o && typeof o === "object" && o.label !== undefined) ? String(o.label) : String(o)
  }
  function optionIcon(o) {
    return (o && typeof o === "object" && o.icon) ? String(o.icon) : ""
  }
  function optionTooltip(o) {
    return (o && typeof o === "object" && o.tooltip) ? String(o.tooltip) : ""
  }
  function selectedOptionIndex() {
    for (var i = 0; i < root.options.length; i++) {
      if (root.optionValue(root.options[i]) === root.value) return i
    }
    return -1
  }
  function startWalk() {
    var i = root.selectedOptionIndex()
    root.focusedIndex = i < 0 ? 0 : i
  }
  function walk(step) {
    if (root.focusedIndex < 0) root.startWalk()
    root.focusedIndex = Math.max(0, Math.min(root.options.length - 1, root.focusedIndex + step))
  }
  function activateFocused() {
    if (root.focusedIndex < 0 || root.focusedIndex >= root.options.length) return
    root.changed(root.optionValue(root.options[root.focusedIndex]))
  }

  function panelAdjust(step) {
    root.walk(step)
  }
  function panelActivate(modifiers) {
    if (root.focusedIndex < 0) root.startWalk()
    root.activateFocused()
  }

  onActiveFocusChanged: {
    if (root.activeFocus) root.startWalk()
    else if (!root.hasCursor) root.focusedIndex = -1
  }
  onHasCursorChanged: {
    if (root.hasCursor) root.startWalk()
    else if (!root.activeFocus) root.focusedIndex = -1
  }

  Keys.onPressed: (event) => {
    if (event.key === Qt.Key_Left || event.text === "h") {
      root.walk(-1)
      event.accepted = true
    } else if (event.key === Qt.Key_Right || event.text === "l") {
      root.walk(1)
      event.accepted = true
    } else if (event.key === Qt.Key_Return || event.key === Qt.Key_Enter || event.key === Qt.Key_Space) {
      root.activateFocused()
      event.accepted = true
    }
  }

  Component.onCompleted: if (!root.ownerPanel) root.ownerPanel = PanelRegistry.panelFor(root)

  Repeater {
    model: root.options

    delegate: Button {
      id: chip
      required property var modelData
      required property int index

      text: root.optionLabel(modelData)
      iconText: root.optionIcon(modelData)
      tooltipText: root.optionTooltip(modelData)
      selected: root.optionValue(modelData) === root.value
      hasCursor: root.cursorIndex === index || ((root.activeFocus || root.hasCursor) && root.focusedIndex === index)
      bordered: true
      foreground: root.foreground
      background: root.background
      accent: root.accent
      fontFamily: root.fontFamily
      fontSize: root.fontSize
      onClicked: root.changed(root.optionValue(chip.modelData))
      onHovered: (on) => root.hovered(chip.index, on)
    }
  }
}
