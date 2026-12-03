pragma ComponentBehavior: Bound

// Day strip for one Elsewhen city (port of omarchy's DaylightStrip, as a plain bar): the
// city's 24 local hours, lit where the sun is up, with a tick at the current hour. `daylight`
// is the 24-boolean list from Elsewhen.rows, `hourNow` the fractional local hour.
import QtQuick
import qs.Commons
import qs.Ui as Ui

Item {
  id: strip

  property var daylight: []
  property real hourNow: 0
  readonly property real cellWidth: strip.width / 24

  implicitHeight: Ui.UiStyle.space(6)

  Repeater {
    model: 24

    delegate: Rectangle {
      id: cell
      required property int index
      x: cell.index * strip.cellWidth
      width: Math.max(1, strip.cellWidth - 1)
      height: strip.height
      radius: 1
      color: strip.daylight[cell.index] === true
        ? Util.alpha(Theme.warning, 0.6)
        : Util.alpha(Theme.foreground, 0.12)
    }
  }

  Rectangle {
    visible: strip.daylight.length === 24
    x: Math.max(0, Math.min(strip.width - width, strip.hourNow * strip.cellWidth - width / 2))
    y: -Ui.UiStyle.space(2)
    width: Ui.UiStyle.space(2)
    height: strip.height + Ui.UiStyle.space(4)
    radius: width / 2
    color: Theme.foreground
  }
}
