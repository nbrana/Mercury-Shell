pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Shapes
import qs.Commons

// One car-cluster style gauge: an open 270 degree arc (gap at the bottom), a faint tick
// ring, an accent value arc with a soft glow, a needle that fades toward the pivot, and
// a digital readout. Used by SpeedTestOverlay; usable alone.
// API: label (under the dial), value, fullScale (value at the end of the arc), unit,
//   live (measuring now: full opacity even at 0), diameter, fontFamily, textColor,
//   dimColor, ignite() (sweep to full scale and back, then follow value).
Item {
  id: dial

  property string label: ""
  property real value: 0
  property real fullScale: 100
  property string unit: ""
  property bool live: false
  property real diameter: UiStyle.space(210)
  property string fontFamily: Theme.fontFamily
  property color textColor: Theme.foreground
  property color dimColor: Theme.muted
  property color accent: Theme.accent

  readonly property real dialStart: 135
  readonly property real dialSweep: 270
  readonly property int tickCount: 46
  readonly property real arcWidth: UiStyle.space(4)
  readonly property real arcRadius: dial.diameter / 2 - dial.arcWidth
  readonly property bool engaged: dial.live || dial.value > 0

  property real shown: 0
  readonly property real reading: ignition.running ? dial.value : dial.shown
  readonly property real fraction: dial.fullScale > 0 ? Math.max(0, Math.min(1, dial.shown / dial.fullScale)) : 0
  readonly property bool arcVisible: dial.fraction > 0.004

  function ignite() {
    ignition.restart()
  }

  function format(v) {
    return v < 10 ? v.toFixed(1) : String(Math.round(v))
  }

  width: dial.diameter
  height: dial.diameter
  implicitWidth: dial.diameter
  implicitHeight: dial.diameter
  opacity: dial.engaged ? 1 : 0.5

  Behavior on opacity {
    NumberAnimation { duration: UiStyle.duration(240); easing.type: Easing.OutCubic }
  }
  Behavior on shown {
    enabled: !ignition.running
    NumberAnimation { duration: UiStyle.duration(600); easing.type: Easing.OutCubic }
  }

  onValueChanged: if (!ignition.running) dial.shown = dial.value

  SequentialAnimation {
    id: ignition
    NumberAnimation { target: dial; property: "shown"; to: dial.fullScale; duration: UiStyle.duration(550); easing.type: Easing.InOutCubic }
    NumberAnimation { target: dial; property: "shown"; to: 0; duration: UiStyle.duration(650); easing.type: Easing.OutCubic }
    onFinished: dial.shown = dial.value
  }

  Shape {
    anchors.fill: parent
    preferredRendererType: Shape.CurveRenderer

    ShapePath {
      strokeWidth: dial.arcWidth
      strokeColor: Util.alpha(dial.textColor, 0.14)
      fillColor: "transparent"
      capStyle: ShapePath.RoundCap
      PathAngleArc {
        centerX: dial.width / 2
        centerY: dial.height / 2
        radiusX: dial.arcRadius
        radiusY: dial.arcRadius
        startAngle: dial.dialStart
        sweepAngle: dial.dialSweep
      }
    }

    ShapePath {
      strokeWidth: dial.arcWidth * 3
      strokeColor: dial.arcVisible ? Util.alpha(dial.accent, 0.18) : "transparent"
      fillColor: "transparent"
      capStyle: ShapePath.RoundCap
      PathAngleArc {
        centerX: dial.width / 2
        centerY: dial.height / 2
        radiusX: dial.arcRadius
        radiusY: dial.arcRadius
        startAngle: dial.dialStart
        sweepAngle: dial.dialSweep * dial.fraction
      }
    }

    ShapePath {
      strokeWidth: dial.arcWidth
      strokeColor: dial.arcVisible ? dial.accent : "transparent"
      fillColor: "transparent"
      capStyle: ShapePath.RoundCap
      PathAngleArc {
        centerX: dial.width / 2
        centerY: dial.height / 2
        radiusX: dial.arcRadius
        radiusY: dial.arcRadius
        startAngle: dial.dialStart
        sweepAngle: dial.dialSweep * dial.fraction
      }
    }
  }

  Repeater {
    model: dial.tickCount

    delegate: Item {
      id: tick
      required property int index
      readonly property bool major: tick.index % 5 === 0

      width: dial.width
      height: dial.height
      rotation: dial.dialStart + (tick.index / (dial.tickCount - 1)) * dial.dialSweep - 270

      Rectangle {
        anchors.horizontalCenter: parent.horizontalCenter
        y: dial.arcWidth * 2 + (tick.major ? 0 : 2)
        width: tick.major ? 2 : 1
        height: tick.major ? UiStyle.space(10) : UiStyle.space(6)
        radius: width / 2
        color: Util.alpha(dial.textColor, tick.major ? 0.3 : 0.12)
      }
    }
  }

  Item {
    anchors.fill: parent
    rotation: dial.dialStart + dial.fraction * dial.dialSweep - 270

    Rectangle {
      anchors.horizontalCenter: parent.horizontalCenter
      y: dial.arcWidth * 2 + UiStyle.space(10)
      width: Math.max(2, UiStyle.space(3))
      height: dial.diameter * 0.32
      radius: width / 2
      gradient: Gradient {
        GradientStop { position: 0.0; color: dial.accent }
        GradientStop { position: 0.55; color: dial.accent }
        GradientStop { position: 1.0; color: "transparent" }
      }
    }
  }

  Column {
    anchors.horizontalCenter: parent.horizontalCenter
    anchors.top: parent.verticalCenter
    anchors.topMargin: UiStyle.space(14)

    Text {
      anchors.horizontalCenter: parent.horizontalCenter
      text: dial.format(dial.reading)
      textFormat: Text.PlainText
      color: dial.textColor
      font.family: dial.fontFamily
      font.pixelSize: UiStyle.fontDisplay
      font.bold: true
    }

    Text {
      anchors.horizontalCenter: parent.horizontalCenter
      text: dial.unit
      textFormat: Text.PlainText
      color: dial.dimColor
      font.family: dial.fontFamily
      font.pixelSize: UiStyle.fontSmall
    }
  }

  Text {
    anchors.horizontalCenter: parent.horizontalCenter
    anchors.bottom: parent.bottom
    text: dial.label
    textFormat: Text.PlainText
    color: dial.dimColor
    font.family: dial.fontFamily
    font.pixelSize: UiStyle.fontSmall
    font.bold: true
    font.letterSpacing: 1.5
  }
}
