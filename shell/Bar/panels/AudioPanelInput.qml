pragma ComponentBehavior: Bound

import QtQuick
import Quickshell.Services.Pipewire
import qs.Commons
import qs.Services
import qs.Ui as Ui
import "."

// The input half of the audio panels: a header with the level, the default source's volume
// slider (Enter or right click mutes), a live level meter while `active`, and the input
// devices (Enter or click makes one the default). Used by AudioPanel and MicrophonePanel.
// API: active (the owning panel is open: drives the peak meter).
Column {
  id: root

  property bool active: false

  width: parent ? parent.width : implicitWidth
  spacing: Ui.UiStyle.space(6)

  PwNodePeakMonitor {
    id: peak
    node: Audio.sourcePeakNode
    enabled: root.active && !!Audio.sourcePeakNode
  }

  AudioPanelSectionTitle {
    text: "INPUT"
    value: Audio.sourceLevelKnown ? Math.round((inputSlider.dragging ? inputSlider.liveValue : Audio.sourceVolume) * 100) + "%" : ""
    dim: Audio.sourceMuted
  }

  Slider {
    id: inputSlider
    visible: !!Audio.source
    width: parent.width
    showValue: false
    value: Audio.sourceVolume
    opacity: Audio.sourceMuted ? 0.5 : 1
    enabled: Audio.hasSource
    onMoved: (v) => Audio.setSourceVolume(v)
    onRightClicked: Audio.toggleSourceMute()
    function panelActivate(modifiers) {
      Audio.toggleSourceMute()
    }
  }

  // Live input level, inset like the slider's track.
  Rectangle {
    visible: !!Audio.sourcePeakNode
    x: inputSlider.knobSize / 2
    width: parent.width - inputSlider.knobSize
    height: Math.max(3, Ui.UiStyle.space(4))
    radius: height / 2
    color: Theme.surface
    opacity: Audio.sourceMuted ? 0.35 : 1

    Rectangle {
      height: parent.height
      radius: parent.radius
      width: parent.width * Math.max(0, Math.min(1, peak.peak))
      color: Theme.foreground

      Behavior on width {
        NumberAnimation { duration: Ui.UiStyle.duration(70) }
      }
    }
  }

  Repeater {
    model: Audio.sourceRows

    delegate: ItemRow {
      id: sourceRow
      required property var modelData
      readonly property var node: Audio.nodeFor(sourceRow.modelData)

      visible: !!sourceRow.node
      width: root.width
      glyph: Audio.sourceGlyph(sourceRow.node)
      text: Audio.nodeLabel(sourceRow.node)
      selected: !!Audio.source && !!sourceRow.node && Audio.source.id === sourceRow.node.id
      onActivated: Audio.setDefaultSource(sourceRow.node)
    }
  }
}
