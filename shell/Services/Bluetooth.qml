pragma Singleton

import QtQuick
import Quickshell
import Quickshell.Bluetooth as QsBt

// Bluetooth adapter and devices from Quickshell.Bluetooth (BlueZ). Used by the
// bluetooth widget and panel. The import is qualified because this file shares
// its name with the Quickshell type.
Singleton {
  id: root

  readonly property var adapter: QsBt.Bluetooth.defaultAdapter || null
  readonly property bool available: root.adapter !== null
  readonly property bool enabled: root.available && root.adapter.enabled === true
  readonly property bool discovering: root.available && root.adapter.discovering === true
  readonly property var allDevices: QsBt.Bluetooth.devices ? QsBt.Bluetooth.devices.values : []

  readonly property var connectedDevices: root.allDevices.filter(function(d) {
    return !!d && d.connected === true
  })

  // Connected first, then paired, then the rest; each group by name.
  readonly property var devices: {
    var list = root.allDevices.filter(function(d) { return !!d })
    list.sort(function(a, b) {
      var ra = root.rank(a), rb = root.rank(b)
      if (ra !== rb) return ra - rb
      return root.deviceLabel(a).localeCompare(root.deviceLabel(b))
    })
    return list
  }

  function rank(device) {
    if (device.connected) return 0
    if (device.paired || device.bonded) return 1
    return 2
  }

  function deviceLabel(device) {
    if (!device) return ""
    return String(device.name || device.deviceName || device.address || "")
  }

  function setEnabled(on) {
    if (root.available) root.adapter.enabled = !!on
  }

  function toggle() {
    root.setEnabled(!root.enabled)
  }

  // Discovery runs only while the bluetooth panel is open.
  function setDiscovering(on) {
    if (root.available) root.adapter.discovering = !!on
  }

  function connectDevice(device) {
    if (device) device.connect()
  }

  function disconnectDevice(device) {
    if (device) device.disconnect()
  }

  function pairDevice(device) {
    if (device) device.pair()
  }

  function forgetDevice(device) {
    if (device) device.forget()
  }
}
