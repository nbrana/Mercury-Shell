pragma ComponentBehavior: Bound

import QtQuick
import Quickshell
import qs.Commons
import qs.Ui as Ui
import "."
import "CameraPanelStore.js" as Store

// Camera panel (id "camera"), for the camera chip. Port of omarchy/shell/plugins/panels/camera
// onto the webcam's own V4L2 controls (bin/mercury-camera-ctl, v4l2-ctl from v4l-utils)
// instead of Omarchy's software relay. The chip shows only while an app has a webcam open,
// or while this panel is open (as in Omarchy).
//   Hero: the camera, whether it is streaming and its frame size, and Reset (every control
//   back to the camera's default).
//   With several cameras, pills pick which one to tune (the streaming one first).
//   One row per control the camera offers: sliders (brightness, contrast, saturation,
//   gamma, tint, warmth, sharpness, exposure, gain, ...), switches (auto white balance,
//   autofocus) and pills (exposure mode, anti-flicker). Dimmed controls are switched off by
//   an automatic mode. Right click or Enter on a slider resets that one.
// Changes apply live while dragging, are saved per camera, and are put back each time the
// camera starts streaming again.
// API for the chip: available (v4l2-ctl and a capture device), cameraActive (an app has the
// camera open), activeName.
PanelPopup {
  id: panel

  panelId: "camera"
  implicitWidth: Ui.UiStyle.space(380)

  readonly property string tool: Quickshell.shellDir + "/../bin/mercury-camera-ctl"
  readonly property bool toolReady: Util.has("v4l2-ctl")

  property bool available: false
  property bool cameraActive: false
  property string activeName: ""
  property string activeDevice: ""
  property var devices: []
  property bool leading: false

  property string selectedDevice: ""
  property var status: null
  property bool busy: false
  property string error: ""

  readonly property var controls: panel.status && panel.status.controls
    ? panel.status.controls.filter(function(c) { return !c.readOnly })
    : []
  readonly property bool privacyClosed: {
    var list = panel.status && panel.status.controls ? panel.status.controls : []
    for (let i = 0; i < list.length; i++) if (list[i].name === "privacy" && list[i].value === 1) return true
    return false
  }
  readonly property string shownDevice: panel.selectedDevice !== "" ? panel.selectedDevice
    : (panel.activeDevice !== "" ? panel.activeDevice : (panel.devices.length > 0 ? panel.devices[0].device : ""))

  // Called by the store with the shared state.
  function sync(state, isLeader) {
    panel.available = panel.toolReady && state.available === true
    panel.cameraActive = !!state.active
    panel.activeName = state.active ? String(state.active.name) : ""
    panel.activeDevice = state.active ? String(state.active.device) : ""
    panel.devices = state.devices || []
    panel.leading = isLeader
  }

  Component.onCompleted: Store.register(panel)
  Component.onDestruction: Store.unregister(panel)

  function listDevices() {
    if (!panel.toolReady) {
      Store.setDevices([])
      return
    }
    Util.capture([panel.tool, "list"], function(out, code) {
      if (code !== 0) return
      try {
        Store.setDevices(JSON.parse(out))
      } catch (e) {
        Store.setDevices([])
      }
    })
  }

  function probe() {
    Util.capture([panel.tool, "active"], function(out, code) {
      if (code !== 0) return
      if (Store.setActive(out) && Store.state.active) {
        // A camera just started streaming: put its saved values back.
        Util.capture([panel.tool, "apply", "--device", String(Store.state.active.device)], function() {
          panel.listDevices()
          if (panel.opened) panel.refreshStatus()
        })
      }
    })
  }

  // Only the leading panel polls; the others follow through the store.
  Timer {
    interval: 3000
    repeat: true
    triggeredOnStart: true
    running: panel.leading && panel.toolReady
    onTriggered: panel.probe()
  }

  Timer {
    interval: 30000
    repeat: true
    triggeredOnStart: true
    running: panel.leading
    onTriggered: panel.listDevices()
  }

  function refreshStatus() {
    if (panel.shownDevice === "" || panel.busy) return
    Util.capture([panel.tool, "status", "--device", panel.shownDevice], function(out, code) {
      if (code !== 0 || liveTimer.running || panel.busy) return
      try {
        panel.status = JSON.parse(out)
        panel.error = ""
      } catch (e) {
        panel.error = "Could not read the camera's controls."
      }
    })
  }

  onOpenedChanged: {
    if (panel.opened) {
      panel.selectedDevice = ""
      panel.listDevices()
      panel.refreshStatus()
    }
  }
  onShownDeviceChanged: if (panel.opened) panel.refreshStatus()

  Timer {
    interval: 4000
    repeat: true
    running: panel.opened
    onTriggered: panel.refreshStatus()
  }

  // ---- writes: one v4l2-ctl at a time, the newest value wins ----

  property var pending: ({})

  function setLocal(name, value) {
    if (!panel.status) return
    var copy = JSON.parse(JSON.stringify(panel.status))
    for (let i = 0; i < copy.controls.length; i++) if (copy.controls[i].name === name) copy.controls[i].value = value
    panel.status = copy
  }

  function write(name, value, final) {
    var next = {}
    for (let key in panel.pending) next[key] = panel.pending[key]
    next[name] = value
    panel.pending = next
    if (final) {
      panel.setLocal(name, value)
      liveTimer.stop()
      panel.flush(true)
    } else if (!liveTimer.running) {
      liveTimer.start()
    }
  }

  property bool refreshAfter: false

  function flush(thenRefresh) {
    if (thenRefresh) panel.refreshAfter = true
    if (panel.busy) return
    var args = []
    for (let key in panel.pending) args.push(key + "=" + Math.round(panel.pending[key]))
    if (args.length === 0) {
      if (panel.refreshAfter) {
        panel.refreshAfter = false
        panel.refreshStatus()
      }
      return
    }
    panel.pending = ({})
    panel.busy = true
    Util.capture([panel.tool, "set", "--device", panel.shownDevice].concat(args), function(out, code) {
      panel.busy = false
      if (code !== 0) panel.error = "The camera refused that value."
      panel.flush(false)
    })
  }

  // Live updates while dragging, about every 80 ms.
  Timer {
    id: liveTimer
    interval: 80
    onTriggered: panel.flush(false)
  }

  function reset(names) {
    if (panel.shownDevice === "") return
    panel.pending = ({})
    panel.busy = true
    Util.capture([panel.tool, "reset", "--device", panel.shownDevice].concat(names || []), function() {
      panel.busy = false
      panel.refreshStatus()
    })
  }

  // ---------- hero ----------
  Ui.PanelHero {
    width: parent.width
    glyph: "󰄀"
    title: panel.status && panel.status.name ? panel.status.name : (panel.activeName || "Camera")
    meta: !panel.toolReady ? "Not available"
      : (panel.status && panel.status.active ? "Streaming" : "Idle")
        + (panel.status && panel.status.format ? " · " + String(panel.status.format).replace("/", "×") : "")
    trailingControl: Component {
      Ui.PanelActionButton {
        iconText: "󰑓"
        tooltipText: "Reset every control"
        enabled: !panel.busy && Store.isModified(panel.controls)
        opacity: enabled ? 1 : 0.4
        onClicked: panel.reset([])
      }
    }
  }

  Text {
    visible: !panel.toolReady
    width: parent.width
    wrapMode: Text.WordWrap
    textFormat: Text.PlainText
    text: "Install v4l-utils (v4l2-ctl) to tune the webcam."
    color: Theme.muted
    font.family: Theme.fontFamily
    font.pixelSize: Ui.UiStyle.fontSmall
  }

  DisplayPanelPills {
    visible: panel.devices.length > 1
    width: parent.width
    options: panel.devices.map(function(d) {
      return { value: d.device, label: d.name, tooltip: d.device + (d.active ? " (streaming)" : "") }
    })
    value: panel.shownDevice
    onChanged: (v) => panel.selectedDevice = v
  }

  Text {
    visible: panel.privacyClosed
    width: parent.width
    wrapMode: Text.WordWrap
    textFormat: Text.PlainText
    text: "The privacy shutter is closed."
    color: Theme.warning
    font.family: Theme.fontFamily
    font.pixelSize: Ui.UiStyle.fontSmall
  }

  Ui.Separator {
    visible: panel.controls.length > 0
    width: parent.width
  }

  Ui.SectionHeader {
    visible: panel.controls.length > 0
    text: "PICTURE"
  }

  Repeater {
    model: panel.controls

    delegate: CameraPanelControl {
      required property var modelData
      control: modelData
      width: panel.contentArea.width
      onEdited: (name, value, final) => panel.write(name, value, final)
      onResetRequested: (name) => panel.reset([name])
    }
  }

  Text {
    visible: panel.toolReady && panel.status !== null && panel.controls.length === 0
    width: parent.width
    wrapMode: Text.WordWrap
    textFormat: Text.PlainText
    text: "This camera has no adjustable controls."
    color: Theme.muted
    font.family: Theme.fontFamily
    font.pixelSize: Ui.UiStyle.fontSmall
  }

  Text {
    visible: panel.error !== ""
    width: parent.width
    wrapMode: Text.WordWrap
    textFormat: Text.PlainText
    text: panel.error
    color: Theme.warning
    font.family: Theme.fontFamily
    font.pixelSize: Ui.UiStyle.fontSmall
  }

  Text {
    visible: panel.controls.length > 0
    width: parent.width
    wrapMode: Text.WordWrap
    textFormat: Text.PlainText
    text: "Saved for this camera and restored whenever it starts."
    color: Theme.muted
    font.family: Theme.fontFamily
    font.pixelSize: Ui.UiStyle.fontSmall
  }
}
