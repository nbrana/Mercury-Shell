pragma ComponentBehavior: Bound

import QtQuick
import qs.Services
import qs.Ui as Ui
import "."
import "../Glyphs.js" as Glyphs

// Audio panel (one panel for everything). Port of omarchy/shell/plugins/panels/audio.
//   Hero: the output glyph, a name for the level, and a master switch that mutes (or unmutes)
//   output and input together.
//   OUTPUT: the volume slider (it moves the physical sink behind a DSP sink, see
//   Services/Audio) and the output devices; ports with nothing plugged in are hidden, the
//   current device always shows. Enter or click makes a device the default and moves the
//   playing streams onto it.
//   INPUT: the input slider, a live level meter and the input devices.
//   SOURCES: one row per app playing sound with its own slider; the active media player's
//   stream is marked.
// Keys (besides the panel's): m mutes whatever the cursor is on. Right click on a slider
// mutes it.
PanelPopup {
  id: panel

  panelId: "audio"
  implicitWidth: Ui.UiStyle.space(380)

  onOpenedChanged: Audio.watch(panel.opened)
  Component.onDestruction: if (panel.opened) Audio.watch(false)

  onTextKey: (text, modifiers) => {
    if (text !== "m" && text !== "M") return
    var item = panel.cursorItem
    if (item && typeof item.panelActivate === "function" && item.muteKey === true) item.panelActivate(0)
    else if (item === inputSection || (item && item.parent === inputSection)) Audio.toggleSourceMute()
    else Audio.toggleMute()
  }

  Ui.PanelHero {
    width: parent.width
    glyph: Glyphs.volume(Audio.hasSink, outputSlider.dragging ? outputSlider.liveValue : Audio.volume, Audio.muted, Audio.headphones)
    iconOpacity: Audio.muted ? 0.5 : 1
    title: "Audio"
    meta: Audio.volumeName(outputSlider.dragging ? outputSlider.liveValue : Audio.volume, Audio.muted)
    trailingControl: Component {
      Ui.ToggleSwitch {
        id: masterSwitch
        checked: Audio.anyAudible
        panelFocusable: true
        onToggled: Audio.toggleAllMuted()
        Ui.ToolTip {
          visible: masterSwitch.containsMouse
          text: Audio.anyAudible ? "Mute" : "Unmute"
        }
      }
    }
  }

  Ui.Separator { width: parent.width }

  AudioPanelSectionTitle {
    text: "OUTPUT"
    value: Audio.hasSink ? Math.round((outputSlider.dragging ? outputSlider.liveValue : Audio.volume) * 100) + "%" : ""
    dim: Audio.muted
  }

  Slider {
    id: outputSlider
    width: parent.width
    showValue: false
    value: Audio.volume
    opacity: Audio.muted ? 0.5 : 1
    enabled: Audio.hasSink
    onMoved: (v) => Audio.setVolume(v)
    onRightClicked: Audio.toggleMute()
    function panelActivate(modifiers) {
      Audio.toggleMute()
    }
  }

  Repeater {
    model: Audio.sinkRows

    delegate: ItemRow {
      id: sinkRow
      required property var modelData
      readonly property var node: Audio.nodeFor(sinkRow.modelData)

      visible: !!sinkRow.node
      width: panel.contentArea.width
      glyph: Audio.sinkGlyph(sinkRow.node)
      text: Audio.nodeLabel(sinkRow.node)
      selected: !!Audio.sink && !!sinkRow.node && Audio.sink.id === sinkRow.node.id
      onActivated: Audio.setDefaultSink(sinkRow.node)
    }
  }

  Ui.Separator {
    visible: inputSection.visible
    width: parent.width
  }

  AudioPanelInput {
    id: inputSection
    visible: !!Audio.source || Audio.sourceRows.length > 0
    active: panel.opened
  }

  Ui.Separator {
    visible: Audio.streamRows.length > 0
    width: parent.width
  }

  Ui.SectionHeader {
    visible: Audio.streamRows.length > 0
    text: "SOURCES"
  }

  Repeater {
    model: Audio.streamRows

    delegate: AudioPanelStreamRow {
      required property var modelData
      property bool muteKey: true
      entry: modelData
      width: panel.contentArea.width
    }
  }
}
