pragma ComponentBehavior: Bound

import QtQuick
import qs.Services
import qs.Ui as Ui
import "."
import "../Glyphs.js" as Glyphs

// Microphone panel, for the microphone chip: the input half of the audio panel on its own.
// A hero with a mute switch, the input slider (Enter or right click mutes), a live level
// meter and the input devices (Enter or click makes one the default and moves recording
// streams onto it). Keys: m mutes. Port of Omarchy's microphone widget plus the input half
// of omarchy/shell/plugins/panels/audio.
PanelPopup {
  id: panel

  panelId: "microphone"
  implicitWidth: Ui.UiStyle.space(360)

  onOpenedChanged: Audio.watch(panel.opened)
  Component.onDestruction: if (panel.opened) Audio.watch(false)

  onTextKey: (text, modifiers) => {
    if (text === "m" || text === "M") Audio.toggleSourceMute()
  }

  Ui.PanelHero {
    width: parent.width
    glyph: Audio.hasSource && !Audio.sourceMuted ? Glyphs.MIC_ON : Glyphs.MIC_OFF
    iconOpacity: Audio.sourceMuted ? 0.5 : 1
    title: "Microphone"
    meta: !Audio.hasSource ? "No input" : (Audio.sourceMuted ? "Muted" : Audio.sourceName)
    trailingControl: Component {
      Ui.ToggleSwitch {
        id: micSwitch
        checked: Audio.hasSource && !Audio.sourceMuted
        enabled: Audio.hasSource
        panelFocusable: true
        onToggled: Audio.toggleSourceMute()
        Ui.ToolTip {
          visible: micSwitch.containsMouse
          text: Audio.sourceMuted ? "Unmute microphone" : "Mute microphone"
        }
      }
    }
  }

  Ui.Separator { width: parent.width }

  AudioPanelInput {
    active: panel.opened
  }
}
