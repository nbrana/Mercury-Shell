import QtQuick
import qs.Commons
import qs.Services
import qs.Ui as Ui

// One app playing sound in the audio panel: its name (matched to the MPRIS player when there
// is one) over a volume slider. A panel row: h/l adjust the stream's volume, Enter/Space or a
// right click on the slider mute it. The stream of the active media player is marked.
// API: entry ({ id, name } from Audio.streamRows), hasCursor, panelFocusable, ownerPanel.
Ui.CursorSurface {
  id: row

  required property var entry
  readonly property var node: Audio.nodeFor(row.entry)
  readonly property bool streamMuted: !!(row.node && row.node.audio && row.node.audio.muted)
  property bool panelFocusable: true
  property var ownerPanel: null

  function panelActivate(modifiers) {
    Audio.toggleNodeMuted(row.node)
  }

  // The slider reports pointer moves here (its ownerPanel is this row), so hovering it moves
  // the panel cursor to the row.
  function hoverRow(item, mouse) {
    if (row.ownerPanel) row.ownerPanel.hoverRow(row, mouse)
  }

  function panelAdjust(step) {
    if (row.node && row.node.audio) Audio.setNodeVolume(row.node, row.node.audio.volume + step * 0.05)
  }

  onParentChanged: if (!row.ownerPanel) row.ownerPanel = Ui.PanelRegistry.panelFor(row)
  Component.onCompleted: if (!row.ownerPanel) row.ownerPanel = Ui.PanelRegistry.panelFor(row)

  current: Audio.streamIsActive(row.node)
  implicitHeight: column.implicitHeight + Ui.UiStyle.gapMd
  visible: !!row.node

  MouseArea {
    anchors.fill: parent
    hoverEnabled: true
    acceptedButtons: Qt.NoButton
    onPositionChanged: (mouse) => {
      if (row.ownerPanel) row.ownerPanel.hoverRow(row, mouse)
    }
  }

  Column {
    id: column
    anchors.left: parent.left
    anchors.right: parent.right
    anchors.verticalCenter: parent.verticalCenter
    anchors.leftMargin: Ui.UiStyle.gapMd
    anchors.rightMargin: Ui.UiStyle.gapMd
    spacing: 2

    Row {
      width: parent.width
      spacing: Ui.UiStyle.gapMd

      Text {
        id: glyph
        text: "󰝚"
        color: row.current ? Theme.accent : Theme.foreground
        font.family: Theme.iconFamily
        font.pixelSize: Ui.UiStyle.iconSize
        opacity: row.streamMuted ? 0.5 : 1
      }

      Text {
        width: parent.width - glyph.width - pct.width - parent.spacing * 2
        text: Audio.streamLabel(row.node)
        textFormat: Text.PlainText
        elide: Text.ElideRight
        color: Theme.foreground
        font.family: Theme.fontFamily
        font.pixelSize: Ui.UiStyle.fontBody
        font.bold: row.current
        anchors.verticalCenter: parent.verticalCenter
      }

      Text {
        id: pct
        text: row.streamMuted ? "Muted" : Math.round(slider.liveValue * 100) + "%"
        textFormat: Text.PlainText
        color: Theme.muted
        font.family: Theme.fontFamily
        font.pixelSize: Ui.UiStyle.fontSmall
        anchors.verticalCenter: parent.verticalCenter
      }
    }

    Ui.Slider {
      id: slider
      width: parent.width
      // The row is the keyboard stop; the slider is only for the pointer.
      panelFocusable: false
      ownerPanel: row
      value: row.node && row.node.audio ? row.node.audio.volume : 0
      opacity: row.streamMuted ? 0.5 : 1
      enabled: !!(row.node && row.node.audio)
      onMoved: (v) => Audio.setNodeVolume(row.node, v)
      onRightClicked: Audio.toggleNodeMuted(row.node)
    }
  }
}
