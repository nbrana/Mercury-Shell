pragma Singleton
pragma ComponentBehavior: Bound

import QtQuick
import Quickshell
import Quickshell.Io
import Quickshell.Networking as QsNet
import qs.Commons
import "NetworkModel.js" as Model

// Network state and actions (port of Omarchy's network panel logic, on niri/Mercury).
// Wi-Fi and wired state come from Quickshell.Networking (NetworkManager). Details,
// band, DNS, QR and the speed tests use bin/mercury-network-* and mercury-disk-speedtest,
// called by path from the shell's own bin/ so they work before mercury-install links them.
//
// State
//   wifiEnabled, wifiAvailable, wiredConnected, wifiDevice (native), kind ("wired" |
//   "wifi" | ""), connected, activeName, strength (0-100), activeNetwork (row or null)
//   networks: rows { ssid, name, connected, known, signal, secured, needsPassword,
//     stateChanging, enterprise }, primitives only (a live WifiNetwork in model data
//     can dangle after a scan). networkForSsid(ssid) gives the native object.
//   connectivity: none | portal | limited | full | unknown. Limited only counts after it
//     has held for 8 s (NetworkManager reports it for every fresh link). restricted is
//     portal or limited. hasCaptivePortal. Checks re-run every 10 s while restricted.
//   Actions in flight: actionSsid, actionKind (connect | disconnect | forget | hidden),
//     busy; failures: errorSsid, errorText; promptSsid (a network whose password is
//     wanted again after a wrong one). Each action times out after 35 s.
//   Details (polled every 1.5 s while detailsWanted > 0, i.e. a panel is open): info
//     (mercury-network-status --verbose keys), downRate, upRate (bytes/s), rxBytes,
//     txBytes, routerPing, internetPing (ms, -1 lost), packetLoss (%), pingSamples.
//   band: { band, selected, available }; dns: { provider, servers }; dnsBusy, bandBusy,
//     dnsError, bandError.
//   Overlays: qrOpen, qrIface, speedtestOpen, diskSpeedtestOpen.
// Actions
//   setWifiEnabled(on), toggleWifi(), setScanning(on), rescan(), connectTo(rowOrSsid),
//   connectWithPsk(rowOrSsid, psk), disconnect(rowOrSsid), forget(rowOrSsid),
//   disconnectWired(), connectHidden(ssid, password), clearError(),
//   revealPassword(ssid, done(text, ok)), copy(text), checkConnectivity(),
//   openCaptivePortal(), refreshDetails(), setBand(b), setDns(provider, servers[]),
//   runInTerminal(title, argv), showQr(iface), hideQr(), runSpeedtest(),
//   runDiskSpeedtest(), closeOverlays(), script(name) -> path.
// IPC target `network`: status, toggleWifi, qr, speedtest, diskSpeedtest, portal, check,
//   closeOverlays.
Singleton {
  id: root

  readonly property string binDir: Quickshell.shellDir + "/../bin/"
  function script(name) {
    return root.binDir + name
  }

  // --- devices and Wi-Fi ------------------------------------------------------

  readonly property var devices: QsNet.Networking.devices ? QsNet.Networking.devices.values : []
  readonly property var wifiDevice: root.findDevice(QsNet.DeviceType.Wifi)
  readonly property var wiredDevice: root.findDevice(QsNet.DeviceType.Wired)

  readonly property bool wifiEnabled: QsNet.Networking.wifiEnabled === true
  readonly property bool wifiHardwareEnabled: QsNet.Networking.wifiHardwareEnabled !== false
  readonly property bool wifiAvailable: root.wifiDevice !== null
  readonly property bool wiredConnected: !!root.wiredDevice && root.wiredDevice.connected === true
  readonly property bool wiredLink: !!root.wiredDevice && root.wiredDevice.hasLink === true
  readonly property int wiredSpeed: root.wiredDevice ? Number(root.wiredDevice.linkSpeed) || 0 : 0

  readonly property var nativeNetworks: root.wifiDevice && root.wifiDevice.networks ? root.wifiDevice.networks.values : []
  // Rows on screen while a password is typed keep their order (set by the panel).
  property var heldRows: []
  readonly property var networks: Model.sortRows(root.mapNetworks(root.nativeNetworks), root.heldRows)
  readonly property var activeNetwork: {
    for (let i = 0; i < root.networks.length; i++) {
      if (root.networks[i].connected) return root.networks[i]
    }
    return null
  }

  readonly property string kind: root.wiredConnected ? "wired" : (root.activeNetwork ? "wifi" : "")
  readonly property bool connected: root.kind !== ""
  readonly property string activeName: root.wiredConnected ? "Wired" : (root.activeNetwork ? root.activeNetwork.ssid : "")
  readonly property int strength: {
    if (root.wiredConnected) return 100
    if (!root.activeNetwork) return 0
    if (root.activeNetwork.signal > 0) return root.activeNetwork.signal
    var fromDbm = Model.dbmToPercent(root.info.signal_dbm)
    return fromDbm > 0 ? fromDbm : 0
  }

  // --- connectivity -----------------------------------------------------------

  readonly property bool connectivityChecksEnabled: QsNet.Networking.connectivityCheckEnabled !== false
  readonly property int rawConnectivity: QsNet.Networking.connectivity
  property bool limitedSettled: false
  readonly property string connectivity: {
    if (!root.connected) return "none"
    if (!root.connectivityChecksEnabled) return "unknown"
    var c = root.rawConnectivity
    if (c === QsNet.NetworkConnectivity.Portal) return "portal"
    if (c === QsNet.NetworkConnectivity.Limited) return root.limitedSettled ? "limited" : "unknown"
    if (c === QsNet.NetworkConnectivity.Full) return "full"
    if (c === QsNet.NetworkConnectivity.None) return "none"
    return "unknown"
  }
  readonly property bool hasCaptivePortal: root.connectivity === "portal"
  readonly property bool restricted: root.connectivity === "portal" || root.connectivity === "limited"

  onRawConnectivityChanged: {
    if (root.rawConnectivity === QsNet.NetworkConnectivity.Limited) {
      if (!root.limitedSettled) limitedTimer.restart()
    } else {
      limitedTimer.stop()
      root.limitedSettled = false
    }
  }

  Timer {
    id: limitedTimer
    interval: 8000
    onTriggered: root.limitedSettled = root.rawConnectivity === QsNet.NetworkConnectivity.Limited
  }

  // While a sign-in is pending, keep checking (even with the panel closed).
  Timer {
    interval: 10000
    repeat: true
    running: root.restricted && root.connectivityChecksEnabled
    onTriggered: root.checkConnectivity()
  }

  function checkConnectivity() {
    if (root.connectivityChecksEnabled && root.connected && QsNet.Networking.canCheckConnectivity !== false)
      QsNet.Networking.checkConnectivity()
  }

  function openCaptivePortal() {
    Util.run([root.script("mercury-network-captive-portal"), Model.captivePortalUrl])
  }

  // --- rows -------------------------------------------------------------------

  function findDevice(type) {
    for (let i = 0; i < root.devices.length; i++) {
      let d = root.devices[i]
      if (d && d.type === type) return d
    }
    return null
  }

  function isOpenSecurity(security) {
    return security === QsNet.WifiSecurityType.Open || security === QsNet.WifiSecurityType.Owe
  }

  function isEnterprise(security) {
    return security === QsNet.WifiSecurityType.Wpa2Eap || security === QsNet.WifiSecurityType.WpaEap
      || security === QsNet.WifiSecurityType.Wpa3SuiteB192 || security === QsNet.WifiSecurityType.Leap
      || security === QsNet.WifiSecurityType.DynamicWep
  }

  function mapNetworks(list) {
    var out = []
    var seen = {}
    for (let i = 0; i < list.length; i++) {
      let n = list[i]
      if (!n) continue
      let name = String(n.name || "")
      if (name === "" || seen[name]) continue
      seen[name] = true
      let s = Number(n.signalStrength) || 0
      out.push({
        ssid: name,
        name: name,
        connected: n.connected === true,
        known: n.known === true,
        signal: Math.round(s <= 1 ? s * 100 : s),
        secured: !root.isOpenSecurity(n.security),
        needsPassword: !root.isOpenSecurity(n.security) && n.known !== true,
        enterprise: root.isEnterprise(n.security),
        stateChanging: n.stateChanging === true
      })
    }
    return out
  }

  function ssidOf(rowOrSsid) {
    if (rowOrSsid === null || rowOrSsid === undefined) return ""
    if (typeof rowOrSsid === "string") return rowOrSsid
    return String(rowOrSsid.ssid || rowOrSsid.name || "")
  }

  // The live WifiNetwork for an SSID, or null. Resolve it at the moment of use.
  function networkForSsid(ssid) {
    var list = root.nativeNetworks
    for (let i = 0; i < list.length; i++) {
      if (list[i] && String(list[i].name) === ssid) return list[i]
    }
    return null
  }

  function rowForSsid(ssid) {
    for (let i = 0; i < root.networks.length; i++) {
      if (root.networks[i].ssid === ssid) return root.networks[i]
    }
    return null
  }

  // --- actions ----------------------------------------------------------------

  property string actionSsid: ""
  property string actionKind: ""
  readonly property bool busy: root.actionKind !== ""
  property string errorSsid: ""
  property string errorText: ""
  property string promptSsid: ""

  function setWifiEnabled(on) {
    QsNet.Networking.wifiEnabled = !!on
  }

  function toggleWifi() {
    root.setWifiEnabled(!root.wifiEnabled)
  }

  property int scanRequests: 0
  // Wi-Fi scanning runs only while a network panel is open.
  function setScanning(on) {
    root.scanRequests = Math.max(0, root.scanRequests + (on ? 1 : -1))
    if (root.wifiDevice) root.wifiDevice.scannerEnabled = root.scanRequests > 0
  }

  // Restart the scanner so a fresh scan runs now.
  function rescan() {
    if (!root.wifiDevice) return
    root.wifiDevice.scannerEnabled = false
    rescanTimer.restart()
  }

  Timer {
    id: rescanTimer
    interval: 150
    onTriggered: if (root.wifiDevice) root.wifiDevice.scannerEnabled = true
  }

  function beginAction(kind, ssid) {
    root.actionKind = kind
    root.actionSsid = ssid
    if (root.errorSsid === ssid) {
      root.errorSsid = ""
      root.errorText = ""
    }
    actionTimeout.restart()
  }

  function endAction() {
    actionTimeout.stop()
    root.actionKind = ""
    root.actionSsid = ""
  }

  function fail(ssid, text) {
    root.endAction()
    root.errorSsid = ssid
    root.errorText = text
  }

  function clearError() {
    root.errorSsid = ""
    root.errorText = ""
    root.promptSsid = ""
  }

  // Connect to a saved or open network. A secured one that is not saved needs a
  // password: the panel asks for it and calls connectWithPsk.
  function connectTo(rowOrSsid) {
    var ssid = root.ssidOf(rowOrSsid)
    var net = root.networkForSsid(ssid)
    if (!net) return
    root.promptSsid = ""
    root.beginAction("connect", ssid)
    net.connect()
  }

  function connectWithPsk(rowOrSsid, psk) {
    var ssid = root.ssidOf(rowOrSsid)
    var net = root.networkForSsid(ssid)
    if (!net || typeof net.connectWithPsk !== "function") return
    root.promptSsid = ""
    root.beginAction("connect", ssid)
    net.connectWithPsk(String(psk))
  }

  function disconnect(rowOrSsid) {
    var ssid = root.ssidOf(rowOrSsid)
    var net = root.networkForSsid(ssid)
    if (!net) return
    root.beginAction("disconnect", ssid)
    net.disconnect()
  }

  function forget(rowOrSsid) {
    var ssid = root.ssidOf(rowOrSsid)
    var net = root.networkForSsid(ssid)
    if (!net) return
    root.beginAction("forget", ssid)
    net.forget()
  }

  function disconnectWired() {
    if (root.wiredDevice) root.wiredDevice.disconnect()
  }

  // A hidden network, through mercury-network-wifi (the password goes over stdin).
  function connectHidden(ssid, password) {
    var name = String(ssid || "")
    if (name === "" || hiddenProc.running) return
    var argv = [root.script("mercury-network-wifi"), "hidden"]
    if (root.wifiDevice) argv.push("--interface", String(root.wifiDevice.name))
    if (password) argv.push("--security", "wpa", "--password-stdin")
    else argv.push("--security", "open")
    argv.push("--", name)
    hiddenProc.secret = String(password || "")
    hiddenProc.command = argv
    root.beginAction("hidden", name)
    hiddenProc.running = true
  }

  Process {
    id: hiddenProc
    property string secret: ""
    property string errText: ""
    stdinEnabled: true
    onStarted: {
      if (hiddenProc.secret !== "") hiddenProc.write(hiddenProc.secret + "\n")
      hiddenProc.secret = ""
      hiddenProc.stdinEnabled = false
    }
    stderr: StdioCollector {
      onStreamFinished: hiddenProc.errText = String(text || "").trim()
    }
    onExited: (code) => {
      hiddenProc.stdinEnabled = true
      var ssid = root.actionSsid
      if (code === 0) root.endAction()
      else Qt.callLater(function() { root.fail(ssid, hiddenProc.errText.split("\n").pop() || "Could not connect") })
    }
  }

  // The saved password of a network, for "show password". done(text, ok).
  function revealPassword(ssid, done) {
    var argv = [root.script("mercury-network-password")]
    if (ssid) argv.push("--ssid", String(ssid))
    Util.capture(["sh", "-c", "exec \"$0\" \"$@\" 2>&1"].concat(argv), function(out, code) {
      if (done) done(String(out).trim(), code === 0)
    })
  }

  function copy(text) {
    if (text === undefined || text === null || String(text) === "") return
    Util.run(["wl-copy", "--", String(text)])
  }

  // Opens argv in a terminal that waits for Enter (polkit or sudo prompts land there).
  function runInTerminal(title, argv) {
    Util.run(["xdg-terminal-exec", "--title=" + title, "-e", "bash", "-c",
      '"$@"; echo; read -r -p "Press Enter to close " _', "bash"].concat(argv))
  }

  Timer {
    id: actionTimeout
    interval: 35000
    onTriggered: {
      var kind = root.actionKind
      var text = kind === "disconnect" ? "Timed out disconnecting"
        : kind === "forget" ? "Timed out forgetting" : "Timed out connecting"
      root.fail(root.actionSsid, text)
    }
  }

  // Watches each scanned network for the end of an action and for failures.
  Instantiator {
    model: root.wifiDevice ? root.wifiDevice.networks : null
    delegate: Connections {
      required property var modelData
      target: modelData
      ignoreUnknownSignals: true

      function onConnectionFailed(reason) {
        var ssid = String(modelData.name || "")
        var needs = !root.isOpenSecurity(modelData.security)
        var reasons = QsNet.ConnectionFailReason
        var text = Model.failureText(reason, needs, {
          NoSecrets: reasons.NoSecrets, WifiAuthTimeout: reasons.WifiAuthTimeout,
          WifiNetworkLost: reasons.WifiNetworkLost, WifiClientDisconnected: reasons.WifiClientDisconnected,
          WifiClientFailed: reasons.WifiClientFailed
        })
        var again = Model.shouldReprompt(reason, needs, {
          NoSecrets: reasons.NoSecrets, WifiAuthTimeout: reasons.WifiAuthTimeout
        })
        if (root.actionSsid === ssid || root.actionSsid === "") root.fail(ssid, text)
        if (again) root.promptSsid = ssid
      }

      function onConnectedChanged() {
        var ssid = String(modelData.name || "")
        if (root.actionSsid !== ssid) return
        if (modelData.connected && (root.actionKind === "connect" || root.actionKind === "hidden")) root.endAction()
        else if (!modelData.connected && root.actionKind === "disconnect") root.endAction()
      }

      function onKnownChanged() {
        var ssid = String(modelData.name || "")
        if (root.actionSsid === ssid && root.actionKind === "forget" && !modelData.known) root.endAction()
      }
    }
  }

  // A network that vanished from the scan (forgotten and out of range) ends its action.
  onNetworksChanged: {
    if (root.actionKind === "forget" && root.actionSsid !== "" && !root.rowForSsid(root.actionSsid)) root.endAction()
    if (root.actionKind === "hidden" && root.actionSsid !== "") {
      let row = root.rowForSsid(root.actionSsid)
      if (row && row.connected) root.endAction()
    }
  }

  // --- details: addresses, rates, ping, band, DNS -------------------------------

  // Panels add 1 while open; polling runs only while someone looks.
  property int detailsWanted: 0
  property var info: ({})
  property var throughput: ({})
  property var pingSamples: ({})
  readonly property real downRate: Number(root.throughput.down) || 0
  readonly property real upRate: Number(root.throughput.up) || 0
  readonly property real rxBytes: Number(root.info.rx_bytes) || 0
  readonly property real txBytes: Number(root.info.tx_bytes) || 0
  readonly property real routerPing: root.pingSamples.routerMs !== undefined ? root.pingSamples.routerMs : -1
  readonly property real internetPing: root.pingSamples.internetMs !== undefined ? root.pingSamples.internetMs : -1
  readonly property int packetLoss: Number(root.pingSamples.loss) || 0
  readonly property bool hasPingSamples: !!root.pingSamples.internet && root.pingSamples.internet.length > 0
  readonly property bool hasRouterSamples: !!root.pingSamples.router && root.pingSamples.router.length > 0
  property bool detailsRunning: false

  property var band: ({ band: "", selected: "auto", available: [] })
  property bool bandBusy: false
  property string bandError: ""
  property var dns: ({ provider: "DHCP", servers: [] })
  property bool dnsBusy: false
  property string dnsError: ""
  property string pendingDns: ""

  function wantDetails(on) {
    root.detailsWanted = Math.max(0, root.detailsWanted + (on ? 1 : -1))
    if (root.detailsWanted > 0) {
      root.refreshDetails()
      root.refreshBand()
      root.refreshDns()
      root.checkConnectivity()
    } else {
      root.throughput = ({})
    }
  }

  function refreshDetails() {
    if (root.detailsRunning) return
    root.detailsRunning = true
    Util.capture([root.script("mercury-network-status"), "--verbose"], function(out, code) {
      root.detailsRunning = false
      var next = Model.parseKeyValue(out)
      root.info = next
      root.throughput = Model.throughputState(root.throughput, next, Date.now())
      root.pingSamples = Model.pingState(root.pingSamples, next, 8)
    })
  }

  function refreshBand() {
    if (root.bandBusy) return
    Util.capture([root.script("mercury-network-band"), "status"], function(out, code) {
      if (!root.bandBusy && code === 0) root.band = Model.parseBandStatus(out)
    })
  }

  function setBand(b) {
    if (root.bandBusy || ["auto", "2.4", "5", "6"].indexOf(b) < 0) return
    root.bandBusy = true
    root.bandError = ""
    var previous = root.band
    root.band = { band: previous.band, selected: b, available: previous.available }
    Util.capture(["sh", "-c", "exec \"$0\" \"$@\" 2>&1", root.script("mercury-network-band"), b], function(out, code) {
      root.bandBusy = false
      if (code !== 0) {
        root.band = previous
        root.bandError = String(out).trim().split("\n").pop() || "Could not change the band"
      }
      root.refreshBand()
    })
  }

  function refreshDns() {
    if (root.dnsBusy) return
    Util.capture([root.script("mercury-network-dns"), "status"], function(out, code) {
      if (!root.dnsBusy && code === 0) root.dns = Model.parseDnsStatus(out)
    })
  }

  // provider: DHCP | Cloudflare | Google | Quad9 | AliDNS | Custom (with servers).
  // NetworkManager's polkit rules decide; the session's agent may ask for a password.
  function setDns(provider, servers) {
    if (root.dnsBusy || Model.dnsProviders.indexOf(provider) < 0) return
    var argv = [root.script("mercury-network-dns"), "set", provider]
    if (provider === "Custom") {
      if (!servers || servers.length === 0) return
      argv = argv.concat(servers)
    }
    root.dnsBusy = true
    root.dnsError = ""
    root.pendingDns = provider
    Util.capture(["sh", "-c", "exec \"$0\" \"$@\" 2>&1"].concat(argv), function(out, code) {
      root.dnsBusy = false
      root.pendingDns = ""
      if (code !== 0) root.dnsError = String(out).trim().split("\n").pop() || "Could not change DNS"
      root.refreshDns()
    })
  }

  // The DNS change in a terminal, where NetworkManager's own prompt can ask for a password.
  function setDnsInTerminal(provider, servers) {
    var argv = [root.script("mercury-network-dns"), "set", provider].concat(servers || [])
    root.runInTerminal("DNS", argv)
  }

  Timer {
    interval: 1500
    repeat: true
    running: root.detailsWanted > 0
    onTriggered: root.refreshDetails()
  }

  Timer {
    interval: 5000
    repeat: true
    running: root.detailsWanted > 0 && root.kind === "wifi"
    onTriggered: root.refreshBand()
  }

  // --- overlays (Bar/panels/WifiQrOverlay, SpeedtestOverlay, DiskSpeedtestOverlay) ---

  property bool qrOpen: false
  property string qrIface: ""
  property bool speedtestOpen: false
  property bool diskSpeedtestOpen: false
  // Bumped on every request, so an overlay that is already up starts again.
  property int qrRequest: 0
  property int speedtestRequest: 0
  property int diskSpeedtestRequest: 0

  function showQr(iface) {
    root.qrIface = /^[A-Za-z0-9][A-Za-z0-9_.:-]*$/.test(String(iface || "")) ? String(iface) : ""
    root.qrRequest++
    root.qrOpen = true
  }

  function hideQr() {
    root.qrOpen = false
  }

  function runSpeedtest() {
    root.speedtestRequest++
    root.speedtestOpen = true
  }

  function runDiskSpeedtest() {
    root.diskSpeedtestRequest++
    root.diskSpeedtestOpen = true
  }

  function closeOverlays() {
    root.qrOpen = false
    root.speedtestOpen = false
    root.diskSpeedtestOpen = false
  }

  LazyLoader {
    active: root.qrOpen
    source: Quickshell.shellPath("Bar/panels/WifiQrOverlay.qml")
  }

  LazyLoader {
    active: root.speedtestOpen
    source: Quickshell.shellPath("Bar/panels/SpeedtestOverlay.qml")
  }

  LazyLoader {
    active: root.diskSpeedtestOpen
    source: Quickshell.shellPath("Bar/panels/DiskSpeedtestOverlay.qml")
  }

  IpcHandler {
    target: "network"

    function status(): string {
      return JSON.stringify({
        kind: root.kind, name: root.activeName, strength: root.strength,
        connectivity: root.connectivity, wifiEnabled: root.wifiEnabled
      })
    }
    function toggleWifi(): void { root.toggleWifi() }
    function qr(): void { root.showQr("") }
    function speedtest(): void { root.runSpeedtest() }
    function diskSpeedtest(): void { root.runDiskSpeedtest() }
    function portal(): void { root.openCaptivePortal() }
    function check(): void { root.checkConnectivity() }
    function closeOverlays(): void { root.closeOverlays() }
  }
}
