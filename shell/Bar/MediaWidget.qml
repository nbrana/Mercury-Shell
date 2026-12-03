// Now-playing chip (port of omarchy/shell/plugins/services/media/BarWidget.qml), id
// `media`, reading Services Media (MPRIS). Hidden while no player has a track.
//   Left click    play / pause
//   Right click   the cover-art panel (id "media": art, track, transport, sources)
//   Middle click  next track
//   Wheel         up: previous track, down: next track (one per notch)
// The title and artist scroll while playing when they do not fit in `maxWidth`. A
// vertical bar shows only the play / pause glyph (compact, icon-only).
// Settings (on the bar entry): maxWidth (px, default 180), scroll (false stops the
// marquee).

pragma ComponentBehavior: Bound

import QtQuick
import qs.Commons
import qs.Services
import qs.Ui
import "panels"
import "Glyphs.js" as Glyphs

Item {
  id: root

  property var bar: null
  property var settings: ({})
  property int orientation: Qt.Horizontal
  property string section: ""

  readonly property bool vertical: root.orientation === Qt.Vertical || (!!root.bar && root.bar.vertical === true)
  readonly property int thickness: root.bar && root.bar.thickness ? root.bar.thickness : Theme.barHeight
  readonly property real maxLabelWidth: Number(root.settings.maxWidth) > 0 ? Number(root.settings.maxWidth) : UiStyle.space(180)
  readonly property bool marquee: root.settings.scroll !== false && !UiStyle.reduceMotion
  readonly property bool shown: Media.hasMedia === true
  readonly property string label: Media.title + (Media.artist !== "" ? "  ·  " + Media.artist : "")
  property real wheelAccumulator: 0

  function wheelSteps(delta) {
    delta = Math.max(-120, Math.min(120, delta))
    if (root.wheelAccumulator * delta < 0) root.wheelAccumulator = 0
    var total = root.wheelAccumulator + delta
    var steps = total < 0 ? Math.ceil(total / 120) : Math.floor(total / 120)
    root.wheelAccumulator = total - steps * 120
    return steps
  }

  visible: root.shown
  implicitWidth: !root.shown ? 0
    : root.vertical ? Math.max(UiStyle.space(22), root.thickness - UiStyle.space(6))
    : row.implicitWidth + UiStyle.space(16)
  implicitHeight: !root.shown ? 0
    : root.vertical ? UiStyle.space(26)
    : Math.max(UiStyle.space(20), Math.min(UiStyle.space(24), root.thickness - UiStyle.space(6)))

  Rectangle {
    anchors.fill: parent
    radius: 4
    color: panel.opened || area.containsMouse ? Theme.surface : "transparent"
  }

  Row {
    id: row
    anchors.centerIn: parent
    spacing: UiStyle.space(6)

    Text {
      id: glyph
      anchors.verticalCenter: parent.verticalCenter
      text: Media.playing ? Glyphs.MEDIA_PAUSE : Glyphs.MEDIA_PLAY
      textFormat: Text.PlainText
      color: Media.playing ? Theme.foreground : Theme.muted
      font.family: Theme.iconFamily
      font.pixelSize: Theme.fontSize
    }

    Item {
      id: clipBox
      visible: !root.vertical && root.label !== ""
      anchors.verticalCenter: parent.verticalCenter
      width: Math.min(root.maxLabelWidth, labelText.implicitWidth)
      height: labelText.implicitHeight
      clip: true

      Text {
        id: labelText
        readonly property bool needsScroll: implicitWidth > clipBox.width + 1
        anchors.verticalCenter: parent.verticalCenter
        text: root.label
        textFormat: Text.PlainText
        color: Theme.foreground
        font.family: Theme.fontFamily
        font.pixelSize: Theme.fontSize

        // Each frame redraws the bar, so it only runs while playing and on show.
        NumberAnimation on x {
          id: scrollAnim
          running: labelText.needsScroll && Media.playing && root.marquee && root.visible
            && !root.vertical && !panel.opened && !(root.bar && root.bar.visible === false)
          onRunningChanged: if (!running) labelText.x = 0
          loops: Animation.Infinite
          duration: Math.max(6000, labelText.implicitWidth * 25)
          from: clipBox.width
          to: -labelText.implicitWidth
        }
      }
    }
  }

  MouseArea {
    id: area
    anchors.fill: parent
    hoverEnabled: true
    cursorShape: Qt.PointingHandCursor
    acceptedButtons: Qt.LeftButton | Qt.RightButton | Qt.MiddleButton

    property bool wasOpen: false
    onPressed: area.wasOpen = panel.opened
    onClicked: (mouse) => {
      if (mouse.button === Qt.RightButton) {
        if (area.wasOpen) panel.close()
        else panel.open()
      } else if (mouse.button === Qt.MiddleButton) {
        Media.next()
      } else {
        Media.playPause()
      }
    }
    onWheel: (wheel) => {
      var steps = root.wheelSteps(wheel.angleDelta.y !== 0 ? wheel.angleDelta.y : wheel.angleDelta.x)
      if (steps > 0) Media.previous()
      else if (steps < 0) Media.next()
      wheel.accepted = true
    }
  }

  BarTooltip {
    target: root
    bar: root.bar
    text: Media.title + (Media.artist !== "" ? " — " + Media.artist : "") + (Media.identity !== "" ? "\n" + Media.identity : "")
    shown: area.containsMouse && !panel.opened
  }

  MediaPanel {
    id: panel
    bar: root.bar
    anchorItem: root
  }
}
