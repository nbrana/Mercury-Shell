pragma ComponentBehavior: Bound

import QtQuick
import Quickshell.Io
import Quickshell.Services.Polkit
import qs.Commons
import qs.Ui

// Polkit authentication agent, and the passphrase card for encrypted drives. Port of
// omarchy/shell/plugins/polkit. One card, on the focused output:
//   - Password mode: the prompt polkitd's PAM stack asks (polkitd checks the answer).
//   - Fingerprint mode: when /etc/pam.d/polkit-1 has pam_fprintd, the card shows a
//     fingerprint mark while PAM waits on the reader, and switches to the password field
//     the moment PAM asks for one. With the laptop lid shut (logind LidClosed) the reader
//     cannot be touched, so the card stays in password mode.
//   - Expected labels: a script about to run pkexec can say what it is for. `polkit expect
//     <program> <label>` makes the next pkexec prompt for <program>, within a minute, show
//     <label> as its heading instead of the bare command.
//   - Drives: `polkit unlockDrive <device> <label>` queues a LUKS device; the card asks for
//     its passphrase and runs `udisksctl unlock --key-file /dev/stdin` (the passphrase goes
//     over stdin, never argv). A wrong one shakes and asks again. One card at a time:
//     polkit's own prompts go first, drives wait their turn.
// IPC target `polkit`: expect(program, label), unlockDrive(device, label), status.
Item {
  id: root

  readonly property var flow: agent.flow
  property bool dismissed: false
  property bool submitted: false
  property bool errorFlash: false
  property int shakeOffset: 0
  property bool fingerprintConfigured: false
  property bool lidClosed: false
  property var expected: null
  property string currentLabel: ""
  property string driveDevice: ""
  property string driveLabel: ""
  property var driveQueue: []

  readonly property bool polkitShown: agent.isActive && !root.dismissed
  readonly property bool shown: root.polkitShown || root.driveDevice !== ""
  readonly property bool responseRequired: root.driveDevice !== "" || (!!root.flow && root.flow.isResponseRequired === true)
  readonly property bool fingerprintMode: root.fingerprintConfigured && !root.lidClosed && root.polkitShown
    && root.driveDevice === "" && !root.responseRequired && !root.submitted && !root.errorFlash
  readonly property string message: root.flow ? String(root.flow.message || "") : ""
  readonly property string program: root.promptProgram(root.message)

  // pkexec's prompt, with its command line between a backtick and a quote.
  readonly property var pkexecPrompt: /^Authentication is (?:needed|required) to run [`']([\s\S]+)[`'] as (?:the super user|user )/i

  function promptProgram(text) {
    var match = String(text || "").match(root.pkexecPrompt)
    return match ? match[1].replace(/\s+/g, " ").trim() : ""
  }

  // pkexec shortens a command line over 80 bytes to its first 38 and last 37.
  function promptLine(line) {
    var text = String(line || "")
    return text.length > 80 ? text.slice(0, 38) + " ... " + text.slice(-37) : text
  }

  function matchesProgram(shown, want) {
    if (!shown || !want) return false
    if (want.charAt(0) === "/") return shown === want || shown === root.promptLine(want)
    var bare = "/" + want.replace(/^\.\//, "")
    if (shown.slice(-bare.length) === bare && shown.slice(0, shown.length - bare.length).indexOf(" ") === -1) return true
    return shown === want || shown === root.promptLine(want)
  }

  function heading() {
    if (root.currentLabel !== "") return root.currentLabel
    if (root.program !== "") return "Authorize running a command"
    var clean = root.message.replace(/\s+/g, " ").trim()
    var format = clean.match(/^Authentication is required to format (.+)$/i)
    if (format) return "Authorize formatting of " + format[1]
    return clean !== "" ? clean : "Authentication required"
  }

  function fingerprintFromPam(raw) {
    var lines = String(raw || "").split("\n")
    for (let i = 0; i < lines.length; i++) {
      let line = lines[i].trim()
      if (line.charAt(0) === "#" || !/^-?auth\s+/.test(line)) continue
      if (line.indexOf("pam_fprintd.so") >= 0) return true
    }
    return false
  }

  function refreshLid() {
    Util.capture(["bash", "-c",
      "v=$(busctl get-property org.freedesktop.login1 /org/freedesktop/login1 org.freedesktop.login1.Manager LidClosed 2>/dev/null) && { [[ $v == 'b true' ]] && echo closed || echo open; exit; }; " +
      "for f in /proc/acpi/button/lid/*/state; do [[ -r $f ]] && grep -q closed \"$f\" && { echo closed; exit; }; done; echo open"],
      function(out) { root.lidClosed = String(out).trim() === "closed" })
  }

  function reset() {
    root.submitted = false
    root.errorFlash = false
    secret.text = ""
  }

  function beginFlow() {
    // polkit's own prompt takes the card; a drive being asked for goes back to the queue.
    if (root.driveDevice !== "") {
      root.driveQueue = [{ device: root.driveDevice, label: root.driveLabel }].concat(root.driveQueue)
      root.driveDevice = ""
    }
    root.dismissed = false
    root.reset()
    root.refreshLid()
    var e = root.expected
    root.currentLabel = e && Date.now() <= e.until && root.matchesProgram(root.promptProgram(String(agent.flow ? agent.flow.message : "")), e.program) ? e.label : ""
    if (root.currentLabel !== "") root.expected = null
    Qt.callLater(root.refocus)
  }

  function refocus() {
    if (!root.shown) return
    if (root.fingerprintMode) keyCatcher.forceActiveFocus()
    else secret.forceActiveFocus()
  }

  function submit() {
    if (root.submitted) return
    if (root.driveDevice !== "") {
      root.submitted = true
      root.errorFlash = false
      driveUnlock.secret = secret.text
      driveUnlock.device = root.driveDevice
      driveUnlock.command = ["udisksctl", "unlock", "--no-user-interaction", "--block-device", root.driveDevice, "--key-file", "/dev/stdin"]
      driveUnlock.stdinEnabled = true
      driveUnlock.running = true
      secret.text = ""
      keyCatcher.forceActiveFocus()
      return
    }
    if (!root.flow || !root.flow.isResponseRequired) return
    root.submitted = true
    root.errorFlash = false
    root.flow.submit(secret.text)
    secret.text = ""
    keyCatcher.forceActiveFocus()
  }

  function cancel() {
    var hadDrive = root.driveDevice !== ""
    root.driveDevice = ""
    root.reset()
    if (!hadDrive && agent.isActive) {
      root.dismissed = true
      if (root.flow) root.flow.cancelAuthenticationRequest()
    }
    root.currentLabel = ""
    root.nextDrive()
  }

  function failed() {
    root.submitted = false
    root.errorFlash = true
    secret.text = ""
    errorTimer.restart()
    if (!UiStyle.reduceMotion) shake.restart()
    Qt.callLater(root.refocus)
  }

  function queueDrive(device, label) {
    var dev = String(device || "")
    if (!/^\/dev\/[A-Za-z0-9._\/:-]+$/.test(dev)) return "invalid"
    if (!Util.has("udisksctl")) {
      Util.run(["notify-send", "-a", "Mercury", "Unlock drive", "Install udisks2 to unlock encrypted drives."])
      return "missing-udisksctl"
    }
    if (dev === root.driveDevice || root.driveQueue.some(function(d) { return d.device === dev })) return "queued"
    root.driveQueue = root.driveQueue.concat([{ device: dev, label: String(label || dev) }])
    root.nextDrive()
    return "queued"
  }

  function nextDrive() {
    if (root.driveDevice !== "" || root.polkitShown || root.driveQueue.length === 0) return
    var next = root.driveQueue[0]
    root.driveQueue = root.driveQueue.slice(1)
    root.reset()
    root.driveDevice = next.device
    root.driveLabel = next.label
    root.currentLabel = "Unlock " + next.label
    Qt.callLater(root.refocus)
  }

  function driveChecked(device, code, error) {
    if (code === 0) root.driveQueue = root.driveQueue.filter(function(d) { return d.device !== device })
    if (device !== root.driveDevice) return
    if (code !== 0 && /Incorrect passphrase|No passphrase|Failed to activate/i.test(error)) {
      root.failed()
      return
    }
    if (code !== 0) {
      console.warn("mercury polkit: drive unlock failed: " + error.trim())
      Util.run(["notify-send", "-a", "Mercury", "Unlock drive", "Could not unlock " + root.driveLabel + ": " + error.trim()])
    }
    root.driveDevice = ""
    root.currentLabel = ""
    root.reset()
    root.nextDrive()
  }

  Component.onCompleted: Util.which("udisksctl", null)

  Timer {
    id: errorTimer
    interval: 1200
    onTriggered: root.errorFlash = false
  }

  SequentialAnimation {
    id: shake
    NumberAnimation { target: root; property: "shakeOffset"; to: -8; duration: 35; easing.type: Easing.OutQuad }
    NumberAnimation { target: root; property: "shakeOffset"; to: 8; duration: 50; easing.type: Easing.InOutQuad }
    NumberAnimation { target: root; property: "shakeOffset"; to: -4; duration: 45; easing.type: Easing.InOutQuad }
    NumberAnimation { target: root; property: "shakeOffset"; to: 0; duration: 55; easing.type: Easing.OutQuad }
  }

  FileView {
    path: "/etc/pam.d/polkit-1"
    watchChanges: true
    printErrors: false
    onLoaded: root.fingerprintConfigured = root.fingerprintFromPam(text())
    onLoadFailed: root.fingerprintConfigured = false
    onFileChanged: reload()
  }

  // The passphrase goes over stdin; closing stdin ends it.
  Process {
    id: driveUnlock
    property string secret: ""
    property string device: ""
    stderr: StdioCollector {
      id: driveError
      waitForEnd: true
    }
    onStarted: {
      write(driveUnlock.secret + "\n")
      driveUnlock.secret = ""
      driveUnlock.stdinEnabled = false
    }
    onExited: (exitCode) => root.driveChecked(driveUnlock.device, exitCode, String(driveError.text || ""))
  }

  PolkitAgent {
    id: agent
    path: "/org/mercury/PolkitAgent"

    onAuthenticationRequestStarted: root.beginFlow()
    onIsActiveChanged: {
      if (agent.isActive) return
      root.dismissed = false
      if (root.driveDevice === "") {
        root.reset()
        root.currentLabel = ""
        root.nextDrive()
      }
    }
    onIsRegisteredChanged: {
      if (!agent.isRegistered) console.warn("mercury polkit agent is not registered; another agent may be running")
    }
  }

  Connections {
    target: root.flow
    ignoreUnknownSignals: true

    function onIsResponseRequiredChanged() {
      if (root.flow && root.flow.isResponseRequired) root.submitted = false
      secret.text = ""
      Qt.callLater(root.refocus)
    }

    function onAuthenticationFailed() {
      root.failed()
    }

    function onAuthenticationSucceeded() {
      root.dismissed = true
      root.reset()
    }

    function onAuthenticationRequestCancelled() {
      root.dismissed = true
      root.reset()
    }
  }

  onFingerprintModeChanged: Qt.callLater(root.refocus)

  OverlayWindow {
    id: panel
    shown: root.shown
    layerNamespace: "mercury-polkit"
    onVisibleChanged: if (panel.visible) Qt.callLater(root.refocus)

    Rectangle {
      anchors.fill: parent
      color: UiStyle.scrim
    }

    Item {
      id: keyCatcher
      anchors.fill: parent
      Keys.onPressed: (event) => {
        if (event.key === Qt.Key_Escape) {
          root.cancel()
          event.accepted = true
        }
      }
    }

    Card {
      id: dialog
      anchors.centerIn: parent
      anchors.horizontalCenterOffset: root.shakeOffset
      width: root.fingerprintMode ? UiStyle.space(300) : UiStyle.space(420)
      height: column.implicitHeight + UiStyle.panelPadding * 2
      border.color: root.errorFlash ? Theme.urgent : UiStyle.normalBorder

      Behavior on width {
        NumberAnimation { duration: UiStyle.duration(140); easing.type: Easing.OutCubic }
      }

      Column {
        id: column
        x: UiStyle.panelPadding
        y: UiStyle.panelPadding
        width: dialog.width - UiStyle.panelPadding * 2
        spacing: UiStyle.gapMd

        Row {
          width: parent.width
          spacing: UiStyle.gapMd

          Text {
            id: lockGlyph
            textFormat: Text.PlainText
            text: root.driveDevice !== "" ? "\u{f02ca}" : "\u{f033e}"
            color: Theme.accent
            font.family: Theme.iconFamily
            font.pixelSize: UiStyle.fontTitle + 4
          }

          Column {
            width: parent.width - lockGlyph.width - parent.spacing
            spacing: 2

            Text {
              width: parent.width
              textFormat: Text.PlainText
              text: root.heading()
              color: Theme.foreground
              font.family: Theme.fontFamily
              font.pixelSize: UiStyle.fontTitle
              font.bold: true
              wrapMode: Text.Wrap
            }

            Text {
              width: parent.width
              visible: root.program !== "" && root.driveDevice === ""
              textFormat: Text.PlainText
              text: root.program
              color: Theme.muted
              font.family: Theme.fontFamily
              font.pixelSize: UiStyle.fontSmall
              elide: Text.ElideMiddle
            }
          }
        }

        Text {
          width: parent.width
          visible: text !== "" && root.driveDevice === ""
          textFormat: Text.PlainText
          text: root.flow ? String(root.flow.supplementaryMessage || "") : ""
          color: root.flow && root.flow.supplementaryIsError ? Theme.urgent : Theme.muted
          font.family: Theme.fontFamily
          font.pixelSize: UiStyle.fontSmall
          wrapMode: Text.Wrap
        }

        // Fingerprint mode: just the mark, until PAM asks for a password.
        Column {
          width: parent.width
          visible: root.fingerprintMode
          spacing: UiStyle.gapSm

          Text {
            anchors.horizontalCenter: parent.horizontalCenter
            textFormat: Text.PlainText
            text: "\u{f0237}"
            color: Theme.accent
            font.family: Theme.iconFamily
            font.pixelSize: UiStyle.fontDisplay * 1.6
          }

          Text {
            anchors.horizontalCenter: parent.horizontalCenter
            textFormat: Text.PlainText
            text: "Touch the fingerprint sensor"
            color: Theme.muted
            font.family: Theme.fontFamily
            font.pixelSize: UiStyle.fontSmall
          }
        }

        Text {
          width: parent.width
          visible: !root.fingerprintMode && root.responseRequired
          textFormat: Text.PlainText
          text: root.submitted ? "Checking..."
            : (root.errorFlash ? (root.driveDevice !== "" ? "Wrong passphrase, try again" : "Wrong password, try again")
            : (root.driveDevice !== "" ? "Passphrase for " + root.driveDevice : String(root.flow ? root.flow.inputPrompt || "Password" : "Password")))
          color: root.errorFlash ? Theme.urgent : Theme.muted
          font.family: Theme.fontFamily
          font.pixelSize: UiStyle.fontSmall
        }

        Rectangle {
          width: parent.width
          height: UiStyle.controlHeight + UiStyle.gapSm
          visible: !root.fingerprintMode
          radius: Theme.radius / 2
          color: Theme.surface
          border.width: 1
          border.color: root.errorFlash ? Theme.urgent : (secret.activeFocus ? Theme.accent : UiStyle.normalBorder)

          TextInput {
            id: secret
            anchors.fill: parent
            anchors.leftMargin: UiStyle.gapMd
            anchors.rightMargin: UiStyle.gapMd
            verticalAlignment: TextInput.AlignVCenter
            clip: true
            color: Theme.foreground
            font.family: Theme.fontFamily
            font.pixelSize: UiStyle.fontBody
            echoMode: root.driveDevice === "" && root.flow && root.flow.responseVisible ? TextInput.Normal : TextInput.Password
            enabled: root.responseRequired && !root.submitted
            onAccepted: root.submit()
            Keys.onEscapePressed: root.cancel()
          }
        }

        Row {
          anchors.right: parent.right
          spacing: UiStyle.gapMd

          Button {
            text: "Cancel"
            onClicked: root.cancel()
          }

          Button {
            visible: !root.fingerprintMode
            text: root.driveDevice !== "" ? "Unlock" : "Authenticate"
            accent: Theme.accent
            selected: true
            onClicked: root.submit()
          }
        }
      }
    }
  }

  IpcHandler {
    target: "polkit"

    function expect(program: string, label: string): string {
      if (!program || !label) return "invalid"
      root.expected = { program: String(program), label: String(label), until: Date.now() + 60000 }
      return "ok"
    }

    function unlockDrive(device: string, label: string): string {
      return root.queueDrive(device, label)
    }

    function status(): string {
      return JSON.stringify({
        registered: agent.isRegistered,
        active: agent.isActive,
        shown: root.shown,
        fingerprintConfigured: root.fingerprintConfigured,
        lidClosed: root.lidClosed,
        fingerprintMode: root.fingerprintMode,
        drive: root.driveDevice,
        queuedDrives: root.driveQueue.map(function(d) { return d.device })
      })
    }
  }
}
