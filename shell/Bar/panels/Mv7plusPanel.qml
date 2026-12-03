pragma ComponentBehavior: Bound

import QtQuick
import Quickshell
import qs.Commons
import qs.Ui as Ui
import "."
import "../Glyphs.js" as Glyphs
import "Mv7plusPanelStore.js" as Store

// Shure MV7+ panel (id "mv7plus"), for the MV7+ chip. Port of omarchy/shell/plugins/panels/mv7plus
// onto bin/mercury-audio-mv7plus, which drives the microphone's onboard DSP over /dev/hidraw.
//   Hero: the mic glyph (muted when the mic is), a status line, and the mute switch.
//   LEVEL: auto or manual gain (pills), the gain slider (manual only) and the tone slider.
//   DSP: high-pass filter, denoiser, pop stopper, limiter, compressor, and reverb (output
//   switch, type, intensity, and the monitor switch).
//   MONITOR: the mic and playback monitor levels.
//   PRESETS: neutral or factory (overwrites the DSP settings).
// State and the command queue live in Mv7plusPanelStore.js, shared with every MV7+ chip, so
// the mute glyph and the controls never disagree. The first panel that registers leads and
// runs the CLI; the others follow. Writes go through the queue (one pending value per setting).
// Keys (besides the panel's): m toggles the mute.
// Without the device the chip hides itself; with the device but no hidraw permission the panel
// says how to fix it. The udev rule needs root, so the panel prints the command instead.
PanelPopup {
  id: panel

  panelId: "mv7plus"
  implicitWidth: Ui.UiStyle.space(380)

  readonly property string tool: Quickshell.shellDir + "/../bin/mercury-audio-mv7plus"

  // ---- state from the shared store (names match Store.state) ----
  // The chip loads this panel only while PipeWire has the MV7+, so it is present here.
  property bool pipewireHasMv7: true
  property bool available: true
  property bool deviceConnected: false
  property string deviceError: ""
  property bool micMuted: false
  property bool autoLevel: true
  property real gainDb: 28
  property int hpfMode: 0
  property bool limiterOn: false
  property int compressorMode: 0
  property bool denoiserOn: false
  property bool popperStopperOn: false
  property real tonePct: 0
  property bool reverbOutputOn: false
  property int reverbType: 0
  property int reverbIntensity: 0
  property bool reverbMonitorOn: false
  property int micLevel: 100
  property int playbackLevel: 100

  readonly property var storeKeys: ["deviceConnected", "deviceError", "micMuted", "autoLevel", "gainDb",
    "hpfMode", "limiterOn", "compressorMode", "denoiserOn", "popperStopperOn", "tonePct",
    "reverbOutputOn", "reverbType", "reverbIntensity", "reverbMonitorOn", "micLevel", "playbackLevel"]

  function syncFromStore(s) {
    for (let i = 0; i < panel.storeKeys.length; i++) {
      let key = panel.storeKeys[i]
      if (s[key] !== undefined) panel[key] = s[key]
    }
    // The chip hides while the device is gone; a device that is there but refuses HID access
    // still counts, so its message can show.
    panel.available = s.deviceConnected === true
  }

  // Runs one CLI call for the store; always reports back so the queue keeps moving.
  function execCli(args) {
    Util.capture([panel.tool, "--json"].concat(args), function(out) {
      Store.finishExec(out)
    })
  }

  // A write: set the value at once, then send it through the queue.
  function send(args) {
    Store.enqueue(args, panel)
  }

  function setMute(on) {
    Store.setOptimistic("micMuted", on)
    panel.send(["mute", on ? "on" : "off"])
  }

  function setFlag(command, on, prop) {
    Store.setOptimistic(prop, on)
    panel.send(command.concat([on ? "on" : "off"]))
  }

  // No background polling (as in Omarchy): the state is read when the panel loads (the mic
  // was just plugged in), when it opens, and every 4 s while it is open, so the hardware
  // mute button shows. The leader alone reads; the other bars follow through the store.
  // The first read waits for udev to grant the hidraw node, and a permission error is
  // retried once.
  property bool permissionRetried: false

  function readStatus() {
    if (Store.isLeader(panel)) panel.send(["status"])
  }

  Timer {
    id: hotplugDebounce
    interval: 300
    onTriggered: panel.readStatus()
  }

  Timer {
    id: permissionRetry
    interval: 600
    onTriggered: panel.readStatus()
  }

  onDeviceErrorChanged: {
    if (panel.deviceError === "permission" && !panel.permissionRetried) {
      panel.permissionRetried = true
      permissionRetry.restart()
    }
  }

  Timer {
    interval: 4000
    repeat: true
    running: panel.opened
    onTriggered: panel.readStatus()
  }

  onOpenedChanged: if (panel.opened) panel.readStatus()

  Component.onCompleted: {
    Store.register(panel)
    hotplugDebounce.restart()
  }
  Component.onDestruction: Store.unregister(panel)

  onTextKey: (text, modifiers) => {
    if (text === "m" || text === "M") panel.setMute(!panel.micMuted)
  }

  readonly property bool hidHidden: panel.deviceConnected && panel.deviceError === "permission"

  // ---------- hero ----------
  Ui.PanelHero {
    width: parent.width
    glyph: panel.micMuted ? Glyphs.MV7_MUTED : Glyphs.MV7_LIVE
    iconOpacity: panel.micMuted ? 0.5 : 1
    title: "Shure MV7+"
    meta: !panel.deviceConnected ? "Not connected"
      : (panel.hidHidden ? "No access" : (panel.micMuted ? "Muted" : "Live"))
    trailingControl: Component {
      Ui.ToggleSwitch {
        id: liveSwitch
        visible: panel.deviceConnected && !panel.hidHidden
        checked: !panel.micMuted
        panelFocusable: true
        onToggled: panel.setMute(!panel.micMuted)
        Ui.ToolTip {
          visible: liveSwitch.containsMouse
          text: panel.micMuted ? "Unmute microphone" : "Mute microphone"
        }
      }
    }
  }

  Text {
    visible: panel.hidHidden
    width: parent.width
    wrapMode: Text.WordWrap
    textFormat: Text.PlainText
    text: "The MV7+ is connected, but its HID device is not writable. Run "
      + "mercury-audio-mv7plus udev-rule in a terminal, install the rule it prints with sudo, "
      + "then unplug and replug the microphone."
    color: Theme.warning
    font.family: Theme.fontFamily
    font.pixelSize: Ui.UiStyle.fontSmall
  }

  Text {
    visible: !panel.hidHidden && panel.deviceConnected && panel.deviceError !== ""
    width: parent.width
    wrapMode: Text.WordWrap
    textFormat: Text.PlainText
    text: panel.deviceError
    color: Theme.warning
    font.family: Theme.fontFamily
    font.pixelSize: Ui.UiStyle.fontSmall
  }

  // ---------- level ----------
  Ui.Separator { width: parent.width }

  Ui.SectionHeader { text: "LEVEL" }

  Ui.ButtonGroup {
    width: parent.width
    options: [
      { value: "auto", label: "Auto" },
      { value: "manual", label: "Manual" }
    ]
    value: panel.autoLevel ? "auto" : "manual"
    onChanged: (v) => {
      Store.setOptimistic("autoLevel", v === "auto")
      panel.send(["mode", v])
    }
  }

  Ui.Slider {
    width: parent.width
    label: "Gain"
    showValue: true
    minimum: 0
    maximum: 36
    step: 1
    integer: true
    value: panel.gainDb
    enabled: !panel.autoLevel
    formatValue: (v) => Math.round(v) + " dB"
    onMoved: (v) => {
      Store.setOptimistic("gainDb", Math.round(v))
      panel.send(["gain", String(Math.round(v))])
    }
  }

  Ui.Slider {
    width: parent.width
    label: "Tone"
    showValue: true
    minimum: -100
    maximum: 100
    step: 1
    integer: true
    value: panel.tonePct
    formatValue: (v) => Math.round(v) === 0 ? "Natural" : (Math.round(v) < 0 ? "Dark " : "Bright ") + Math.abs(Math.round(v))
    onMoved: (v) => {
      Store.setOptimistic("tonePct", Math.round(v))
      panel.send(["tone", String(Math.round(v))])
    }
  }

  // ---------- DSP ----------
  Ui.Separator { width: parent.width }

  Ui.SectionHeader { text: "DSP" }

  Ui.ButtonGroup {
    width: parent.width
    options: [
      { value: "0", label: "No filter" },
      { value: "1", label: "75 Hz" },
      { value: "2", label: "150 Hz" }
    ]
    value: String(panel.hpfMode)
    onChanged: (v) => {
      var n = Number(v)
      Store.setOptimistic("hpfMode", n)
      panel.send(["hpf", n === 0 ? "off" : (n === 1 ? "75" : "150")])
    }
  }

  Ui.PanelRow {
    width: parent.width
    text: "Denoiser"
    trailingControl: Component {
      Ui.ToggleSwitch {
        checked: panel.denoiserOn
        panelFocusable: true
        onToggled: panel.setFlag(["denoiser"], !panel.denoiserOn, "denoiserOn")
      }
    }
  }

  Ui.PanelRow {
    width: parent.width
    text: "Pop stopper"
    trailingControl: Component {
      Ui.ToggleSwitch {
        checked: panel.popperStopperOn
        panelFocusable: true
        onToggled: panel.setFlag(["popper"], !panel.popperStopperOn, "popperStopperOn")
      }
    }
  }

  Ui.PanelRow {
    width: parent.width
    text: "Limiter"
    trailingControl: Component {
      Ui.ToggleSwitch {
        checked: panel.limiterOn
        panelFocusable: true
        onToggled: panel.setFlag(["limiter"], !panel.limiterOn, "limiterOn")
      }
    }
  }

  Ui.ButtonGroup {
    width: parent.width
    options: [
      { value: "0", label: "Off" },
      { value: "1", label: "Light" },
      { value: "2", label: "Medium" },
      { value: "3", label: "Heavy" }
    ]
    value: String(panel.compressorMode)
    onChanged: (v) => {
      var n = Number(v)
      Store.setOptimistic("compressorMode", n)
      panel.send(["compressor", ["off", "light", "medium", "heavy"][n]])
    }
  }

  // ---------- reverb ----------
  Ui.PanelRow {
    width: parent.width
    text: "Reverb"
    trailingControl: Component {
      Ui.ToggleSwitch {
        checked: panel.reverbOutputOn
        panelFocusable: true
        onToggled: panel.setFlag(["reverb"], !panel.reverbOutputOn, "reverbOutputOn")
      }
    }
  }

  Ui.ButtonGroup {
    visible: panel.reverbOutputOn
    width: parent.width
    options: [
      { value: "0", label: "Plate" },
      { value: "1", label: "Hall" },
      { value: "2", label: "Studio" }
    ]
    value: String(panel.reverbType)
    onChanged: (v) => {
      var n = Number(v)
      Store.setOptimistic("reverbType", n)
      panel.send(["reverb", "type", ["plate", "hall", "studio"][n]])
    }
  }

  Ui.Slider {
    visible: panel.reverbOutputOn
    width: parent.width
    label: "Intensity"
    showValue: true
    minimum: 0
    maximum: 100
    step: 1
    integer: true
    value: panel.reverbIntensity
    onMoved: (v) => {
      Store.setOptimistic("reverbIntensity", Math.round(v))
      panel.send(["reverb", "intensity", String(Math.round(v))])
    }
  }

  Ui.PanelRow {
    visible: panel.reverbOutputOn
    width: parent.width
    text: "Reverb in monitor"
    trailingControl: Component {
      Ui.ToggleSwitch {
        checked: panel.reverbMonitorOn
        panelFocusable: true
        onToggled: panel.setFlag(["reverb", "monitor"], !panel.reverbMonitorOn, "reverbMonitorOn")
      }
    }
  }

  // ---------- monitor ----------
  Ui.Separator { width: parent.width }

  Ui.SectionHeader { text: "MONITOR" }

  Ui.Slider {
    width: parent.width
    label: "Mic"
    showValue: true
    minimum: 0
    maximum: 100
    step: 1
    integer: true
    value: panel.micLevel
    onMoved: (v) => {
      Store.setOptimistic("micLevel", Math.round(v))
      panel.send(["monitor", "mic", String(Math.round(v))])
    }
  }

  Ui.Slider {
    width: parent.width
    label: "Playback"
    showValue: true
    minimum: 0
    maximum: 100
    step: 1
    integer: true
    value: panel.playbackLevel
    onMoved: (v) => {
      Store.setOptimistic("playbackLevel", Math.round(v))
      panel.send(["monitor", "playback", String(Math.round(v))])
    }
  }

  // ---------- presets ----------
  Ui.Separator { width: parent.width }

  Ui.SectionHeader { text: "PRESETS" }

  Ui.ButtonGroup {
    width: parent.width
    options: [
      { value: "neutral", label: "Neutral" },
      { value: "factory", label: "Factory" }
    ]
    value: ""
    onChanged: (v) => panel.send(["preset", v])
  }
}
