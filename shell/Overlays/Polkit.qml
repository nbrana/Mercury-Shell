import QtQuick
import Quickshell
import Quickshell.Wayland
import Quickshell.Services.Polkit
import qs.Commons
import qs.Services
import qs.Ui

// Polkit authentication agent: the password prompt for privileged actions, on the focused
// output (the first screen when niri reports none). polkitd checks the password itself,
// through its own PAM helper, so this only passes on what the user types, and
// Quickshell.Services.Pam is not needed. Port of omarchy/shell/plugins/polkit, without its
// fingerprint, pkexec-agent and drive-unlock extras.
Item {
  id: root

  readonly property var flow: agent.flow
  readonly property bool active: agent.isActive
  // A password went to polkitd and the answer is pending.
  property bool checking: false
  // The last password was wrong.
  property bool failed: false

  function submit() {
    if (!root.flow || !root.flow.isResponseRequired || root.checking) return
    root.checking = true
    root.failed = false
    root.flow.submit(secret.text)
    secret.text = ""
  }

  function cancel() {
    if (root.flow) root.flow.cancelAuthenticationRequest()
    root.reset()
  }

  function reset() {
    root.checking = false
    root.failed = false
    secret.text = ""
  }

  PolkitAgent {
    id: agent
    path: "/org/mercury/PolkitAgent"

    onAuthenticationRequestStarted: root.reset()
    onIsActiveChanged: {
      if (!agent.isActive) root.reset()
    }
    onIsRegisteredChanged: {
      if (!agent.isRegistered) console.warn("mercury polkit agent is not registered; another agent may be running")
    }
  }

  Connections {
    target: root.flow
    ignoreUnknownSignals: true

    function onIsResponseRequiredChanged() {
      root.checking = false
      secret.text = ""
    }

    function onAuthenticationFailed() {
      root.checking = false
      root.failed = true
      secret.text = ""
    }
  }

  PanelWindow {
    id: panel
    screen: Niri.focusedScreen || Quickshell.screens[0]
    visible: root.active
    color: Qt.alpha(Theme.background, 0.6)
    anchors.top: true
    anchors.bottom: true
    anchors.left: true
    anchors.right: true
    exclusionMode: ExclusionMode.Ignore
    WlrLayershell.namespace: "mercury-polkit"
    WlrLayershell.layer: WlrLayer.Overlay
    WlrLayershell.keyboardFocus: root.active ? WlrKeyboardFocus.Exclusive : WlrKeyboardFocus.None
    onVisibleChanged: {
      if (visible) Qt.callLater(function() { secret.forceActiveFocus() })
    }

    Card {
      id: dialog
      anchors.centerIn: parent
      width: Theme.barHeight * 14
      height: column.height + 2 * Theme.radius * 2

      Column {
        id: column
        x: Theme.radius * 2
        y: Theme.radius * 2
        width: dialog.width - 2 * Theme.radius * 2
        spacing: Theme.radius

        Text {
          width: parent.width
          text: "Authentication required"
          color: Theme.foreground
          font.family: Theme.fontFamily
          font.pixelSize: Theme.fontSize + 2
          font.bold: true
          wrapMode: Text.Wrap
        }

        Text {
          width: parent.width
          visible: text !== ""
          text: root.flow ? String(root.flow.message || "") : ""
          color: Theme.foreground
          font.family: Theme.fontFamily
          font.pixelSize: Theme.fontSize
          wrapMode: Text.Wrap
        }

        Text {
          width: parent.width
          visible: text !== ""
          text: root.flow ? String(root.flow.supplementaryMessage || "") : ""
          color: root.flow && root.flow.supplementaryIsError ? Theme.urgent : Theme.muted
          font.family: Theme.fontFamily
          font.pixelSize: Theme.fontSize - 1
          wrapMode: Text.Wrap
        }

        Text {
          width: parent.width
          visible: root.flow && root.flow.isResponseRequired === true
          text: root.checking ? "Checking..." : (root.failed ? "Wrong password, try again" : String(root.flow ? root.flow.inputPrompt || "Password" : ""))
          color: root.failed ? Theme.urgent : Theme.muted
          font.family: Theme.fontFamily
          font.pixelSize: Theme.fontSize - 1
        }

        Rectangle {
          width: parent.width
          height: Theme.barHeight + Theme.radius / 2
          visible: root.flow && root.flow.isResponseRequired === true
          radius: Theme.radius / 2
          color: Theme.surface
          border.width: 1
          border.color: root.failed ? Theme.urgent : Theme.accent

          TextInput {
            id: secret
            anchors.fill: parent
            anchors.leftMargin: Theme.radius
            anchors.rightMargin: Theme.radius
            verticalAlignment: TextInput.AlignVCenter
            color: Theme.foreground
            font.family: Theme.fontFamily
            font.pixelSize: Theme.fontSize
            echoMode: root.flow && root.flow.responseVisible ? TextInput.Normal : TextInput.Password
            readOnly: root.checking
            focus: true
            onAccepted: root.submit()
            Keys.onEscapePressed: root.cancel()
          }
        }

        Row {
          spacing: Theme.radius

          Rectangle {
            width: cancelLabel.implicitWidth + Theme.radius * 3
            height: cancelLabel.implicitHeight + Theme.radius
            radius: Theme.radius / 2
            color: cancelArea.containsMouse ? Theme.overlay : Theme.surface

            Text {
              id: cancelLabel
              anchors.centerIn: parent
              text: "Cancel"
              color: Theme.foreground
              font.family: Theme.fontFamily
              font.pixelSize: Theme.fontSize
            }

            MouseArea {
              id: cancelArea
              anchors.fill: parent
              hoverEnabled: true
              onClicked: root.cancel()
            }
          }

          Rectangle {
            visible: root.flow && root.flow.isResponseRequired === true
            width: okLabel.implicitWidth + Theme.radius * 3
            height: okLabel.implicitHeight + Theme.radius
            radius: Theme.radius / 2
            color: okArea.containsMouse ? Theme.accent : Theme.surface

            Text {
              id: okLabel
              anchors.centerIn: parent
              text: "Authenticate"
              color: okArea.containsMouse ? Theme.background : Theme.foreground
              font.family: Theme.fontFamily
              font.pixelSize: Theme.fontSize
            }

            MouseArea {
              id: okArea
              anchors.fill: parent
              hoverEnabled: true
              onClicked: root.submit()
            }
          }
        }
      }
    }
  }
}
