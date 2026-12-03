pragma ComponentBehavior: Bound

import QtQuick
import qs.Commons
import qs.Services
import qs.Ui as Ui
import "."
import "../Glyphs.js" as Glyphs

// Tailscale panel (port of omarchy/shell/plugins/panels/tailscale on Mercury's Ui.Panel).
//   Hero: this machine's name, state and IP, with the on/off switch.
//   Setup rows when needed: install hint, start the service, log in (opens the login URL
//     tailscale prints), "Allow without sudo" (makes you the operator, in a terminal).
//   CONNECTIONS: each login profile; Enter switches, Shift+Enter or right click renames
//     (inline field, Enter saves).
//   EXIT NODE: None, the tailnet's exit nodes, and a searchable Mullvad location picker.
//   MACHINES: a search field and the peers; Enter opens the copy menu (IP, name, DNS name)
//     and Send files (Taildrop with a file picker) when the tailnet allows it.
// Keys besides the panel's own: t on/off, r refresh, / search machines, and on a machine
//   c copy IP, n copy name, d copy DNS name, s send files.
// While the panel is open Services/Tailscale polls the full status every 5 s; closed, a
// light poll every 30 s keeps the bar chip right.
PanelPopup {
  id: panel

  panelId: "tailscale"
  implicitWidth: Ui.UiStyle.space(380)
  keysBlocked: mullvadPick.popupOpen

  readonly property string glyphCopy: ""
  readonly property string glyphSend: ""
  readonly property string glyphExit: "󰈆"
  readonly property string glyphNone: ""
  readonly property string glyphUser: ""
  readonly property string glyphTerminal: ""
  readonly property string glyphLogin: ""

  property string expandedPeer: ""
  property string renamingId: ""
  property string query: ""
  property bool tracking: false

  readonly property var filteredPeers: Tailscale.peers.filter(function(p) {
    var q = panel.query.trim().toLowerCase()
    return q === "" || [p.name, p.dnsName, p.ip, p.os].join(" ").toLowerCase().indexOf(q) >= 0
  })
  readonly property var currentMullvad: {
    var list = Tailscale.mullvadRegions
    for (var i = 0; i < list.length; i++) if (list[i].ip === Tailscale.exitNodeIp) return list[i]
    return null
  }

  function track(on) {
    if (panel.tracking === on) return
    panel.tracking = on
    Tailscale.wantDetails(on)
  }

  onOpenedChanged: {
    panel.track(panel.opened)
    if (!panel.opened) {
      panel.expandedPeer = ""
      panel.renamingId = ""
      panel.query = ""
      searchField.text = ""
    }
  }
  Component.onDestruction: panel.track(false)

  function cursorPeer() {
    var item = panel.cursorItem
    return item && item.peer ? item.peer : null
  }

  onTextKey: (text, modifiers) => {
    var peer = panel.cursorPeer()
    if (text === "t") Tailscale.toggle()
    else if (text === "r") Tailscale.refresh()
    else if (text === "/") searchField.forceActiveFocus()
    else if (peer && text === "c") Tailscale.copyPeer(peer, "ip")
    else if (peer && text === "n") Tailscale.copyPeer(peer, "name")
    else if (peer && text === "d") Tailscale.copyPeer(peer, "dns")
    else if (peer && text === "s" && Tailscale.fileSharing && peer.taildrop) {
      Tailscale.sendFiles(peer)
      panel.close()
    }
  }

  // --- hero -------------------------------------------------------------------------

  Ui.PanelHero {
    width: parent.width
    glyph: Glyphs.VPN
    iconOpacity: Tailscale.active ? 1 : 0.5
    foreground: Tailscale.running ? Theme.success : Theme.foreground
    title: Tailscale.selfName !== "" ? Tailscale.selfName : "Tailscale"
    meta: Tailscale.actionStatus !== "" ? Tailscale.actionStatus
      : (Tailscale.running && Tailscale.selectedAccountLabel !== "" ? Tailscale.selectedAccountLabel : Tailscale.statusText)
    detail: Tailscale.running ? Tailscale.selfIp : ""
    trailingControl: Component {
      Ui.ToggleSwitch {
        id: tsSwitch
        visible: Tailscale.installed && Tailscale.daemonRunning
        checked: Tailscale.active
        busy: Tailscale.busy
        panelFocusable: true
        onToggled: Tailscale.toggle()
        Ui.ToolTip {
          visible: tsSwitch.containsMouse
          text: Tailscale.active ? "Disconnect (t)" : "Connect (t)"
        }
      }
    }
  }

  // --- setup and errors -------------------------------------------------------------

  ItemRow {
    visible: !Tailscale.installed
    width: parent.width
    glyph: panel.glyphTerminal
    text: "Install Tailscale"
    detail: "Opens a terminal: pacman -S tailscale, then starts the service"
    onActivated: {
      Tailscale.runInTerminal("Install Tailscale", ["bash", "-c",
        "sudo pacman -S --needed tailscale && sudo systemctl enable --now tailscaled"])
      panel.close()
    }
  }

  ItemRow {
    visible: Tailscale.installed && !Tailscale.daemonRunning
    width: parent.width
    glyph: panel.glyphTerminal
    text: "Start the Tailscale service"
    detail: "Opens a terminal: systemctl enable --now tailscaled"
    onActivated: {
      Tailscale.startDaemon()
      panel.close()
    }
  }

  ItemRow {
    visible: Tailscale.installed && Tailscale.daemonRunning && Tailscale.needsLogin
    width: parent.width
    glyph: panel.glyphLogin
    text: "Log in"
    detail: Tailscale.authUrl !== "" ? "Opens the login page in your browser" : "Starts tailscale up and opens its login link"
    selected: true
    onActivated: Tailscale.up()
  }

  ItemRow {
    visible: Tailscale.installed && Tailscale.daemonRunning && Tailscale.operatorNeeded
    width: parent.width
    glyph: panel.glyphUser
    text: "Allow without sudo"
    detail: "Makes you Tailscale's operator so switching and exit nodes work (terminal, once)"
    onActivated: {
      Tailscale.authorizeOperator()
      panel.close()
    }
  }

  Text {
    visible: Tailscale.lastError !== ""
    width: parent.width
    wrapMode: Text.WordWrap
    text: Tailscale.lastError
    color: Theme.urgent
    font.family: Theme.fontFamily
    font.pixelSize: Ui.UiStyle.fontSmall
  }

  ItemRow {
    visible: Tailscale.running && Tailscale.selfIp !== ""
    width: parent.width
    glyph: panel.glyphCopy
    text: Tailscale.selfIp
    detail: Tailscale.selfDnsName !== "" ? Tailscale.selfDnsName : "This machine"
    trailing: "copy"
    onActivated: Tailscale.copyText(Tailscale.selfIp)
    onSecondaryActivated: Tailscale.copyText(Tailscale.selfDnsName)
  }

  // --- connections ------------------------------------------------------------------

  Ui.Separator {
    visible: Tailscale.daemonRunning && Tailscale.accounts.length > 0
    width: parent.width
  }

  Ui.SectionHeader {
    visible: Tailscale.daemonRunning && Tailscale.accounts.length > 0
    text: "CONNECTIONS"
  }

  Repeater {
    model: Tailscale.daemonRunning ? Tailscale.accounts : []

    delegate: Column {
      id: accountItem
      required property var modelData
      readonly property bool renaming: panel.renamingId === accountItem.modelData.id
      width: panel.contentArea.width
      spacing: Ui.UiStyle.gapSm

      ItemRow {
        width: parent.width
        glyph: panel.glyphUser
        text: accountItem.modelData.label
        detail: Tailscale.switchingAccountId === accountItem.modelData.id ? "Switching..."
          : Tailscale.renamingAccountId === accountItem.modelData.id ? "Renaming..."
          : (accountItem.modelData.selected ? "In use" : (accountItem.modelData.account || accountItem.modelData.tailnet))
            + " - Shift+Enter renames"
        selected: accountItem.modelData.selected
        busy: Tailscale.switchingAccountId === accountItem.modelData.id || Tailscale.renamingAccountId === accountItem.modelData.id
        onActivated: Tailscale.switchAccount(accountItem.modelData.id)
        onSecondaryActivated: {
          panel.renamingId = accountItem.modelData.id
          renameField.text = accountItem.modelData.nickname || accountItem.modelData.label
          Qt.callLater(function() {
            renameField.forceActiveFocus()
            renameField.selectAll()
          })
        }
      }

      Ui.TextField {
        id: renameField
        visible: accountItem.renaming
        width: parent.width
        placeholderText: "New name, Enter saves"
        maximumLength: 64
        onAccepted: {
          Tailscale.renameAccount(accountItem.modelData.id, renameField.text)
          panel.renamingId = ""
        }
        Keys.onEscapePressed: (event) => {
          panel.renamingId = ""
          event.accepted = false
        }
      }
    }
  }

  // --- exit nodes -------------------------------------------------------------------

  readonly property bool showExit: Tailscale.running && (Tailscale.exitNodes.length > 0 || Tailscale.mullvadRegions.length > 0 || Tailscale.exitNodeIp !== "")

  Ui.Separator {
    visible: panel.showExit
    width: parent.width
  }

  Ui.SectionHeader {
    visible: panel.showExit
    text: "EXIT NODE"
  }

  ItemRow {
    visible: panel.showExit
    width: parent.width
    glyph: panel.glyphNone
    text: "None"
    detail: Tailscale.settingExitNodeId === "none" ? "Turning off..." : "Traffic goes out directly"
    selected: Tailscale.exitNodeIp === ""
    busy: Tailscale.settingExitNodeId !== ""
    onActivated: if (Tailscale.exitNodeIp !== "") Tailscale.setExitNodeIp("")
  }

  Repeater {
    model: panel.showExit ? Tailscale.exitNodes : []

    delegate: ItemRow {
      required property var modelData
      width: panel.contentArea.width
      glyph: panel.glyphExit
      text: modelData.name
      detail: Tailscale.settingExitNodeId === modelData.id ? "Switching..." : (modelData.online ? modelData.ip : "Offline")
      selected: modelData.exitNode
      busy: Tailscale.settingExitNodeId !== "" || !modelData.online
      onActivated: Tailscale.setExitNode(modelData)
    }
  }

  Ui.SearchableDropdown {
    id: mullvadPick
    visible: panel.showExit && Tailscale.mullvadRegions.length > 0
    width: parent.width
    label: "Mullvad"
    options: Tailscale.mullvadRegions
    value: panel.currentMullvad ? panel.currentMullvad.value : ""
    triggerLabel: "Choose a Mullvad location"
    placeholderText: "Search cities and countries"
    emptyText: "No locations match"
    onChanged: (v) => {
      Tailscale.setExitNodeIp(v)
      mullvadPick.value = Qt.binding(function() { return panel.currentMullvad ? panel.currentMullvad.value : "" })
    }
  }

  // --- machines ---------------------------------------------------------------------

  Ui.Separator {
    visible: Tailscale.running
    width: parent.width
  }

  Ui.SectionHeader {
    visible: Tailscale.running
    text: !Tailscale.peersLoaded ? "MACHINES"
      : panel.query.trim() !== "" ? "MACHINES (" + panel.filteredPeers.length + " OF " + Tailscale.peers.length + ")"
      : "MACHINES (" + Tailscale.peers.length + ")"
  }

  Ui.TextField {
    id: searchField
    visible: Tailscale.running && Tailscale.peers.length > 5
    width: parent.width
    placeholderText: "Search machines (/)"
    onTextChanged: panel.query = searchField.text
    onAccepted: {
      var first = panel.filteredPeers[0]
      if (first) panel.expandedPeer = panel.expandedPeer === first.id ? "" : first.id
    }
  }

  Text {
    visible: Tailscale.running && (!Tailscale.peersLoaded || panel.filteredPeers.length === 0)
    text: !Tailscale.peersLoaded ? "Loading machines..."
      : (panel.query.trim() !== "" ? "No machines match" : "No other machines on this tailnet")
    color: Theme.muted
    font.family: Theme.fontFamily
    font.pixelSize: Ui.UiStyle.fontSmall
  }

  Repeater {
    model: Tailscale.running ? panel.filteredPeers : []

    delegate: Column {
      id: peerItem
      required property var modelData
      readonly property bool expanded: panel.expandedPeer === peerItem.modelData.id
      width: panel.contentArea.width
      spacing: Ui.UiStyle.gapSm

      ItemRow {
        readonly property var peer: peerItem.modelData
        width: parent.width
        glyph: Tailscale.osIcon(peerItem.modelData.os)
        text: peerItem.modelData.name
        detail: (peerItem.modelData.online ? peerItem.modelData.ip : "Offline")
          + (peerItem.modelData.exitNode ? " - exit node" : "")
        trailing: peerItem.expanded ? "" : peerItem.modelData.os
        opacity: peerItem.modelData.online ? 1 : 0.55
        onActivated: panel.expandedPeer = peerItem.expanded ? "" : peerItem.modelData.id
        onSecondaryActivated: Tailscale.copyPeer(peerItem.modelData, "ip")
      }

      Flow {
        visible: peerItem.expanded
        width: parent.width
        spacing: Ui.UiStyle.gapSm

        Ui.Button {
          text: "Copy IP"
          iconText: panel.glyphCopy
          bordered: true
          panelFocusable: true
          visible: peerItem.modelData.ip !== ""
          onClicked: Tailscale.copyPeer(peerItem.modelData, "ip")
        }

        Ui.Button {
          text: "Copy name"
          bordered: true
          panelFocusable: true
          onClicked: Tailscale.copyPeer(peerItem.modelData, "name")
        }

        Ui.Button {
          text: "Copy DNS name"
          bordered: true
          panelFocusable: true
          visible: peerItem.modelData.dnsName !== ""
          onClicked: Tailscale.copyPeer(peerItem.modelData, "dns")
        }

        Ui.Button {
          text: "Send files"
          iconText: panel.glyphSend
          bordered: true
          panelFocusable: true
          visible: Tailscale.fileSharing && peerItem.modelData.taildrop && peerItem.modelData.online
          onClicked: {
            Tailscale.sendFiles(peerItem.modelData)
            panel.close()
          }
        }
      }
    }
  }
}
