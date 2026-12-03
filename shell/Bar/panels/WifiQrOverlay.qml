import QtQuick
import Quickshell.Io
import qs.Commons
import qs.Services
import qs.Ui as Ui

// Wi-Fi share overlay (port of omarchy/shell/plugins/panels/wifiqr): the network's QR
// code floating on a scrim over the focused monitor, with its name and a "Show password"
// button. Loaded by Services/Network.qml while Network.qrOpen (the network panel's QR
// button, or IPC `network qr`); Network.qrIface pins the interface, "" lets the script
// find the active Wi-Fi. Esc, a click on the scrim, or the close button dismiss it.
// Runs bin/mercury-network-qr --meta (needs qrencode) and bin/mercury-network-password.
// The password only enters shell memory when asked for, and is dropped on close.
// Colours: the code is drawn dark on light whatever the theme (phones read that best),
// using the darker and lighter of Theme.background and Theme.foreground.
Ui.OverlayWindow {
  id: root

  property string iface: ""
  property string ssid: ""
  property bool secured: false
  property var qrRows: []
  property int qrSize: 0
  property string error: ""
  property bool loading: false
  property bool expectedStop: false
  property bool pendingShow: false
  property string password: ""
  property bool passwordVisible: false
  property string passwordError: ""
  property bool pwExpectedStop: false
  readonly property bool showingQr: root.qrSize > 0 && !root.loading && root.error === ""

  readonly property bool themeDark: root.luma(Theme.background) < root.luma(Theme.foreground)
  readonly property color paper: root.themeDark ? Theme.foreground : Theme.background
  readonly property color ink: root.themeDark ? Theme.background : Theme.foreground

  function luma(c) {
    var col = Util.toColor(c)
    return 0.2126 * col.r + 0.7152 * col.g + 0.0722 * col.b
  }

  shown: Network.qrOpen
  layerNamespace: "mercury-network-qr"

  Component.onCompleted: root.generate(Network.qrIface)
  Component.onDestruction: root.reset()

  Connections {
    target: Network
    function onQrRequestChanged() {
      if (Network.qrOpen) root.generate(Network.qrIface)
    }
    function onQrOpenChanged() {
      if (!Network.qrOpen) root.reset()
    }
  }

  onVisibleChanged: if (root.visible) Qt.callLater(function() { keyCatcher.forceActiveFocus() })

  function dismiss() {
    Network.hideQr()
  }

  function reset() {
    root.pendingShow = false
    if (qrProc.running) {
      root.expectedStop = true
      qrProc.running = false
    }
    if (pwProc.running) {
      root.pwExpectedStop = true
      pwProc.running = false
    }
    root.qrSize = 0
    root.qrRows = []
    root.error = ""
    root.loading = false
    root.password = ""
    root.passwordVisible = false
    root.passwordError = ""
  }

  function safeIface(value) {
    var name = String(value || "").trim()
    return /^[A-Za-z0-9][A-Za-z0-9_.:-]*$/.test(name) ? name : ""
  }

  function generate(requested) {
    if (qrProc.running) {
      root.pendingShow = true
      if (!root.expectedStop) {
        root.expectedStop = true
        qrProc.running = false
      }
      return
    }
    root.qrSize = 0
    root.qrRows = []
    root.error = ""
    root.ssid = ""
    root.iface = ""
    root.secured = false
    root.password = ""
    root.passwordVisible = false
    root.passwordError = ""
    root.expectedStop = false
    if (!Util.has("qrencode")) {
      root.error = "Install qrencode to share Wi-Fi as a QR code"
      return
    }
    root.loading = true
    var dev = root.safeIface(requested)
    qrProc.command = dev !== ""
      ? [Network.script("mercury-network-qr"), "--meta", dev]
      : [Network.script("mercury-network-qr"), "--meta"]
    qrProc.running = true
  }

  // "meta\tiface\tsecurity\tssid", then a square 0/1 matrix.
  function parse(raw) {
    var lines = String(raw || "").trim().split(/\r?\n/).filter(function(l) { return l !== "" })
    if (lines.length > 0 && lines[0].indexOf("meta\t") === 0) {
      var fields = lines.shift().split("\t")
      root.iface = root.safeIface(fields[1])
      root.secured = !!fields[2] && fields[2] !== "nopass"
      root.ssid = fields.slice(3).join("\t")
    }
    var size = lines.length > 0 ? lines[0].length : 0
    var ok = size > 0 && size === lines.length
    for (var i = 0; ok && i < lines.length; i++) ok = lines[i].length === size && /^[01]+$/.test(lines[i])
    root.qrRows = ok ? lines : []
    root.qrSize = ok ? size : 0
    if (ok) root.error = ""
  }

  function togglePassword() {
    if (root.passwordVisible) {
      root.passwordVisible = false
      return
    }
    if (root.password !== "") {
      root.passwordVisible = true
      return
    }
    if (pwProc.running || root.iface === "") return
    root.passwordError = ""
    root.pwExpectedStop = false
    pwProc.command = [Network.script("mercury-network-password"), root.iface]
    pwProc.running = true
  }

  Process {
    id: qrProc
    stdout: StdioCollector {
      onStreamFinished: if (!root.expectedStop) root.parse(text)
    }
    stderr: StdioCollector {
      onStreamFinished: if (!root.expectedStop && String(text).trim() !== "") root.error = String(text).trim()
    }
    onExited: (code) => {
      root.loading = false
      if (root.pendingShow) {
        root.pendingShow = false
        Qt.callLater(function() { root.generate(Network.qrIface) })
        return
      }
      if (root.expectedStop) return
      if (code !== 0 || root.qrSize === 0) {
        root.qrSize = 0
        root.qrRows = []
        if (root.error === "") root.error = "Could not make a QR code for this network"
      }
    }
  }

  Process {
    id: pwProc
    stdout: StdioCollector {
      onStreamFinished: if (Network.qrOpen && !root.pwExpectedStop) root.password = String(text || "").trim()
    }
    onExited: (code) => {
      if (root.pwExpectedStop || !Network.qrOpen) return
      if (code === 0 && root.password !== "") root.passwordVisible = true
      else root.passwordError = "Could not read the password"
    }
  }

  Rectangle {
    anchors.fill: parent
    color: Util.alpha(Theme.background, 0.85)

    MouseArea {
      anchors.fill: parent
      onClicked: root.dismiss()
    }
  }

  Item {
    id: keyCatcher
    anchors.fill: parent
    focus: true
    Keys.onEscapePressed: root.dismiss()
    Keys.onPressed: (event) => {
      if (event.text === "p" && root.secured) {
        root.togglePassword()
        event.accepted = true
      } else if (event.text === "q") {
        root.dismiss()
        event.accepted = true
      }
    }

    Ui.PanelActionButton {
      anchors.top: parent.top
      anchors.right: parent.right
      anchors.margins: Ui.UiStyle.space(24)
      iconText: "\u{f0156}"
      tooltipText: "Close"
      onClicked: root.dismiss()
    }

    Item {
      anchors.centerIn: parent
      width: content.implicitWidth
      height: content.implicitHeight
      scale: Math.min(1, (keyCatcher.width - Ui.UiStyle.space(32)) / Math.max(1, width),
        (keyCatcher.height - Ui.UiStyle.space(32)) / Math.max(1, height))

      MouseArea {
        anchors.fill: parent
      }

      Column {
        id: content
        spacing: Ui.UiStyle.space(16)

        Text {
          anchors.horizontalCenter: parent.horizontalCenter
          text: (root.ssid || "Wi-Fi").toUpperCase()
          textFormat: Text.PlainText
          color: Theme.muted
          font.family: Theme.fontFamily
          font.pixelSize: Ui.UiStyle.fontTitle
          font.letterSpacing: 2
        }

        Rectangle {
          id: card
          readonly property int side: Ui.UiStyle.space(300)
          anchors.horizontalCenter: parent.horizontalCenter
          width: card.side
          height: card.side
          radius: Theme.radius
          color: root.showingQr ? root.paper : Util.alpha(Theme.surface, 0.6)

          Canvas {
            id: qrCanvas
            anchors.fill: parent
            anchors.margins: Ui.UiStyle.space(8)
            visible: root.showingQr
            renderStrategy: Canvas.Cooperative
            onPaint: {
              var ctx = getContext("2d")
              ctx.reset()
              var n = root.qrSize
              if (n <= 0) return
              var cell = Math.floor(Math.min(width, height) / n)
              var off = Math.floor((Math.min(width, height) - cell * n) / 2)
              ctx.fillStyle = root.ink
              for (var y = 0; y < n; y++) {
                var row = root.qrRows[y]
                for (var x = 0; x < n; x++) {
                  if (row.charAt(x) === "1") ctx.fillRect(off + x * cell, off + y * cell, cell, cell)
                }
              }
            }
            Connections {
              target: root
              function onQrRowsChanged() { qrCanvas.requestPaint() }
              function onInkChanged() { qrCanvas.requestPaint() }
            }
            onWidthChanged: qrCanvas.requestPaint()
          }

          Text {
            anchors.centerIn: parent
            width: parent.width - Ui.UiStyle.space(32)
            visible: !root.showingQr
            horizontalAlignment: Text.AlignHCenter
            wrapMode: Text.WordWrap
            text: root.loading ? "Making the code..." : root.error
            color: root.error !== "" ? Theme.urgent : Theme.muted
            font.family: Theme.fontFamily
            font.pixelSize: Ui.UiStyle.fontBody
          }
        }

        Text {
          anchors.horizontalCenter: parent.horizontalCenter
          visible: root.showingQr
          text: "Point a phone camera at the code to join"
          color: Theme.muted
          font.family: Theme.fontFamily
          font.pixelSize: Ui.UiStyle.fontSmall
        }

        Ui.Button {
          anchors.horizontalCenter: parent.horizontalCenter
          visible: root.showingQr && root.secured
          text: root.passwordVisible ? root.password : (pwProc.running ? "Reading..." : "Show password (p)")
          iconText: root.passwordVisible ? "" : ""
          bordered: true
          onClicked: root.togglePassword()
        }

        Text {
          anchors.horizontalCenter: parent.horizontalCenter
          visible: root.passwordError !== ""
          text: root.passwordError
          color: Theme.urgent
          font.family: Theme.fontFamily
          font.pixelSize: Ui.UiStyle.fontSmall
        }
      }
    }
  }
}
