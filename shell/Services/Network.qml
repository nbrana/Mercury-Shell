pragma Singleton

import QtQuick
import Quickshell
import Quickshell.Networking as QsNet

// Wi-Fi and wired state from Quickshell.Networking (NetworkManager backend).
// The panel and the bar read wifiEnabled, activeName, strength, networks and kind.
// Each entry of `networks` carries `native`, the Quickshell WifiNetwork, for actions.
Singleton {
  id: root

  readonly property var devices: QsNet.Networking.devices ? QsNet.Networking.devices.values : []
  readonly property var wifiDevice: root.findDevice(QsNet.DeviceType.Wifi)
  readonly property var wiredDevice: root.findDevice(QsNet.DeviceType.Wired)

  readonly property bool wifiEnabled: QsNet.Networking.wifiEnabled === true
  readonly property bool wifiAvailable: root.wifiDevice !== null
  readonly property bool wiredConnected: !!root.wiredDevice && root.wiredDevice.connected === true

  // Scanned Wi-Fi networks, connected first, then by signal.
  readonly property var networks: root.wifiDevice ? root.mapNetworks(root.wifiDevice.networks) : []
  readonly property var activeNetwork: {
    for (var i = 0; i < root.networks.length; i++) {
      if (root.networks[i].connected) return root.networks[i]
    }
    return null
  }

  // "wired", "wifi" or "" for none. Wired wins when both are up.
  readonly property string kind: root.wiredConnected ? "wired" : (root.activeNetwork ? "wifi" : "")
  readonly property bool connected: root.kind !== ""
  readonly property string activeName: root.wiredConnected ? "Wired" : (root.activeNetwork ? root.activeNetwork.name : "")
  // 0 to 100. Wired connections report 100.
  readonly property int strength: root.wiredConnected ? 100 : (root.activeNetwork ? root.activeNetwork.signal : 0)

  // none, portal, limited, full or unknown (NetworkManager's connectivity check).
  readonly property string connectivity: {
    var c = QsNet.Networking.connectivity
    if (c === QsNet.NetworkConnectivity.Full) return "full"
    if (c === QsNet.NetworkConnectivity.Limited) return "limited"
    if (c === QsNet.NetworkConnectivity.Portal) return "portal"
    if (c === QsNet.NetworkConnectivity.None) return "none"
    return "unknown"
  }

  function findDevice(type) {
    for (var i = 0; i < root.devices.length; i++) {
      var d = root.devices[i]
      if (d && d.type === type) return d
    }
    return null
  }

  function mapNetworks(model) {
    var list = model && model.values ? model.values : []
    var out = []
    for (var i = 0; i < list.length; i++) {
      var n = list[i]
      if (!n) continue
      var s = Number(n.signalStrength) || 0
      out.push({
        name: String(n.name || ""),
        connected: n.connected === true,
        known: n.known === true,
        // Quickshell reports 0 to 1; scale it to a percentage.
        signal: Math.round(s <= 1 ? s * 100 : s),
        secured: n.security !== undefined && n.security !== QsNet.WifiSecurityType.Open,
        native: n
      })
    }
    out.sort(function(a, b) {
      if (a.connected !== b.connected) return a.connected ? -1 : 1
      return b.signal - a.signal
    })
    return out
  }

  function setWifiEnabled(on) {
    QsNet.Networking.wifiEnabled = !!on
  }

  function toggleWifi() {
    root.setWifiEnabled(!root.wifiEnabled)
  }

  // Wi-Fi scanning runs only while the network panel is open.
  function setScanning(on) {
    if (root.wifiDevice) root.wifiDevice.scannerEnabled = !!on
  }

  // Connect to a known or open network. Secured, unknown ones need connectWithPsk.
  function connectTo(net) {
    if (net && net.native) net.native.connect()
  }

  function connectWithPsk(net, psk) {
    if (net && net.native) net.native.connectWithPsk(String(psk))
  }

  function disconnect(net) {
    if (net && net.native) net.native.disconnect()
  }

  function forget(net) {
    if (net && net.native) net.native.forget()
  }

  function disconnectWired() {
    if (root.wiredDevice) root.wiredDevice.disconnect()
  }
}
