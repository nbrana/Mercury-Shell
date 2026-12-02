import QtQuick
import Quickshell
import qs.Commons

// Centred clock. A click swaps between the main and the alternate format, as
// Omarchy's clock does (its default formats are in omarchy/config/omarchy/shell.json).
// Formats come from Config `clock.format` and `clock.formatAlt`. "ww" stands for the
// ISO week number, which Qt's formatter does not have.
Text {
  id: root

  // The owning PanelWindow (Bar.qml). Set by WidgetSlot.
  property var bar: null
  property bool alternate: false

  readonly property string format: root.alternate
    ? Config.get("clock.formatAlt", "d MMMM 'W'ww yyyy")
    : Config.get("clock.format", "dddd HH:mm")

  property date now: new Date()

  // ISO 8601 week number of a date.
  function isoWeek(d) {
    var t = new Date(Date.UTC(d.getFullYear(), d.getMonth(), d.getDate()))
    var day = t.getUTCDay() || 7
    t.setUTCDate(t.getUTCDate() + 4 - day)
    var yearStart = new Date(Date.UTC(t.getUTCFullYear(), 0, 1))
    return Math.ceil(((t - yearStart) / 86400000 + 1) / 7)
  }

  text: Qt.formatDateTime(root.now, root.format.replace(/ww/g, String(root.isoWeek(root.now)).padStart(2, "0")))
  color: Theme.foreground
  font.family: Theme.fontFamily
  font.pixelSize: Theme.fontSize

  SystemClock {
    id: clock
    precision: SystemClock.Minutes
    onDateChanged: root.now = clock.date
  }

  MouseArea {
    anchors.fill: parent
    cursorShape: Qt.PointingHandCursor
    onClicked: root.alternate = !root.alternate
  }
}
