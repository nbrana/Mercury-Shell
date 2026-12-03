import QtQuick
import qs.Commons
import qs.Ui as Ui

// A label with a switch on its trailing edge, as one panel row: Enter/Space or a click
// anywhere on the row flips it. Used by the power and display panels.
// API: text, detail (a second, muted line), checked, busy, hasCursor, panelFocusable (true),
//   ownerPanel. Signal: toggled().
Ui.CursorSurface {
  id: row

  property string text: ""
  property string detail: ""
  property bool checked: false
  property bool busy: false
  property bool panelFocusable: true
  property var ownerPanel: null

  signal toggled()

  function panelActivate(modifiers) {
    if (!row.busy) row.toggled()
  }

  onParentChanged: if (!row.ownerPanel) row.ownerPanel = Ui.PanelRegistry.panelFor(row)
  Component.onCompleted: if (!row.ownerPanel) row.ownerPanel = Ui.PanelRegistry.panelFor(row)

  implicitHeight: Math.max(Ui.UiStyle.rowHeight - 2, labels.implicitHeight + 8)

  MouseArea {
    anchors.fill: parent
    hoverEnabled: true
    cursorShape: row.busy ? Qt.BusyCursor : Qt.PointingHandCursor
    onPositionChanged: (mouse) => {
      if (row.ownerPanel) row.ownerPanel.hoverRow(row, mouse)
    }
    onClicked: row.panelActivate(0)
  }

  Column {
    id: labels
    anchors.left: parent.left
    anchors.right: toggle.left
    anchors.leftMargin: 8
    anchors.rightMargin: 8
    anchors.verticalCenter: parent.verticalCenter

    Text {
      width: parent.width
      text: row.text
      textFormat: Text.PlainText
      elide: Text.ElideRight
      color: Theme.foreground
      font.family: Theme.fontFamily
      font.pixelSize: Ui.UiStyle.fontBody
    }

    Text {
      visible: row.detail !== ""
      width: parent.width
      text: row.detail
      textFormat: Text.PlainText
      elide: Text.ElideRight
      color: Theme.muted
      font.family: Theme.fontFamily
      font.pixelSize: Ui.UiStyle.fontSmall
    }
  }

  Ui.ToggleSwitch {
    id: toggle
    anchors.right: parent.right
    anchors.rightMargin: 6
    anchors.verticalCenter: parent.verticalCenter
    checked: row.checked
    busy: row.busy
    interactive: false
    trackHeight: Ui.UiStyle.space(16)
  }
}
