pragma ComponentBehavior: Bound

import QtQuick
import qs.Commons
import qs.Services
import "../Glyphs.js" as Glyphs

// Input panel: volume and mute for the default source, and the input devices (click
// to make one the default). Port of omarchy/shell/plugins/bar/widgets/Microphone.qml
// and the input half of the audio panel.
PanelPopup {
  id: panel

  panelId: "microphone"
  title: "Microphone"

  Slider {
    width: parent.width
    label: "Input"
    value: Audio.sourceVolume
    enabled: Audio.hasSource
    onMoved: (v) => Audio.setSourceVolume(v)
  }

  ItemRow {
    width: parent.width
    glyph: Audio.sourceMuted ? Glyphs.MIC_OFF : Glyphs.MIC_ON
    text: Audio.sourceMuted ? "Unmute microphone" : "Mute microphone"
    onActivated: Audio.toggleSourceMute()
  }

  Text {
    visible: Audio.sources.length > 0
    text: "Input device"
    color: Theme.muted
    font.family: Theme.fontFamily
    font.pixelSize: Theme.fontSize - 1
  }

  Repeater {
    model: Audio.sources

    delegate: ItemRow {
      required property var modelData

      width: parent.width
      text: Audio.nodeLabel(modelData)
      selected: !!Audio.source && modelData.id === Audio.source.id
      onActivated: Audio.setDefaultSource(modelData)
    }
  }
}
