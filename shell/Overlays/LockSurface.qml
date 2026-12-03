import QtQuick
import QtQuick.Effects
import Quickshell
import qs.Commons
import qs.Ui

// What one screen of the lock shows (Overlays/Lock.qml puts it in every session-lock
// surface and in the preview). Port of omarchy/shell/plugins/lock/LockView.qml: the
// wallpaper blurred behind a clock and a password field, a fingerprint mark inside the
// field when a finger is enrolled (crossed out, with a notice, when the reader cannot be
// reached), and a head-shake on a wrong password.
// API: wallpaperUrl, fingerprintShown, fingerprintUnavailable, authenticating,
//   failureMessage, failedAttempts, inputEnabled, passwordText (kept in step across
//   screens by the owner). Signals: passwordEdited(text), submitted(text), activity()
//   (any key or pointer move, so the owner can wake the displays).
Item {
  id: root

  property url wallpaperUrl: ""
  property bool fingerprintShown: false
  property bool fingerprintUnavailable: false
  property bool authenticating: false
  property string failureMessage: ""
  property int failedAttempts: 0
  property bool inputEnabled: true
  property string passwordText: ""
  property bool syncing: false
  property bool ready: false

  readonly property int fieldWidth: UiStyle.space(380)
  readonly property int fieldHeight: UiStyle.space(64)
  readonly property bool errorState: root.failureMessage.length > 0

  signal passwordEdited(string text)
  signal submitted(string text)
  signal activity()

  function focusField() {
    if (root.inputEnabled && field.enabled) field.forceActiveFocus()
  }

  function syncText() {
    if (field.text === root.passwordText) return
    root.syncing = true
    field.text = root.passwordText
    root.syncing = false
  }

  onPasswordTextChanged: root.syncText()
  onInputEnabledChanged: if (root.inputEnabled) Qt.callLater(root.focusField)
  onFailedAttemptsChanged: {
    if (!root.ready) return
    if (root.failedAttempts > 0 && !UiStyle.reduceMotion) shake.restart()
    else {
      shake.stop()
      shift.x = 0
    }
  }
  // Focus can drop when the keyboard goes away (a VT switch around suspend); take it back.
  Window.onActiveFocusItemChanged: Qt.callLater(root.focusField)
  Component.onCompleted: {
    root.ready = true
    root.syncText()
    Qt.callLater(root.focusField)
  }

  SystemClock {
    id: clock
    precision: SystemClock.Minutes
  }

  Rectangle {
    anchors.fill: parent
    color: Theme.background
  }

  Image {
    id: wallpaper
    anchors.fill: parent
    source: root.wallpaperUrl
    fillMode: Image.PreserveAspectCrop
    asynchronous: true
    cache: true
    sourceSize.width: root.width
    sourceSize.height: root.height
    visible: false
  }

  MultiEffect {
    anchors.fill: parent
    source: wallpaper
    visible: wallpaper.status === Image.Ready
    autoPaddingEnabled: false
    blurEnabled: true
    blur: 1.0
    blurMax: 64
    blurMultiplier: 1.25
    brightness: -0.12
  }

  MouseArea {
    anchors.fill: parent
    hoverEnabled: true
    onPositionChanged: root.activity()
    onClicked: {
      root.activity()
      root.focusField()
    }
  }

  Column {
    anchors.horizontalCenter: parent.horizontalCenter
    anchors.bottom: card.top
    anchors.bottomMargin: UiStyle.space(36)
    spacing: UiStyle.gapMd

    Text {
      anchors.horizontalCenter: parent.horizontalCenter
      textFormat: Text.PlainText
      text: Qt.formatDateTime(clock.date, "HH:mm")
      color: Theme.foreground
      style: Text.Outline
      styleColor: Util.alpha(Theme.background, 0.4)
      font.family: Theme.fontFamily
      font.pixelSize: Theme.fontSize * 6
    }

    Text {
      anchors.horizontalCenter: parent.horizontalCenter
      textFormat: Text.PlainText
      text: Qt.formatDateTime(clock.date, "dddd, MMMM d")
      color: Theme.foreground
      opacity: 0.85
      font.family: Theme.fontFamily
      font.pixelSize: UiStyle.fontTitle + 2
    }
  }

  Rectangle {
    id: card
    anchors.centerIn: parent
    width: root.fieldWidth
    height: root.fieldHeight
    radius: Theme.radius
    color: Util.alpha(Theme.background, 0.85)
    border.width: 2
    border.color: root.errorState ? Theme.urgent : Theme.accent

    transform: Translate {
      id: shift

      // A head shaking no: four swings that die down.
      SequentialAnimation on x {
        id: shake
        running: false
        NumberAnimation { to: -14; duration: 45; easing.type: Easing.OutQuad }
        NumberAnimation { to: 12; duration: 65; easing.type: Easing.InOutSine }
        NumberAnimation { to: -8; duration: 55; easing.type: Easing.InOutSine }
        NumberAnimation { to: 4; duration: 45; easing.type: Easing.InOutSine }
        NumberAnimation { to: 0; duration: 40; easing.type: Easing.OutQuad }
      }
    }

    TextInput {
      id: field
      anchors.fill: parent
      anchors.leftMargin: UiStyle.space(18) + reserve.width
      anchors.rightMargin: UiStyle.space(18) + reserve.width
      verticalAlignment: TextInput.AlignVCenter
      horizontalAlignment: TextInput.AlignHCenter
      clip: true
      enabled: root.inputEnabled && !root.authenticating
      readOnly: root.authenticating
      echoMode: TextInput.Password
      passwordCharacter: "●"
      passwordMaskDelay: 0
      color: Theme.foreground
      selectionColor: Util.alpha(Theme.accent, 0.35)
      font.family: Theme.fontFamily
      font.pixelSize: UiStyle.fontTitle + 4
      font.letterSpacing: field.text.length > 0 ? 3 : 0
      cursorVisible: activeFocus && field.text.length > 0 && !root.authenticating

      onTextChanged: {
        if (!root.syncing) root.passwordEdited(field.text)
        if (field.text.length > 0) root.activity()
      }

      onAccepted: {
        var text = field.text
        root.passwordEdited("")
        if (text.length > 0) root.submitted(text)
      }

      Keys.onPressed: (event) => {
        root.activity()
        // The key that wakes blanked displays can arrive late and auto-repeat; a held
        // key never types a password, though holding Backspace still clears.
        if (event.isAutoRepeat && event.key !== Qt.Key_Backspace && event.key !== Qt.Key_Delete) {
          event.accepted = true
          return
        }
        if (event.key === Qt.Key_Escape || ((event.modifiers & Qt.ControlModifier) && event.key === Qt.Key_U)) {
          root.passwordEdited("")
          event.accepted = true
        }
      }
    }

    // Keeps the dots centred clear of the fingerprint mark on both sides.
    Item {
      id: reserve
      width: root.fingerprintShown ? fingerprint.implicitWidth + UiStyle.space(12) : 0
    }

    Text {
      anchors.fill: field
      visible: field.text.length === 0
      textFormat: Text.PlainText
      text: root.authenticating ? "Checking..." : (root.errorState ? root.failureMessage
        : (root.fingerprintShown && !root.fingerprintUnavailable ? "Enter password or touch the sensor" : "Enter password"))
      color: root.errorState && !root.authenticating ? Theme.urgent : Theme.muted
      font.family: Theme.fontFamily
      font.pixelSize: UiStyle.fontTitle
      font.italic: root.errorState && !root.authenticating
      horizontalAlignment: Text.AlignHCenter
      verticalAlignment: Text.AlignVCenter
      elide: Text.ElideRight
    }

    Text {
      id: fingerprint
      anchors.right: parent.right
      anchors.rightMargin: UiStyle.space(18)
      anchors.verticalCenter: parent.verticalCenter
      visible: root.fingerprintShown
      textFormat: Text.PlainText
      text: root.fingerprintUnavailable ? "\u{f0eb1}" : "\u{f0237}"
      color: root.fingerprintUnavailable ? Theme.urgent : Theme.muted
      font.family: Theme.iconFamily
      font.pixelSize: UiStyle.fontTitle + 6
    }
  }

  Text {
    anchors.top: card.bottom
    anchors.topMargin: UiStyle.space(18)
    anchors.horizontalCenter: card.horizontalCenter
    visible: root.fingerprintShown && root.fingerprintUnavailable
    textFormat: Text.PlainText
    text: "Fingerprint reader unavailable: use your password"
    color: Theme.urgent
    font.family: Theme.fontFamily
    font.pixelSize: UiStyle.fontBody
    font.italic: true
  }
}
