pragma ComponentBehavior: Bound

import QtQuick
import Quickshell
import Quickshell.Io
import Quickshell.Services.Pam
import Quickshell.Wayland
import qs.Commons

// Lock screen: a Wayland session lock with one surface per screen. Typing goes to the
// surface that holds keyboard focus. The password is checked through PAM service
// `pamService`, which must exist as /etc/pam.d/<pamService>. Without that file, lock()
// refuses, so the session is never locked with no way to unlock it. IPC: `lock lock`.
Scope {
  id: root

  readonly property string pamService: "mercury-lock"
  readonly property string userName: Quickshell.env("USER") || Quickshell.env("LOGNAME")
  readonly property bool locked: sessionLock.locked

  property bool pamReady: false
  property bool authenticating: false
  // Characters typed so far, shown as dots. Cleared after each attempt.
  property string entered: ""
  // Copy handed to PAM for the current attempt. Cleared when the attempt settles.
  property string pending: ""
  property string failure: ""

  // Returns "ok", or "missing-pam" when the PAM service file is absent.
  function lock() {
    if (root.locked) return "ok"
    if (!root.pamReady) return "missing-pam"
    root.reset()
    sessionLock.locked = true
    return "ok"
  }

  function reset() {
    if (pam.active) pam.abort()
    root.entered = ""
    root.pending = ""
    root.failure = ""
    root.authenticating = false
  }

  function submit() {
    if (root.authenticating || root.entered.length === 0) return
    root.pending = root.entered
    root.failure = ""
    root.authenticating = true
    if (!pam.start()) root.attemptDone(false)
  }

  // PAM asks for the password through a prompt. Answer only while an attempt is running.
  function answerPrompt() {
    if (root.authenticating && pam.active && pam.responseRequired) pam.respond(root.pending)
  }

  // onCompleted and onError can both fire, so settle each attempt once.
  function attemptDone(success) {
    if (!root.authenticating) return
    root.authenticating = false
    root.pending = ""
    root.entered = ""
    if (success) sessionLock.locked = false
    else root.failure = "Authentication failed"
  }

  function handleKey(event) {
    if (root.authenticating) {
      event.accepted = true
      return
    }
    if (event.key === Qt.Key_Return || event.key === Qt.Key_Enter) {
      root.submit()
    } else if (event.key === Qt.Key_Backspace) {
      root.entered = root.entered.slice(0, -1)
    } else if (event.key === Qt.Key_Escape) {
      root.entered = ""
    } else if (event.text.length === 1 && event.text.charCodeAt(0) >= 32 && root.entered.length < 256) {
      root.failure = ""
      root.entered += event.text
    } else {
      return
    }
    event.accepted = true
  }

  // The PAM service file must exist before a lock can be taken. Watched, so installing
  // it while the shell runs enables locking without a restart.
  FileView {
    path: "/etc/pam.d/" + root.pamService
    watchChanges: true
    printErrors: false
    onLoaded: root.pamReady = true
    onLoadFailed: root.pamReady = false
    onFileChanged: reload()
  }

  PamContext {
    id: pam
    config: root.pamService
    user: root.userName

    onPamMessage: root.answerPrompt()
    onResponseRequiredChanged: root.answerPrompt()
    onCompleted: function(result) { root.attemptDone(result === PamResult.Success) }
    onError: function(error) { root.attemptDone(false) }
  }

  SystemClock {
    id: clock
    precision: SystemClock.Minutes
  }

  WlSessionLock {
    id: sessionLock

    locked: false
    onLockStateChanged: if (!sessionLock.locked) root.reset()

    WlSessionLockSurface {
      color: Theme.background

      Rectangle {
        anchors.fill: parent
        color: Theme.background
      }

      // Keyboard target. Each surface has one, and the compositor sends keys to the
      // surface it focuses.
      Item {
        anchors.fill: parent
        focus: true
        Component.onCompleted: forceActiveFocus()
        Keys.onPressed: (event) => root.handleKey(event)
      }

      Column {
        anchors.centerIn: parent
        spacing: 28

        Text {
          anchors.horizontalCenter: parent.horizontalCenter
          text: Qt.formatDateTime(clock.date, "HH:mm")
          color: Theme.foreground
          font.family: Theme.fontFamily
          font.pixelSize: Theme.fontSize * 6
        }

        Text {
          anchors.horizontalCenter: parent.horizontalCenter
          text: Qt.formatDateTime(clock.date, "dddd, MMMM d")
          color: Theme.muted
          font.family: Theme.fontFamily
          font.pixelSize: Theme.fontSize + 4
        }

        Rectangle {
          anchors.horizontalCenter: parent.horizontalCenter
          width: 360
          height: 52
          radius: Theme.radius
          color: Theme.surface
          border.width: 2
          border.color: root.failure !== "" ? Theme.urgent : Theme.accent

          Row {
            anchors.centerIn: parent
            spacing: 10

            Repeater {
              model: root.entered.length

              delegate: Rectangle {
                required property int index

                width: 10
                height: 10
                radius: 5
                color: Theme.foreground
              }
            }

            Text {
              visible: root.entered.length === 0
              text: root.authenticating ? "Checking..." : "Enter password"
              color: Theme.muted
              font.family: Theme.fontFamily
              font.pixelSize: Theme.fontSize
            }
          }
        }

        Text {
          anchors.horizontalCenter: parent.horizontalCenter
          visible: root.failure !== ""
          text: root.failure
          color: Theme.urgent
          font.family: Theme.fontFamily
          font.pixelSize: Theme.fontSize
        }
      }
    }
  }

  IpcHandler {
    target: "lock"

    function lock(): string {
      return root.lock()
    }
  }
}
