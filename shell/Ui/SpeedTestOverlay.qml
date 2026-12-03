import QtQuick
import QtQuick.Layouts
import Quickshell.Wayland
import qs.Commons

// Centred speed-test overlay (network or disk): two SpeedDials on a dark scrim, a
// "Run again" button and an error line. Opens on the focused monitor (OverlayWindow).
// Esc, a click on the scrim or the close button emit closeRequested(); Enter or the
// button emit runAgainRequested() when not running. The needles sweep on open.
// API: open, running, title, leftLabel, rightLabel, leftValue, rightValue, leftLive,
//   rightLive, unit ("Mbps"), error ("" when fine), scaleStops (full-scale latch
//   points, smallest first; both dials share the scale and it only grows during a
//   run), fullScale (read), runAgainText, layerNamespace, fontFamily.
// Signals: closeRequested(), runAgainRequested().
OverlayWindow {
  id: root

  property bool open: false
  property bool running: false
  property string title: ""
  property string leftLabel: "DOWNLOAD"
  property string rightLabel: "UPLOAD"
  property real leftValue: 0
  property real rightValue: 0
  property bool leftLive: false
  property bool rightLive: false
  property string unit: "Mbps"
  property string error: ""
  property var scaleStops: [100, 250, 500, 1000, 2500, 5000, 10000]
  property real fullScale: root.scaleStops[0]
  property string runAgainText: "Run again"
  property string fontFamily: Theme.fontFamily

  signal closeRequested()
  signal runAgainRequested()

  readonly property bool failed: root.error !== ""
  // The scrim is near-black in every theme, so the text on it uses a fixed light tone.
  readonly property color onScrim: "white"
  readonly property color onScrimDim: Qt.rgba(1, 1, 1, 0.55)

  function resetScale() {
    root.fullScale = root.scaleStops[0]
  }

  function expandScale(value) {
    for (var i = 0; i < root.scaleStops.length; i++) {
      if (value <= root.scaleStops[i] * 0.92) {
        if (root.scaleStops[i] > root.fullScale) root.fullScale = root.scaleStops[i]
        return
      }
    }
    root.fullScale = root.scaleStops[root.scaleStops.length - 1]
  }

  onRunningChanged: if (root.running) root.resetScale()
  onScaleStopsChanged: root.resetScale()
  onLeftValueChanged: root.expandScale(root.leftValue)
  onRightValueChanged: root.expandScale(root.rightValue)

  Behavior on fullScale {
    NumberAnimation { duration: UiStyle.duration(400); easing.type: Easing.OutCubic }
  }

  shown: root.open
  layerNamespace: "mercury-speed-test"
  shownKeyboardFocus: WlrKeyboardFocus.Exclusive

  onVisibleChanged: {
    if (!root.visible) return
    Qt.callLater(function() {
      if (!root.visible) return
      keyCatcher.forceActiveFocus()
      leftDial.ignite()
      rightDial.ignite()
    })
  }

  Rectangle {
    anchors.fill: parent
    color: Qt.rgba(0, 0, 0, 0.78)

    MouseArea {
      anchors.fill: parent
      onClicked: root.closeRequested()
    }
  }

  Item {
    id: keyCatcher
    anchors.fill: parent
    focus: true

    Keys.onEscapePressed: root.closeRequested()
    Keys.onReturnPressed: if (!root.running) root.runAgainRequested()
    Keys.onEnterPressed: if (!root.running) root.runAgainRequested()

    PanelActionButton {
      anchors.top: parent.top
      anchors.right: parent.right
      anchors.margins: UiStyle.space(24)
      iconText: "\u{f0156}"
      foreground: root.onScrim
      tooltipText: "Close"
      onClicked: root.closeRequested()
    }

    Item {
      id: cluster
      anchors.centerIn: parent
      width: content.implicitWidth
      height: content.implicitHeight
      scale: Math.min(1, (keyCatcher.width - UiStyle.space(32)) / Math.max(1, width),
        (keyCatcher.height - UiStyle.space(32)) / Math.max(1, height))

      MouseArea {
        anchors.fill: parent
      }

      ColumnLayout {
        id: content
        anchors.fill: parent
        spacing: UiStyle.space(16)

        Text {
          visible: root.title !== ""
          text: root.title.toUpperCase()
          textFormat: Text.PlainText
          color: root.onScrimDim
          font.family: root.fontFamily
          font.pixelSize: UiStyle.fontSmall
          font.bold: true
          font.letterSpacing: 2
          horizontalAlignment: Text.AlignHCenter
          Layout.fillWidth: true
        }

        Row {
          spacing: UiStyle.space(48)
          Layout.alignment: Qt.AlignHCenter

          SpeedDial {
            id: leftDial
            label: root.leftLabel
            value: root.leftValue
            live: root.leftLive
            fullScale: root.fullScale
            unit: root.unit
            fontFamily: root.fontFamily
            textColor: root.onScrim
            dimColor: root.onScrimDim
          }

          SpeedDial {
            id: rightDial
            label: root.rightLabel
            value: root.rightValue
            live: root.rightLive
            fullScale: root.fullScale
            unit: root.unit
            fontFamily: root.fontFamily
            textColor: root.onScrim
            dimColor: root.onScrimDim
          }
        }

        Button {
          text: root.runAgainText
          bordered: true
          enabled: !root.running
          opacity: root.running ? 0 : 1
          foreground: root.onScrim
          fontFamily: root.fontFamily
          fontSize: UiStyle.fontSmall
          Layout.alignment: Qt.AlignHCenter
          onClicked: root.runAgainRequested()

          Behavior on opacity {
            NumberAnimation { duration: UiStyle.duration(240); easing.type: Easing.OutCubic }
          }
        }

        Text {
          visible: root.failed
          text: root.error
          textFormat: Text.PlainText
          color: Theme.urgent
          font.family: root.fontFamily
          font.pixelSize: UiStyle.fontSmall
          wrapMode: Text.Wrap
          horizontalAlignment: Text.AlignHCenter
          Layout.fillWidth: true
          Layout.maximumWidth: UiStyle.space(440)
        }
      }
    }
  }
}
