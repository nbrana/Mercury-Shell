pragma ComponentBehavior: Bound

import QtQuick
import qs.Commons
import qs.Services
import "../Glyphs.js" as Glyphs

// Output panel: volume and mute for the default sink, the output devices (click to
// make one the default), and a volume slider for each app playing sound.
// Port of omarchy/shell/plugins/panels/audio (output half).
PanelPopup {
  id: panel

  panelId: "audio"
  title: "Audio"

  Slider {
    width: parent.width
    label: "Volume"
    value: Audio.volume
    enabled: Audio.hasSink
    onMoved: (v) => Audio.setVolume(v)
  }

  ItemRow {
    width: parent.width
    glyph: Glyphs.volume(Audio.hasSink, Audio.volume, Audio.muted, Audio.headphones)
    text: Audio.muted ? "Unmute output" : "Mute output"
    onActivated: Audio.toggleMute()
  }

  Text {
    visible: Audio.sinks.length > 0
    text: "Output device"
    color: Theme.muted
    font.family: Theme.fontFamily
    font.pixelSize: Theme.fontSize - 1
  }

  Repeater {
    model: Audio.sinks

    delegate: ItemRow {
      required property var modelData

      width: parent.width
      text: Audio.nodeLabel(modelData)
      selected: !!Audio.sink && modelData.id === Audio.sink.id
      onActivated: Audio.setDefaultSink(modelData)
    }
  }

  Text {
    visible: Audio.streams.length > 0
    text: "Apps"
    color: Theme.muted
    font.family: Theme.fontFamily
    font.pixelSize: Theme.fontSize - 1
  }

  Repeater {
    model: Audio.streams

    delegate: Slider {
      required property var modelData

      width: parent.width
      label: Audio.nodeLabel(modelData)
      value: modelData.audio ? modelData.audio.volume : 0
      onMoved: (v) => Audio.setNodeVolume(modelData, v)
    }
  }
}
