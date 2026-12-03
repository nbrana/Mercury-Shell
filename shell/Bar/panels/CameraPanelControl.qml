pragma ComponentBehavior: Bound

import QtQuick
import qs.Commons
import qs.Ui as Ui
import "."
import "CameraPanelStore.js" as Store

// One V4L2 control in the camera panel, drawn by its type: an int is a label, readout and
// slider; a bool is a switch row; a menu is a row of pills. A control the camera has
// switched off (an exposure time while exposure is automatic) is dimmed and skipped by the
// keyboard. Right click or Enter on a slider puts it back to its default (the panel's
// Reset button does every control).
// API: control ({ name, type, min, max, step, default, value, inactive, readOnly, menu }).
// Signals: edited(string name, int value, bool final) (final: the gesture ended),
//   resetRequested(string name).
Column {
  id: root

  required property var control
  readonly property bool active: !root.control.inactive
  readonly property bool modified: root.control.value !== root.control.default

  signal edited(string name, int value, bool final)
  signal resetRequested(string name)

  width: parent ? parent.width : implicitWidth
  spacing: Ui.UiStyle.space(4)
  opacity: root.active ? 1 : 0.45

  // ---- int: label, readout, slider ----
  Item {
    visible: root.control.type === "int"
    width: parent.width
    implicitHeight: intLabel.implicitHeight

    Text {
      id: intLabel
      anchors.left: parent.left
      text: Store.label(root.control.name)
      textFormat: Text.PlainText
      color: Theme.foreground
      font.family: Theme.fontFamily
      font.pixelSize: Ui.UiStyle.fontSmall
      font.bold: true
    }

    Text {
      anchors.right: parent.right
      anchors.rightMargin: Ui.UiStyle.space(6)
      text: Math.round(slider.liveValue) + (root.modified ? "" : " (default)")
      textFormat: Text.PlainText
      color: slider.dragging ? Theme.foreground : Theme.muted
      font.family: Theme.fontFamily
      font.pixelSize: Ui.UiStyle.fontSmall
    }
  }

  Ui.Slider {
    id: slider
    visible: root.control.type === "int"
    enabled: root.active
    width: parent.width
    minimum: root.control.min
    maximum: root.control.max
    step: Store.adjustStep(root.control)
    integer: true
    value: root.control.value
    onMoved: (v) => root.edited(root.control.name, Math.round(v), false)
    onReleased: (v) => root.edited(root.control.name, Math.round(v), true)
    onRightClicked: root.resetRequested(root.control.name)
    function panelActivate(modifiers) {
      root.resetRequested(root.control.name)
    }
  }

  // ---- bool: a switch row ----
  PowerPanelSwitchRow {
    visible: root.control.type === "bool"
    enabled: root.active
    width: parent.width
    text: Store.label(root.control.name)
    checked: root.control.value !== 0
    onToggled: root.edited(root.control.name, root.control.value !== 0 ? 0 : 1, true)
  }

  // ---- menu: label over pills ----
  Text {
    visible: root.control.type === "menu"
    text: Store.label(root.control.name)
    textFormat: Text.PlainText
    color: Theme.foreground
    font.family: Theme.fontFamily
    font.pixelSize: Ui.UiStyle.fontSmall
    font.bold: true
  }

  DisplayPanelPills {
    visible: root.control.type === "menu"
    enabled: root.active
    width: parent.width
    options: (root.control.menu || []).map(function(m) {
      return { value: String(m.value), label: Store.menuLabel(root.control.name, m.label), tooltip: m.label }
    })
    value: String(root.control.value)
    onChanged: (v) => root.edited(root.control.name, Number(v), true)
  }
}
