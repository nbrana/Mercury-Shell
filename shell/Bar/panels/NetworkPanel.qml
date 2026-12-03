pragma ComponentBehavior: Bound

import QtQuick
import qs.Commons
import qs.Services
import qs.Ui as Ui
import "."
import "../Glyphs.js" as Glyphs
import "../../Services/NetworkModel.js" as Model

// Network panel (port of omarchy/shell/plugins/panels/network on Mercury's Ui.Panel).
//   Hero: connection glyph, network name, state line, and the Wi-Fi switch. Buttons for the
//     Wi-Fi QR code (needs qrencode), the speed test overlay and a rescan.
//   Captive portal: "Sign in to network" opens the portal page (mercury-network-captive-
//     portal pauses a Tailscale exit node meanwhile). Limited connectivity shows a notice
//     with "Check again".
//   Details: ping, packet loss, receive/send rates, totals, IP and gateway (Enter or click
//     copies with wl-copy), router ping.
//   Wi-Fi band (Auto or a pinned band) and DNS (DHCP, presets, Custom servers). Both go
//     through NetworkManager's polkit rules; when that fails, "Run in a terminal" retries
//     where a password prompt can show.
//   Networks: saved first, then others. Enter connects or disconnects; a secured network
//     that is not saved (or whose password was wrong) opens an inline password field;
//     enterprise networks open nmtui-connect in a terminal. Shift+Enter or right click
//     forgets a saved network, middle click (or p) shows its password. In-flight, timeout
//     and wrong-password states show on the row.
//   Hidden network: name, optional password, Connect.
// Keys besides the panel's own: w Wi-Fi on/off, r rescan, q QR code, s speed test,
//   p show password, x forget, c copy the IP address.
PanelPopup {
  id: panel

  panelId: "network"
  implicitWidth: Ui.UiStyle.space(380)

  readonly property string glyphCopy: ""
  readonly property string glyphQr: ""
  readonly property string glyphSpeed: "󰓅"
  readonly property string glyphRescan: ""
  readonly property string glyphEye: ""
  readonly property string glyphEyeOff: ""
  readonly property string glyphPortal: "󰉽"
  readonly property string glyphHidden: "󰤩"
  readonly property string glyphTerminal: ""

  // The network whose password field is open ("" none).
  property string promptSsid: ""
  property bool promptReveal: false
  property bool hiddenOpen: false
  property bool customDnsOpen: false
  // Shown password, per SSID, cleared when the panel closes.
  property string revealedSsid: ""
  property string revealedText: ""
  property bool revealOk: false
  property int phraseIndex: 0
  readonly property var phrases: ["Catching packets", "Chasing signal", "Counting hops",
    "Sniffing the airwaves", "Untangling routes", "Herding bits", "Tuning antennas"]

  readonly property bool active: panel.opened
  property bool tracking: false

  function track(on) {
    if (panel.tracking === on) return
    panel.tracking = on
    Network.setScanning(on)
    Network.wantDetails(on)
  }

  onActiveChanged: {
    panel.track(panel.active)
    if (!panel.active) {
      panel.promptSsid = ""
      panel.hiddenOpen = false
      panel.customDnsOpen = false
      panel.revealedSsid = ""
      panel.revealedText = ""
      Network.heldRows = []
      Network.clearError()
    }
  }
  Component.onDestruction: panel.track(false)

  // A wrong or missing password reopens the prompt on that network.
  Connections {
    target: Network
    function onPromptSsidChanged() {
      if (Network.promptSsid !== "" && panel.opened) panel.openPrompt(Network.promptSsid)
    }
  }

  // Keeps the list still while a password is typed.
  onPromptSsidChanged: Network.heldRows = panel.promptSsid !== "" ? Network.networks : []

  Timer {
    interval: 2800
    repeat: true
    running: panel.opened
    onTriggered: panel.phraseIndex++
  }

  // --- helpers ------------------------------------------------------------------

  readonly property var info: Network.info
  readonly property string heroGlyph: {
    var restricted = Network.restricted
    if (Network.kind === "wifi") return restricted ? Glyphs.WIFI_LOCKED : Glyphs.wifi(Network.strength)
    if (Network.kind === "wired") return restricted ? "󰈂" : Glyphs.ETHERNET
    return Glyphs.WIFI_OFF
  }
  readonly property string heroTitle: {
    if (Network.busy && (Network.actionKind === "connect" || Network.actionKind === "hidden")) return Network.actionSsid
    if (Network.kind === "wifi") return Network.activeName
    if (Network.kind === "wired") return "Ethernet"
    return Network.wifiAvailable && !Network.wifiEnabled ? "Wi-Fi off" : "Not connected"
  }
  readonly property string heroMeta: {
    if (Network.busy && (Network.actionKind === "connect" || Network.actionKind === "hidden")) return "Connecting"
    if (Network.connectivity === "portal") return "Sign-in required"
    if (Network.connectivity === "limited") return "Limited access"
    if (!Network.connected) return Network.wifiAvailable && !Network.wifiHardwareEnabled ? "Wi-Fi blocked by a switch" : "Disconnected"
    return panel.phrases[panel.phraseIndex % panel.phrases.length]
  }
  readonly property string heroDetail: {
    if (Network.kind === "wired") return Model.formatSpeed(panel.info.speed || Network.wiredSpeed)
    if (Network.kind === "wifi") return Model.bandLabel(Model.bandForFreq(panel.info.freq))
    return ""
  }

  function openPrompt(ssid) {
    panel.promptReveal = false
    panel.promptSsid = ssid
  }

  function activateNetwork(row) {
    if (!row) return
    if (Network.busy && Network.actionSsid === row.ssid) return
    if (row.connected) {
      Network.disconnect(row.ssid)
      return
    }
    if (row.enterprise && !row.known) {
      Network.runInTerminal("Wi-Fi", ["nmtui-connect", row.ssid])
      panel.close()
      return
    }
    if (row.needsPassword) {
      panel.openPrompt(row.ssid)
      return
    }
    Network.connectTo(row.ssid)
  }

  function forgetNetwork(row) {
    if (row && row.known) Network.forget(row.ssid)
  }

  function revealPassword(row) {
    if (!row || !row.known) return
    if (panel.revealedSsid === row.ssid) {
      panel.revealedSsid = ""
      panel.revealedText = ""
      return
    }
    var ssid = row.ssid
    Network.revealPassword(ssid, function(text, ok) {
      if (!panel.opened) return
      panel.revealedSsid = ssid
      panel.revealedText = text
      panel.revealOk = ok
    })
  }

  function rowDetail(row) {
    if (Network.busy && Network.actionSsid === row.ssid) {
      if (Network.actionKind === "disconnect") return "Disconnecting..."
      if (Network.actionKind === "forget") return "Forgetting..."
      return "Connecting..."
    }
    if (Network.errorSsid === row.ssid && Network.errorText !== "") return Network.errorText
    if (panel.revealedSsid === row.ssid) return panel.revealOk ? "Password: " + panel.revealedText : panel.revealedText
    if (row.connected) return Network.connectivity === "portal" ? "Connected, sign-in required"
      : Network.connectivity === "limited" ? "Connected, limited" : "Connected"
    if (row.known) return "Saved"
    if (row.enterprise) return "Enterprise"
    return row.secured ? "Secured" : "Open"
  }

  function sectionTitle(index) {
    var list = Network.networks
    var row = list[index]
    if (!row) return ""
    if (row.known && index === 0) return "KNOWN NETWORKS"
    if (!row.known && (index === 0 || list[index - 1].known)) return "OTHER NETWORKS"
    return ""
  }

  function cursorRow() {
    var item = panel.cursorItem
    return item && item.netRow ? item.netRow : null
  }

  onTextKey: (text, modifiers) => {
    var row = panel.cursorRow()
    if (text === "w") Network.toggleWifi()
    else if (text === "r") Network.rescan()
    else if (text === "q") panel.showQr()
    else if (text === "s") panel.speedTest()
    else if (text === "c" && panel.info.ip) Network.copy(panel.info.ip)
    else if (text === "p") panel.revealPassword(row)
    else if (text === "x") panel.forgetNetwork(row)
  }

  function showQr() {
    if (Network.kind !== "wifi") return
    Network.showQr(panel.info.type === "wifi" ? panel.info.iface : "")
    panel.close()
  }

  function speedTest() {
    if (!Network.connected) return
    Network.runSpeedtest()
    panel.close()
  }

  // --- hero -----------------------------------------------------------------------

  Ui.PanelHero {
    width: parent.width
    glyph: panel.heroGlyph
    iconOpacity: Network.connected ? 1 : 0.5
    foreground: Network.restricted ? Theme.warning : Theme.foreground
    title: panel.heroTitle
    meta: panel.heroMeta
    detail: panel.heroDetail
    trailingControl: Component {
      Ui.ToggleSwitch {
        id: wifiSwitch
        visible: Network.wifiAvailable
        checked: Network.wifiEnabled
        panelFocusable: true
        onToggled: Network.toggleWifi()
        Ui.ToolTip {
          visible: wifiSwitch.containsMouse
          text: Network.wifiEnabled ? "Turn Wi-Fi off" : "Turn Wi-Fi on"
        }
      }
    }
  }

  Row {
    spacing: Ui.UiStyle.gapSm
    visible: Network.connected || Network.wifiEnabled

    Ui.PanelActionButton {
      visible: Network.kind === "wifi" && Util.has("qrencode")
      iconText: panel.glyphQr
      tooltipText: "Share Wi-Fi as a QR code (q)"
      panelFocusable: true
      bordered: true
      onClicked: panel.showQr()
    }

    Ui.PanelActionButton {
      visible: Network.connected
      iconText: panel.glyphSpeed
      tooltipText: "Run a speed test (s)"
      panelFocusable: true
      bordered: true
      onClicked: panel.speedTest()
    }

    Ui.PanelActionButton {
      visible: Network.wifiEnabled && Network.wifiAvailable
      iconText: panel.glyphRescan
      tooltipText: "Scan again (r)"
      panelFocusable: true
      bordered: true
      onClicked: Network.rescan()
    }
  }

  Text {
    visible: Network.kind === "wifi" && !Util.has("qrencode")
    width: parent.width
    wrapMode: Text.WordWrap
    text: "Install qrencode to share this network as a QR code."
    color: Theme.muted
    font.family: Theme.fontFamily
    font.pixelSize: Ui.UiStyle.fontSmall
  }

  // --- portal and limited ---------------------------------------------------------

  ItemRow {
    visible: Network.hasCaptivePortal
    width: parent.width
    glyph: panel.glyphPortal
    text: "Sign in to network"
    detail: "This network wants you to sign in before it lets you online"
    selected: true
    onActivated: {
      Network.openCaptivePortal()
      panel.close()
    }
  }

  ItemRow {
    visible: Network.connectivity === "limited"
    width: parent.width
    glyph: Glyphs.WIFI_LOCKED
    text: "Limited connectivity"
    detail: "Connected, but the internet does not answer. Enter checks again."
    onActivated: Network.checkConnectivity()
  }

  // --- details --------------------------------------------------------------------

  component Stat: Column {
    property string label: ""
    property string value: ""
    width: (panel.contentArea.width - Ui.UiStyle.gapMd) / 2
    spacing: 0

    Text {
      text: parent.label
      color: Theme.muted
      font.family: Theme.fontFamily
      font.pixelSize: Ui.UiStyle.fontSmall
    }

    Text {
      width: parent.width
      text: parent.value
      textFormat: Text.PlainText
      elide: Text.ElideRight
      color: Theme.foreground
      font.family: Theme.fontFamily
      font.pixelSize: Ui.UiStyle.fontBody
    }
  }

  Ui.Separator {
    visible: Network.connected
    width: parent.width
  }

  Grid {
    visible: Network.connected
    width: parent.width
    columns: 2
    columnSpacing: Ui.UiStyle.gapMd
    rowSpacing: Ui.UiStyle.gapSm

    Stat {
      label: "Ping"
      value: Network.restricted ? "--" : Model.formatPing(Network.internetPing, Network.hasPingSamples)
    }
    Stat {
      label: "Packet loss"
      value: Network.restricted || !Network.hasPingSamples ? "--" : Network.packetLoss + "%"
    }
    Stat {
      label: "Receiving"
      value: Model.formatRate(Network.downRate)
    }
    Stat {
      label: "Sending"
      value: Model.formatRate(Network.upRate)
    }
    Stat {
      label: "Downloaded"
      value: Model.formatBytes(Network.rxBytes)
    }
    Stat {
      label: "Uploaded"
      value: Model.formatBytes(Network.txBytes)
    }
    Stat {
      label: "Router ping"
      value: Model.formatPing(Network.routerPing, Network.hasRouterSamples)
    }
    Stat {
      label: Network.kind === "wifi" ? "Link" : "Interface"
      value: Network.kind === "wifi"
        ? ([panel.info.bitrate || "", panel.info.signal_dbm ? panel.info.signal_dbm + " dBm" : ""].filter(function(s) { return s !== "" && s !== " " }).join(", ") || "--")
        : (panel.info.iface || "--")
    }
  }

  ItemRow {
    visible: Network.connected && !!panel.info.ip
    width: parent.width
    glyph: panel.glyphCopy
    text: (panel.info.ip || "") + (panel.info.prefix ? "/" + panel.info.prefix : "")
    detail: "IP address (c copies)"
    onActivated: Network.copy(panel.info.ip)
  }

  ItemRow {
    visible: Network.connected && !!panel.info.gateway
    width: parent.width
    glyph: panel.glyphCopy
    text: panel.info.gateway || ""
    detail: "Gateway"
    onActivated: Network.copy(panel.info.gateway)
  }

  // --- band -----------------------------------------------------------------------

  readonly property bool showBand: Network.kind === "wifi"
    && (Network.band.available.length > 1 || Network.band.selected !== "auto")

  Ui.Separator {
    visible: panel.showBand
    width: parent.width
  }

  Ui.SectionHeader {
    visible: panel.showBand
    text: Network.band.selected === "auto" && Network.band.band !== ""
      ? "WI-FI BAND: " + Model.bandLabel(Network.band.band).toUpperCase() : "WI-FI BAND"
  }

  Ui.ButtonGroup {
    visible: panel.showBand
    enabled: !Network.bandBusy
    options: {
      var opts = [{ value: "auto", label: "Auto", tooltip: "Let Wi-Fi pick the band" }]
      var list = Network.band.available
      if (Network.band.selected !== "auto" && list.indexOf(Network.band.selected) < 0) list = list.concat([Network.band.selected])
      for (var i = 0; i < list.length; i++)
        opts.push({ value: list[i], label: Model.bandLabel(list[i]), tooltip: "Stay on " + Model.bandLabel(list[i]) })
      return opts
    }
    value: Network.band.selected
    onChanged: (v) => Network.setBand(v)
  }

  Text {
    visible: panel.showBand && Network.bandError !== ""
    width: parent.width
    wrapMode: Text.WordWrap
    text: Network.bandError
    color: Theme.urgent
    font.family: Theme.fontFamily
    font.pixelSize: Ui.UiStyle.fontSmall
  }

  // --- DNS ------------------------------------------------------------------------

  Ui.Separator {
    visible: Network.connected
    width: parent.width
  }

  Ui.SectionHeader {
    visible: Network.connected
    text: Network.dnsBusy ? "DNS: CHANGING..." : "DNS" + (Network.dns.servers.length > 0 ? ": " + Network.dns.servers.slice(0, 2).join(", ") : "")
  }

  Ui.ButtonGroup {
    visible: Network.connected
    enabled: !Network.dnsBusy
    options: ["DHCP", "Cloudflare", "Google", "Quad9", "Custom"]
    value: panel.customDnsOpen ? "Custom" : (Network.pendingDns !== "" ? Network.pendingDns : Network.dns.provider)
    onChanged: (v) => {
      if (v === "Custom") {
        panel.customDnsOpen = true
        dnsField.text = Network.dns.provider === "Custom" ? Network.dns.servers.join(" ") : ""
        dnsField.forceActiveFocus()
      } else {
        panel.customDnsOpen = false
        Network.setDns(v, [])
      }
    }
  }

  Row {
    visible: Network.connected && panel.customDnsOpen
    width: parent.width
    spacing: Ui.UiStyle.gapSm

    Ui.TextField {
      id: dnsField
      width: parent.width - dnsApply.width - parent.spacing
      placeholderText: "e.g. 192.168.1.1 1.1.1.1"
      onAccepted: dnsApply.apply()
    }

    Ui.Button {
      id: dnsApply
      text: "Apply"
      bordered: true
      panelFocusable: true
      enabled: Model.parseServers(dnsField.text) !== null
      function apply() {
        var servers = Model.parseServers(dnsField.text)
        if (!servers) return
        Network.setDns("Custom", servers)
        panel.customDnsOpen = false
      }
      onClicked: dnsApply.apply()
    }
  }

  Text {
    visible: Network.connected && panel.customDnsOpen && dnsField.text !== "" && Model.parseServers(dnsField.text) === null
    text: "Enter IPv4 or IPv6 addresses, separated by spaces."
    color: Theme.urgent
    font.family: Theme.fontFamily
    font.pixelSize: Ui.UiStyle.fontSmall
  }

  Text {
    visible: Network.connected && Network.dnsError !== ""
    width: parent.width
    wrapMode: Text.WordWrap
    text: Network.dnsError
    color: Theme.urgent
    font.family: Theme.fontFamily
    font.pixelSize: Ui.UiStyle.fontSmall
  }

  ItemRow {
    visible: Network.connected && Network.dnsError !== ""
    width: parent.width
    glyph: panel.glyphTerminal
    text: "Run in a terminal"
    detail: "Retry the DNS change where a password prompt can show"
    onActivated: {
      var provider = panel.customDnsOpen ? "Custom" : (Network.dns.provider || "DHCP")
      Network.setDnsInTerminal(provider === "Custom" ? "Custom" : provider,
        provider === "Custom" ? (Model.parseServers(dnsField.text) || []) : [])
      panel.close()
    }
  }

  // --- wired ----------------------------------------------------------------------

  ItemRow {
    visible: Network.wiredConnected
    width: parent.width
    glyph: Glyphs.ETHERNET
    text: "Wired"
    detail: "Connected" + (Network.wiredSpeed > 0 ? ", " + Model.formatSpeed(Network.wiredSpeed) : "") + ". Enter disconnects."
    selected: true
    onActivated: Network.disconnectWired()
  }

  // --- Wi-Fi list -------------------------------------------------------------------

  Text {
    visible: Network.wifiAvailable && !Network.wifiEnabled
    width: parent.width
    wrapMode: Text.WordWrap
    text: "Turn Wi-Fi on to see networks (w)."
    color: Theme.muted
    font.family: Theme.fontFamily
    font.pixelSize: Ui.UiStyle.fontSmall
  }

  Text {
    visible: !Network.wifiAvailable && !Network.wiredConnected
    width: parent.width
    wrapMode: Text.WordWrap
    text: "No Wi-Fi adapter found."
    color: Theme.muted
    font.family: Theme.fontFamily
    font.pixelSize: Ui.UiStyle.fontSmall
  }

  Text {
    visible: Network.wifiEnabled && Network.wifiAvailable && Network.networks.length === 0
    text: "Scanning..."
    color: Theme.muted
    font.family: Theme.fontFamily
    font.pixelSize: Ui.UiStyle.fontSmall
  }

  Repeater {
    model: Network.wifiEnabled ? Network.networks : []

    delegate: Column {
      id: netItem
      required property var modelData
      required property int index
      readonly property bool prompting: panel.promptSsid === netItem.modelData.ssid

      width: panel.contentArea.width
      spacing: Ui.UiStyle.gapSm

      Item {
        visible: panel.sectionTitle(netItem.index) !== ""
        width: parent.width
        height: visible ? header.implicitHeight + Ui.UiStyle.gapSm : 0

        Ui.Separator {
          width: parent.width
        }

        Ui.SectionHeader {
          id: header
          anchors.bottom: parent.bottom
          text: panel.sectionTitle(netItem.index)
        }
      }

      ItemRow {
        readonly property var netRow: netItem.modelData
        width: parent.width
        glyph: netItem.modelData.needsPassword ? Glyphs.WIFI_LOCKED : Glyphs.wifi(netItem.modelData.signal)
        text: netItem.modelData.ssid
        detail: panel.rowDetail(netItem.modelData)
        trailing: netItem.modelData.signal + "%"
        selected: netItem.modelData.connected
        busy: Network.busy && Network.actionSsid === netItem.modelData.ssid
        onActivated: panel.activateNetwork(netItem.modelData)
        onSecondaryActivated: panel.forgetNetwork(netItem.modelData)
        onMiddleActivated: panel.revealPassword(netItem.modelData)
      }

      Row {
        visible: netItem.prompting
        width: parent.width
        spacing: Ui.UiStyle.gapSm

        Ui.TextField {
          id: pskField
          width: parent.width - reveal.width - parent.spacing
          password: true
          revealed: panel.promptReveal
          placeholderText: "Password for " + netItem.modelData.ssid
          trailingPadding: 0
          onAccepted: {
            if (pskField.text.length === 0) return
            Network.connectWithPsk(netItem.modelData.ssid, pskField.text)
            pskField.text = ""
            panel.promptSsid = ""
          }
          Keys.onEscapePressed: (event) => {
            pskField.text = ""
            panel.promptSsid = ""
            event.accepted = false
          }
        }

        Ui.PanelActionButton {
          id: reveal
          anchors.verticalCenter: parent.verticalCenter
          iconText: panel.promptReveal ? panel.glyphEyeOff : panel.glyphEye
          tooltipText: panel.promptReveal ? "Hide password" : "Show password"
          onClicked: panel.promptReveal = !panel.promptReveal
        }
      }

      Connections {
        target: panel
        function onPromptSsidChanged() {
          if (netItem.prompting) Qt.callLater(function() { pskField.forceActiveFocus() })
        }
      }
    }
  }

  // --- hidden network ----------------------------------------------------------------

  ItemRow {
    visible: Network.wifiEnabled && Network.wifiAvailable
    width: parent.width
    glyph: panel.glyphHidden
    text: "Hidden network..."
    detail: Network.busy && Network.actionKind === "hidden" ? "Connecting to " + Network.actionSsid + "..."
      : (Network.errorSsid !== "" && Network.errorSsid === hiddenSsid.text ? Network.errorText : "Join a network that does not broadcast its name")
    busy: Network.busy && Network.actionKind === "hidden"
    onActivated: {
      panel.hiddenOpen = !panel.hiddenOpen
      if (panel.hiddenOpen) Qt.callLater(function() { hiddenSsid.forceActiveFocus() })
    }
  }

  Column {
    visible: panel.hiddenOpen && Network.wifiEnabled
    width: parent.width
    spacing: Ui.UiStyle.gapSm

    Ui.TextField {
      id: hiddenSsid
      width: parent.width
      placeholderText: "Network name (SSID)"
      maximumLength: 32
      onAccepted: hiddenPsk.forceActiveFocus()
    }

    Ui.TextField {
      id: hiddenPsk
      width: parent.width
      password: true
      placeholderText: "Password (leave empty for an open network)"
      onAccepted: hiddenConnect.go()
    }

    Ui.Button {
      id: hiddenConnect
      text: "Connect"
      bordered: true
      panelFocusable: true
      enabled: hiddenSsid.text.length > 0 && !Network.busy
        && (hiddenPsk.text.length === 0 || (hiddenPsk.text.length >= 8 && hiddenPsk.text.length <= 63))
      function go() {
        if (!hiddenConnect.enabled) return
        Network.connectHidden(hiddenSsid.text, hiddenPsk.text)
        hiddenPsk.text = ""
      }
      onClicked: hiddenConnect.go()
    }
  }
}
