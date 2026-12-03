pragma Singleton

import QtQuick
import Quickshell
import Quickshell.Bluetooth as QsBt
import Quickshell.Services.Pipewire
import qs.Commons

// Bluetooth adapter and devices from Quickshell.Bluetooth (BlueZ). Used by the bluetooth widget
// and panel. Ported from omarchy/shell/plugins/panels/bluetooth (its Model.js and the sequencing
// in omarchy-bluetooth). The import is qualified because this file shares its name with the
// Quickshell type.
//   State: available, enabled, discovering, devices (all, connected first), connectedDevices,
//     knownDevices (paired, bonded or trusted), discoveredDevices (the rest; nameless ones
//     are left out).
//   Rows for Repeaters: connectedRows, knownRows, discoveredRows ([{ address, name, connected,
//     batteryAvailable, battery }]); deviceFor(address) resolves one.
//   In flight: pendingAction(address) -> "" | "pairing" | "connecting" | "disconnecting" |
//     "forgetting". Cleared when BlueZ catches up, or after 20 s.
//   Actions: setEnabled(on), toggle(), connectDevice(d) (an unknown device is paired, then
//     trusted, then connected), disconnectDevice(d), pairDevice(d), forgetDevice(d),
//     deviceLabel(d), deviceGlyph(d).
//   Audio: when a device finishes connecting and has a PipeWire sink, that sink becomes the
//     default output (Audio.setDefaultSink, which also moves the playing streams).
//   Discovery: requestScan(true/false) from the panel while it is open; scanning is kept on
//     while anyone asks and is stopped once nobody does (only a scan this shell started).
Singleton {
  id: root

  readonly property var adapter: QsBt.Bluetooth.defaultAdapter || null
  readonly property bool available: root.adapter !== null
  readonly property bool enabled: root.available && root.adapter.enabled === true
  readonly property bool discovering: root.available && root.adapter.discovering === true
  readonly property var allDevices: QsBt.Bluetooth.devices ? QsBt.Bluetooth.devices.values : []

  // --- grouping --------------------------------------------------------------------------

  function deviceLabel(device) {
    if (!device) return ""
    return String(device.name || device.deviceName || device.address || "").trim()
  }

  function isUuidLike(text) {
    var t = String(text || "").trim()
    return /^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/i.test(t)
      || /^[0-9a-f]{32}$/i.test(t) || /^0x[0-9a-f]{4,32}$/i.test(t)
  }

  function isAddressLike(text) {
    return /^([0-9a-f]{2}[:-]){5}[0-9a-f]{2}$/i.test(String(text || "").trim())
  }

  // A device that only advertises its address or a UUID is noise in a scan.
  function hasHumanName(device) {
    var label = String(device.name || device.deviceName || "").trim()
    return label !== "" && !root.isUuidLike(label) && !root.isAddressLike(label)
  }

  function isKnown(device) {
    return device.paired === true || device.bonded === true || device.trusted === true
  }

  function byLabel(list) {
    list.sort(function(a, b) { return root.deviceLabel(a).localeCompare(root.deviceLabel(b)) })
    return list
  }

  readonly property var connectedDevices: root.byLabel(root.allDevices.filter(function(d) {
    return !!d && d.connected === true
  }))
  readonly property var knownDevices: root.byLabel(root.allDevices.filter(function(d) {
    return !!d && d.connected !== true && root.isKnown(d)
  }))
  readonly property var discoveredDevices: root.byLabel(root.allDevices.filter(function(d) {
    return !!d && d.connected !== true && !root.isKnown(d) && root.hasHumanName(d)
  }))
  readonly property var devices: root.connectedDevices.concat(root.knownDevices, root.discoveredDevices)

  // BlueZ can destroy a device object while a delegate still holds it; rows hold primitives.
  function deviceRow(d) {
    return {
      address: String(d.address || ""),
      name: root.deviceLabel(d),
      connected: d.connected === true,
      batteryAvailable: d.batteryAvailable === true,
      battery: d.battery !== undefined ? Number(d.battery) : 0
    }
  }

  readonly property var connectedRows: root.connectedDevices.map(root.deviceRow)
  readonly property var knownRows: root.knownDevices.map(root.deviceRow)
  readonly property var discoveredRows: root.discoveredDevices.map(root.deviceRow)

  function deviceFor(address) {
    if (!address) return null
    for (let i = 0; i < root.allDevices.length; i++) {
      let d = root.allDevices[i]
      if (d && String(d.address) === address) return d
    }
    return null
  }

  function deviceGlyph(device) {
    var icon = String(device && device.icon || "").toLowerCase()
    if (icon.indexOf("headset") !== -1 || icon.indexOf("headphone") !== -1) return "󰋋"  // U+F02CB
    if (icon.indexOf("keyboard") !== -1) return "󰌌"   // U+F030C keyboard
    if (icon.indexOf("mouse") !== -1) return "󰍽"      // U+F037D mouse
    if (icon.indexOf("phone") !== -1) return "󰄜"      // U+F011C cellphone
    if (icon.indexOf("audio") !== -1) return "󰓃"      // U+F04C3 speaker
    return device && device.connected ? "󰂱" : "󰂯"
  }

  // --- in-flight actions -----------------------------------------------------------------

  property var pendingActions: ({})

  function pendingAction(address) {
    return address && root.pendingActions[address] ? root.pendingActions[address] : ""
  }

  function setPending(address, action) {
    if (!address) return
    var next = {}
    for (let key in root.pendingActions) next[key] = root.pendingActions[key]
    if (action) next[address] = action
    else delete next[address]
    root.pendingActions = next
    if (action) pendingTimeout.restart()
  }

  // Moves each in-flight action on when BlueZ reports the step done: a fresh pairing gets
  // trusted, then connected; a finished connection hands its audio to PipeWire's default.
  function syncPending() {
    for (let address in root.pendingActions) {
      let action = root.pendingActions[address]
      let d = root.deviceFor(address)
      if (action === "pairing") {
        if (d && (d.paired || d.bonded)) {
          d.trusted = true
          root.setPending(address, "connecting")
          d.connect()
        } else if (d && !d.pairing && pairFailTimer.address === address && !pairFailTimer.running) {
          root.setPending(address, "")
        }
      } else if (action === "connecting" && d && d.connected) {
        root.setPending(address, "")
        root.scheduleAudioSwitch(d)
      } else if (action === "disconnecting" && (!d || !d.connected)) {
        root.setPending(address, "")
      } else if (action === "forgetting" && (!d || !root.isKnown(d))) {
        root.setPending(address, "")
      }
    }
  }

  onAllDevicesChanged: root.syncPending()
  onConnectedDevicesChanged: root.syncPending()
  onKnownDevicesChanged: root.syncPending()

  // Paired/connected flips do not always reshuffle the lists; poll while anything is pending.
  Timer {
    interval: 500
    repeat: true
    running: Object.keys(root.pendingActions).length > 0
    onTriggered: root.syncPending()
  }

  Timer {
    id: pendingTimeout
    interval: 20000
    onTriggered: root.pendingActions = ({})
  }

  // A pairing that never started (device out of range, refused) ends after a moment.
  Timer {
    id: pairFailTimer
    property string address: ""
    interval: 4000
    onTriggered: root.syncPending()
  }

  function setEnabled(on) {
    if (root.available) root.adapter.enabled = !!on
  }

  function toggle() {
    root.setEnabled(!root.enabled)
  }

  function connectDevice(device) {
    if (!device || device.connected) return
    if (root.isKnown(device)) {
      if (!device.trusted && (device.paired || device.bonded)) device.trusted = true
      root.setPending(String(device.address), "connecting")
      device.connect()
    } else {
      root.pairDevice(device)
    }
  }

  // Pair, then trust, then connect (the rest happens in syncPending).
  function pairDevice(device) {
    if (!device) return
    var address = String(device.address)
    root.setPending(address, "pairing")
    pairFailTimer.address = address
    pairFailTimer.restart()
    device.pair()
  }

  function disconnectDevice(device) {
    if (!device || !device.connected) return
    root.setPending(String(device.address), "disconnecting")
    device.disconnect()
  }

  function forgetDevice(device) {
    if (!device) return
    root.setPending(String(device.address), "forgetting")
    device.forget()
  }

  // --- default audio output on connect ---------------------------------------------------

  property var audioSwitchDevice: null
  property int audioSwitchAttempts: 0

  function normalizedAddress(value) {
    return String(value || "").toLowerCase().replace(/[^0-9a-f]/g, "")
  }

  function sinkFor(device) {
    var address = root.normalizedAddress(device.address)
    var label = String(device.name || "").toLowerCase()
    var nodes = Pipewire.nodes ? Pipewire.nodes.values : []
    for (let i = 0; i < nodes.length; i++) {
      let n = nodes[i]
      if (!n || !n.isSink || n.isStream) continue
      let p = n.ready && n.properties ? n.properties : {}
      // Each field is tested on its own so two fields cannot join into a false match.
      let fields = [n.name, n.description, n.nickname, p["api.bluez5.address"], p["device.description"], p["device.alias"]]
      if (address !== "") {
        for (let f = 0; f < fields.length; f++) {
          if (root.normalizedAddress(fields[f]) === address) return n
        }
      }
      // Name-only fallback, restricted to BlueZ sinks.
      if (label !== "" && String(n.name).indexOf("bluez") === 0) {
        for (let g = 0; g < fields.length; g++) {
          if (String(fields[g] || "").toLowerCase().indexOf(label) !== -1) return n
        }
      }
    }
    return null
  }

  function scheduleAudioSwitch(device) {
    root.audioSwitchDevice = { address: String(device.address || ""), name: String(device.name || "") }
    root.audioSwitchAttempts = 0
    audioSwitchTimer.restart()
  }

  // PipeWire adds the headset's sink a moment after BlueZ reports it connected.
  Timer {
    id: audioSwitchTimer
    interval: 500
    onTriggered: {
      if (!root.audioSwitchDevice) return
      var sink = root.sinkFor(root.audioSwitchDevice)
      if (sink) {
        Audio.setDefaultSink(sink)
        root.audioSwitchDevice = null
        return
      }
      root.audioSwitchAttempts++
      if (root.audioSwitchAttempts >= 8) root.audioSwitchDevice = null
      else audioSwitchTimer.restart()
    }
  }

  // --- discovery (only while a panel asks) -------------------------------------------------

  property int scanRequests: 0
  // Set when this shell starts discovery; only then does it stop it again.
  property bool owesStop: false

  function requestScan(on) {
    root.scanRequests = Math.max(0, root.scanRequests + (on ? 1 : -1))
    if (on && root.discovering) root.owesStop = true
  }

  // BlueZ refuses StartDiscovery while the adapter powers up, and discovery can time out:
  // keep nudging it on while asked.
  Timer {
    interval: 1000
    repeat: true
    triggeredOnStart: true
    running: root.scanRequests > 0 && root.enabled && !root.discovering
    onTriggered: {
      root.owesStop = true
      root.adapter.discovering = true
    }
  }

  // Stop is bound to the confirmed state: a stop written while a start is still unconfirmed
  // can be swallowed, so retry a few times.
  Timer {
    id: stopTimer
    property int attempts: 0
    interval: 1000
    repeat: true
    triggeredOnStart: true
    running: root.scanRequests === 0 && root.owesStop && root.discovering
    onRunningChanged: if (running) stopTimer.attempts = 0
    onTriggered: {
      stopTimer.attempts++
      if (stopTimer.attempts > 3) {
        root.owesStop = false
        return
      }
      root.adapter.discovering = false
    }
  }

  Connections {
    target: root.adapter
    function onDiscoveringChanged() {
      if (!root.adapter.discovering) root.owesStop = false
    }
  }

  function setDiscovering(on) {
    root.requestScan(on)
  }
}
