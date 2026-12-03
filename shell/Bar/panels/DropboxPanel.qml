pragma ComponentBehavior: Bound

import QtQuick
import qs.Commons
import qs.Services
import qs.Ui as Ui
import "."
import "../Glyphs.js" as Glyphs

// Dropbox panel (id "dropbox"; port of omarchy/shell/plugins/panels/dropbox on Ui.Panel,
// driven by Services/Dropbox.qml and dropbox-cli). Shown by the chip only when dropbox-cli
// is installed.
//   Hero: the sync status, and the account folder's plan.
//   Storage: used of the plan's quota (when the plan is known).
//   Actions: log in (when not linked), pause or resume syncing, open the folder, refresh.
//   RECENT: the newest files in the Dropbox folder; Enter opens one.
// Keys besides the panel's own: l log in, p pause or resume, r refresh, o open the folder.
// The chip's right click refreshes, middle click logs in.
PanelPopup {
  id: panel

  panelId: "dropbox"
  implicitWidth: Ui.UiStyle.space(380)

  // Read by the chip (DropboxWidget.qml).
  readonly property bool available: Dropbox.installed
  readonly property bool active: Dropbox.active
  readonly property string statusText: Dropbox.statusText

  readonly property string glyphRefresh: ""
  readonly property string glyphPause: "󰏤"
  readonly property string glyphPlay: "󰐊"
  readonly property string glyphFolder: ""
  readonly property string glyphLogin: "󰌆"
  readonly property string glyphFile: "󰈔"

  onOpenedChanged: if (panel.opened) Dropbox.refresh(false)

  onTextKey: (text, modifiers) => {
    if (text === "l" || text === "L") Dropbox.login()
    else if (text === "p" || text === "P") Dropbox.toggleRunning()
    else if (text === "r" || text === "R") Dropbox.refresh(false)
    else if (text === "o" || text === "O") Dropbox.openFolder()
  }

  function formatBytes(bytes) {
    var n = Number(bytes) || 0
    if (n < 1024) return n + " B"
    var units = ["KB", "MB", "GB", "TB"]
    var v = n / 1024
    var i = 0
    while (v >= 1024 && i < units.length - 1) {
      v /= 1024
      i++
    }
    return v.toFixed(v >= 10 ? 0 : 1) + " " + units[i]
  }

  function ageText(ts) {
    var secs = Math.max(0, Date.now() / 1000 - Number(ts))
    if (secs < 60) return "just now"
    if (secs < 3600) return Math.floor(secs / 60) + " min ago"
    if (secs < 86400) return Math.floor(secs / 3600) + " h ago"
    return Math.floor(secs / 86400) + " d ago"
  }

  Ui.PanelHero {
    width: parent.width
    glyph: Glyphs.DROPBOX
    iconOpacity: Dropbox.active ? 1 : 0.6
    title: !Dropbox.installed ? "Not installed" : (Dropbox.authenticated ? Dropbox.statusText : "Not linked")
    meta: Dropbox.plan !== "" ? Dropbox.plan.toUpperCase() : ""
    detail: Dropbox.active ? "syncing" : ""
    trailingControl: Component {
      Ui.PanelActionButton {
        iconText: panel.glyphRefresh
        tooltipText: "Refresh (r)"
        spinning: Dropbox.busy
        panelFocusable: true
        onClicked: Dropbox.refresh(false)
      }
    }
  }

  Text {
    visible: !Dropbox.installed
    width: parent.width
    wrapMode: Text.WordWrap
    text: "Install dropbox-cli (Install > Service) to use Dropbox here."
    color: Theme.warning
    font.family: Theme.fontFamily
    font.pixelSize: Ui.UiStyle.fontSmall
  }

  Text {
    visible: Dropbox.lastError !== ""
    width: parent.width
    wrapMode: Text.WordWrap
    text: Dropbox.lastError
    color: Theme.warning
    font.family: Theme.fontFamily
    font.pixelSize: Ui.UiStyle.fontSmall
  }

  // --- storage ---------------------------------------------------------------------

  Column {
    visible: Dropbox.authenticated && Dropbox.quotaKnown
    width: parent.width
    spacing: Ui.UiStyle.gapSm

    Text {
      width: parent.width
      text: panel.formatBytes(Dropbox.usedBytes) + " of " + panel.formatBytes(Dropbox.quotaBytes) + " used"
      color: Theme.muted
      font.family: Theme.fontFamily
      font.pixelSize: Ui.UiStyle.fontSmall
    }

    Rectangle {
      width: parent.width
      height: Ui.UiStyle.space(6)
      radius: height / 2
      color: Util.alpha(Theme.foreground, 0.12)

      Rectangle {
        height: parent.height
        radius: parent.radius
        width: parent.width * Math.min(1, Dropbox.usagePercent / 100)
        color: Dropbox.usagePercent > 90 ? Theme.urgent : Theme.accent
      }
    }
  }

  Ui.Separator {
    width: parent.width
  }

  // --- actions ------------------------------------------------------------------------

  Ui.PanelRow {
    visible: Dropbox.installed && !Dropbox.authenticated
    width: parent.width
    glyph: panel.glyphLogin
    text: "Log in to Dropbox"
    detail: "Starts the daemon and opens the link it prints"
    onActivated: Dropbox.login()
  }

  Ui.PanelRow {
    visible: Dropbox.installed && Dropbox.authenticated
    width: parent.width
    glyph: Dropbox.active ? panel.glyphPause : panel.glyphPlay
    text: Dropbox.active ? "Pause syncing" : "Resume syncing"
    detail: Dropbox.active ? "Stops the daemon (p)" : "Starts the daemon (p)"
    busy: Dropbox.actionsRunning > 0
    onActivated: Dropbox.toggleRunning()
  }

  Ui.PanelRow {
    visible: Dropbox.authenticated
    width: parent.width
    glyph: panel.glyphFolder
    text: "Open the Dropbox folder"
    detail: Dropbox.accountPath
    onActivated: Dropbox.openFolder()
  }

  // --- recent ----------------------------------------------------------------------------

  Ui.SectionHeader {
    visible: Dropbox.authenticated && Dropbox.files.length > 0
    text: "RECENT"
  }

  Repeater {
    model: Dropbox.authenticated ? Dropbox.files : []

    delegate: Ui.PanelRow {
      id: fileRow
      required property var modelData
      width: panel.contentArea.width
      glyph: panel.glyphFile
      text: modelData.name
      detail: (modelData.folder === "/" ? "Dropbox" : modelData.folder) + "  ·  " + panel.ageText(modelData.modifiedTs)
      trailing: panel.formatBytes(modelData.sizeBytes)
      onActivated: Dropbox.openFile(fileRow.modelData)
    }
  }

  Text {
    visible: Dropbox.authenticated && Dropbox.fullLoaded && Dropbox.files.length === 0
    width: parent.width
    text: "No files yet."
    color: Theme.muted
    font.family: Theme.fontFamily
    font.pixelSize: Ui.UiStyle.fontSmall
  }
}
