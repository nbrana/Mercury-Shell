pragma ComponentBehavior: Bound

import QtQuick
import qs.Ui as Ui

// A row of equal-width pills that fills its width (scale, resolution, refresh, rotation,
// mirror), as one panel row: h/l walk the pills, Enter/Space picks the walked one. The
// display, camera and MV7+ panels use it where Ui.ButtonGroup's natural widths would
// overflow the card.
// API: options (string[] or [{ value, label, icon?, tooltip? }]), value, hasCursor,
//   panelFocusable (true), ownerPanel, walkIndex (read-only), fontSize.
// Signal: changed(string value) when the user picks.
Item {
  id: root

  property var options: []
  property string value: ""
  property bool hasCursor: false
  property bool panelFocusable: true
  property var ownerPanel: null
  property int walkIndex: -1
  property real fontSize: Ui.UiStyle.fontSmall
  readonly property int spacing: Ui.UiStyle.gapSm

  signal changed(string value)

  function optionValue(o) {
    return (o && typeof o === "object") ? String(o.value) : String(o)
  }
  function optionLabel(o) {
    return (o && typeof o === "object" && o.label !== undefined) ? String(o.label) : String(o)
  }
  function selectedIndex() {
    for (let i = 0; i < root.options.length; i++)
      if (root.optionValue(root.options[i]) === root.value) return i
    return -1
  }

  function panelAdjust(step) {
    if (root.options.length === 0) return
    if (root.walkIndex < 0) root.walkIndex = Math.max(0, root.selectedIndex())
    root.walkIndex = Math.max(0, Math.min(root.options.length - 1, root.walkIndex + step))
  }

  function panelActivate(modifiers) {
    var i = root.walkIndex >= 0 ? root.walkIndex : root.selectedIndex()
    if (i < 0 || i >= root.options.length) return
    root.changed(root.optionValue(root.options[i]))
  }

  onHasCursorChanged: root.walkIndex = root.hasCursor ? Math.max(0, root.selectedIndex()) : -1
  onOptionsChanged: if (root.walkIndex >= root.options.length) root.walkIndex = root.options.length - 1
  onParentChanged: if (!root.ownerPanel) root.ownerPanel = Ui.PanelRegistry.panelFor(root)
  Component.onCompleted: if (!root.ownerPanel) root.ownerPanel = Ui.PanelRegistry.panelFor(root)

  implicitHeight: Ui.UiStyle.controlHeight

  // Hover anywhere on the row (pills included) moves the panel cursor here.
  HoverHandler {
    onPointChanged: {
      if (hovered && root.ownerPanel) root.ownerPanel.hoverRow(root, { x: point.position.x, y: point.position.y })
    }
  }

  Row {
    id: row
    anchors.fill: parent
    spacing: root.spacing

    Repeater {
      model: root.options

      delegate: Ui.Button {
        id: pill
        required property var modelData
        required property int index

        width: (row.width - row.spacing * Math.max(0, root.options.length - 1)) / Math.max(1, root.options.length)
        height: row.height
        text: root.optionLabel(pill.modelData)
        iconText: pill.modelData && typeof pill.modelData === "object" && pill.modelData.icon ? String(pill.modelData.icon) : ""
        tooltipText: pill.modelData && typeof pill.modelData === "object" && pill.modelData.tooltip ? String(pill.modelData.tooltip) : ""
        fontSize: root.fontSize
        horizontalPadding: Ui.UiStyle.gapSm
        bordered: true
        selected: root.optionValue(pill.modelData) === root.value
        hasCursor: root.hasCursor && root.walkIndex === pill.index
        onClicked: {
          root.walkIndex = pill.index
          root.changed(root.optionValue(pill.modelData))
        }
      }
    }
  }
}
