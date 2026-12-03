pragma ComponentBehavior: Bound

import QtQuick
import qs.Commons

// Horizontal slider with optional label, readout and notches (port of Omarchy's
// PanelSlider). moved(v) fires for the user's changes only, so the owner's binding on
// `value` is never overwritten by its own updates.
// API: value, minimum (0), maximum (1), step (0.05: wheel and h/l), integer (round),
//   tickCount (> 1 draws that many evenly spaced notches), snapToTicks (drag snaps to
//   them), label ("" hides; labelWidth 72), showValue (readout on the right),
//   formatValue: function(v) -> string (default: percent of the range),
//   hasCursor / panelFocusable (true) / ownerPanel: panel keyboard cursor (h/l adjust),
//   dragging, liveValue (read-only use).
// Signals: moved(real value) while dragging/clicking/wheeling, released(real value) at
//   the end of a gesture, rightClicked() (e.g. mute).
Item {
  id: root

  property real value: 0
  property real minimum: 0
  property real maximum: 1
  property real step: 0.05
  property bool integer: false
  property int tickCount: 0
  property bool snapToTicks: false
  property string label: ""
  property int labelWidth: 72
  property bool showValue: false
  property var formatValue: null
  property bool hasCursor: false
  property bool panelFocusable: true
  property var ownerPanel: null
  property bool dragging: false
  property real liveValue: value

  signal moved(real value)
  signal released(real value)
  signal rightClicked()

  onValueChanged: if (!root.dragging) root.liveValue = root.value

  readonly property real range: Math.max(0.0001, root.maximum - root.minimum)
  readonly property real progress: Math.max(0, Math.min(1, (root.liveValue - root.minimum) / root.range))
  readonly property bool hot: mouseArea.containsMouse || root.dragging || root.hasCursor

  implicitWidth: 300
  implicitHeight: Math.max(UiStyle.space(24), knobSize + 8)
  readonly property real knobSize: UiStyle.space(14)

  function text() {
    if (typeof root.formatValue === "function") return root.formatValue(root.liveValue)
    return Math.round(root.progress * 100) + "%"
  }

  function clampValue(v) {
    var out = Math.max(root.minimum, Math.min(root.maximum, v))
    if (root.snapToTicks && root.tickCount > 1) {
      let unit = root.range / (root.tickCount - 1)
      out = root.minimum + Math.round((out - root.minimum) / unit) * unit
    }
    if (root.integer) out = Math.round(out)
    return out
  }

  function setLive(v) {
    var next = root.clampValue(v)
    root.liveValue = next
    root.moved(next)
  }

  // Panel keyboard: h/l and Left/Right.
  function panelAdjust(dir) {
    if (!root.enabled) return
    var unit = root.snapToTicks && root.tickCount > 1 ? root.range / (root.tickCount - 1) : root.step
    root.setLive(root.liveValue + dir * unit)
    root.released(root.liveValue)
  }

  onParentChanged: if (!root.ownerPanel) root.ownerPanel = PanelRegistry.panelFor(root)
  Component.onCompleted: if (!root.ownerPanel) root.ownerPanel = PanelRegistry.panelFor(root)

  CursorSurface {
    anchors.fill: parent
    anchors.leftMargin: -4
    anchors.rightMargin: -4
    hasCursor: root.hasCursor
  }

  Text {
    id: name
    visible: root.label !== ""
    anchors.left: parent.left
    anchors.verticalCenter: parent.verticalCenter
    width: visible ? root.labelWidth : 0
    text: root.label
    textFormat: Text.PlainText
    elide: Text.ElideRight
    color: Theme.muted
    font.family: Theme.fontFamily
    font.pixelSize: UiStyle.fontBody
  }

  Text {
    id: readout
    visible: root.showValue
    anchors.right: parent.right
    anchors.verticalCenter: parent.verticalCenter
    width: visible ? Math.max(40, implicitWidth) : 0
    horizontalAlignment: Text.AlignRight
    text: root.text()
    textFormat: Text.PlainText
    color: Theme.foreground
    font.family: Theme.fontFamily
    font.pixelSize: UiStyle.fontBody
  }

  Item {
    id: trackArea
    anchors.left: name.visible ? name.right : parent.left
    anchors.leftMargin: name.visible ? 8 : 0
    anchors.right: readout.visible ? readout.left : parent.right
    anchors.rightMargin: readout.visible ? 8 : 0
    anchors.top: parent.top
    anchors.bottom: parent.bottom

    Rectangle {
      id: track
      anchors.verticalCenter: parent.verticalCenter
      anchors.left: parent.left
      anchors.right: parent.right
      anchors.leftMargin: root.knobSize / 2
      anchors.rightMargin: root.knobSize / 2
      height: UiStyle.space(6)
      radius: height / 2
      color: Theme.surface
    }

    Rectangle {
      anchors.verticalCenter: track.verticalCenter
      anchors.left: track.left
      height: track.height
      radius: track.radius
      width: track.width * root.progress
      color: root.enabled ? Theme.accent : Theme.overlay

      Behavior on width {
        enabled: !root.dragging
        NumberAnimation { duration: UiStyle.duration(120); easing.type: Easing.OutCubic }
      }
    }

    Repeater {
      model: root.tickCount > 1 ? root.tickCount : 0

      delegate: Rectangle {
        required property int index
        width: 2
        height: track.height + 4
        radius: 1
        color: Theme.background
        anchors.verticalCenter: track.verticalCenter
        x: track.x + track.width * (index / (root.tickCount - 1)) - width / 2
      }
    }

    Rectangle {
      id: knob
      width: root.knobSize
      height: root.knobSize
      radius: width / 2
      color: root.enabled ? Theme.foreground : Theme.muted
      border.color: Theme.background
      border.width: 2
      anchors.verticalCenter: track.verticalCenter
      x: track.x + track.width * root.progress - width / 2
      scale: root.hot ? 1.12 : 1

      Behavior on x {
        enabled: !root.dragging
        NumberAnimation { duration: UiStyle.duration(120); easing.type: Easing.OutCubic }
      }
      Behavior on scale {
        NumberAnimation { duration: UiStyle.duration(100) }
      }
    }

    MouseArea {
      id: mouseArea
      anchors.fill: parent
      anchors.topMargin: -4
      anchors.bottomMargin: -4
      enabled: root.enabled
      hoverEnabled: true
      preventStealing: true
      cursorShape: Qt.PointingHandCursor
      acceptedButtons: Qt.LeftButton | Qt.RightButton

      function valueAt(x) {
        if (track.width <= 0) return root.minimum
        var f = Math.max(0, Math.min(1, (x - track.x) / track.width))
        return root.minimum + f * root.range
      }

      onPressed: (mouse) => {
        if (mouse.button !== Qt.LeftButton) return
        root.dragging = true
        root.setLive(valueAt(mouse.x))
      }
      onPositionChanged: (mouse) => {
        if (root.dragging) root.setLive(valueAt(mouse.x))
        else if (root.ownerPanel) root.ownerPanel.hoverRow(root, mouse)
      }
      onReleased: (mouse) => {
        if (mouse.button !== Qt.LeftButton || !root.dragging) return
        root.dragging = false
        root.released(root.liveValue)
        root.liveValue = root.value
      }
      onCanceled: {
        root.dragging = false
        root.liveValue = root.value
      }
      onClicked: (mouse) => {
        if (mouse.button === Qt.RightButton) root.rightClicked()
      }
      onWheel: (wheel) => {
        if (wheel.angleDelta.y === 0) return
        root.panelAdjust(wheel.angleDelta.y > 0 ? 1 : -1)
      }
    }
  }
}
