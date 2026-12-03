// The bar clock (Omarchy's clock widget) and host of the calendar panel (id "calendar").
//   Left click    the calendar: month grid, ISO weeks, month stepping, week start, year line
//   Right click   the next label format in a fixed ring (Omarchy's presets plus your own
//                 format and formatAlt); the result is saved on the bar entry with
//                 bar.setWidgetSetting, so the label and shell.json always agree
//   Middle click  timezone picker: mercury-pick over `timedatectl list-timezones`; the
//                 chosen zone is applied in a terminal with `timedatectl set-timezone`
// Settings (on the bar entry): format (default "dddd HH:mm"), formatAlt (added to the
// ring), verticalFormat (default "HH\n—\nmm", one line per row on a vertical bar),
// verticalFormatAlt, weekStartDay (the calendar's; "monday", "sunday", ...).
// Older configs: clock.format / clock.formatAlt are read when the entry has none.
// "ww" in a format is the ISO week number, which Qt's formatter does not have. Formats
// that print seconds tick every second, the others every minute.

pragma ComponentBehavior: Bound

import QtQuick
import Quickshell
import qs.Commons
import qs.Ui
import "panels"

Item {
  id: root

  property var bar: null
  property var settings: ({})
  property int orientation: Qt.Horizontal
  property string section: ""

  readonly property bool vertical: root.orientation === Qt.Vertical || (!!root.bar && root.bar.vertical === true)
  readonly property int thickness: root.bar && root.bar.thickness ? root.bar.thickness : Theme.barHeight

  readonly property var horizontalPresets: [
    "dddd HH:mm", "dddd h:mm AP", "dddd HH:mm:ss", "dddd h:mm:ss AP", "HH:mm", "h:mm AP",
    "ddd d MMM HH:mm", "ddd d MMM h:mm AP", "d MMMM 'W'ww yyyy", "yyyy-MM-dd HH:mm"
  ]
  readonly property var verticalPresets: ["HH\n—\nmm", "h\n—\nmm\nAP", "dd\nMMM\n'W'ww\n''yy", "HH\nmm"]

  function setting(key, fallback) {
    var v = root.settings ? root.settings[key] : undefined
    return v === undefined || v === null || v === "" ? fallback : v
  }

  readonly property string formatKey: root.vertical ? "verticalFormat" : "format"
  readonly property string format: String(root.vertical
    ? root.setting("verticalFormat", "HH\n—\nmm")
    : root.setting("format", Config.get("clock.format", "dddd HH:mm")))
  readonly property string formatAlt: String(root.vertical
    ? root.setting("verticalFormatAlt", "dd\nMMM\n'W'ww\n''yy")
    : root.setting("formatAlt", Config.get("clock.formatAlt", "d MMMM 'W'ww yyyy")))

  // Presets in a fixed order plus the configured ones, so cycling walks instead of bouncing.
  readonly property var ring: {
    var out = []
    var all = (root.vertical ? root.verticalPresets : root.horizontalPresets).concat([root.formatAlt, root.format])
    for (let i = 0; i < all.length; i++) {
      let f = String(all[i] || "")
      if (f !== "" && out.indexOf(f) === -1) out.push(f)
    }
    return out
  }

  // Quoted literals do not count: the s in 'Sat' is text.
  readonly property bool showsSeconds: /s/.test(root.format.replace(/'[^']*'?/g, ""))

  property date now: clock.date
  readonly property string displayText: root.formatted(root.now)
  readonly property var lines: root.displayText.split("\n")

  function isoWeek(d) {
    var t = new Date(Date.UTC(d.getFullYear(), d.getMonth(), d.getDate()))
    var day = t.getUTCDay() || 7
    t.setUTCDate(t.getUTCDate() + 4 - day)
    var yearStart = new Date(Date.UTC(t.getUTCFullYear(), 0, 1))
    return Math.ceil(((t - yearStart) / 86400000 + 1) / 7)
  }

  function formatted(d) {
    var week = String(root.isoWeek(d)).padStart(2, "0")
    return Qt.formatDateTime(d, root.format.replace(/ww/g, week))
  }

  function cycleFormat() {
    var i = root.ring.indexOf(root.format)
    var next = root.ring[(i + 1) % root.ring.length]
    if (!next || next === root.format) return
    if (root.bar && typeof root.bar.setWidgetSetting === "function") {
      let err = root.bar.setWidgetSetting("clock", root.formatKey, next)
      if (err === "") return
    }
    // Not on the bar layout (a custom host): fall back to the global setting.
    Config.set(root.vertical ? "clock.verticalFormat" : "clock.format", next)
  }

  // Timezones come from timedatectl; the pick runs in the menu; the change needs polkit,
  // so it runs in a terminal where the prompt and any error stay readable.
  function pickTimezone() {
    if (!Util.has("timedatectl")) return
    Util.capture(["timedatectl", "list-timezones"], function(out, code) {
      if (code !== 0) return
      var zones = String(out).split("\n").filter(function(z) { return /^[A-Za-z0-9_+\-\/]+$/.test(z) })
      if (zones.length === 0) return
      Util.capture([Quickshell.shellDir + "/../bin/mercury-pick", "Timezone"].concat(zones), function(choice, pickCode) {
        var zone = String(choice).trim()
        if (pickCode !== 0 || zones.indexOf(zone) === -1) return
        Util.run(["xdg-terminal-exec", "--title=Set timezone", "-e", "bash", "-c",
          'echo "Setting the timezone to $1"; timedatectl set-timezone "$1" && echo Done.; echo; read -r -p "Press Enter to close " _',
          "bash", zone])
      })
    })
  }

  implicitWidth: root.vertical
    ? Math.max(UiStyle.space(22), root.thickness - UiStyle.space(6))
    : label.implicitWidth + UiStyle.space(18)
  implicitHeight: root.vertical
    ? stack.implicitHeight + UiStyle.space(8)
    : Math.max(UiStyle.space(20), Math.min(UiStyle.space(24), root.thickness - UiStyle.space(6)))

  Rectangle {
    anchors.fill: parent
    radius: 4
    color: calendar.opened || area.containsMouse ? Theme.surface : "transparent"
  }

  Text {
    id: label
    visible: !root.vertical
    anchors.centerIn: parent
    text: root.displayText
    textFormat: Text.PlainText
    color: Theme.foreground
    font.family: Theme.fontFamily
    font.pixelSize: Theme.fontSize
  }

  Column {
    id: stack
    visible: root.vertical
    anchors.centerIn: parent

    Repeater {
      model: root.vertical ? root.lines : []

      Text {
        required property string modelData
        anchors.horizontalCenter: parent.horizontalCenter
        text: modelData
        textFormat: Text.PlainText
        color: Theme.foreground
        font.family: Theme.fontFamily
        font.pixelSize: modelData.length > 3 ? Math.round(Theme.fontSize * 0.85) : Theme.fontSize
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
    onPressed: area.wasOpen = calendar.opened
    onClicked: (mouse) => {
      if (mouse.button === Qt.RightButton) root.cycleFormat()
      else if (mouse.button === Qt.MiddleButton) root.pickTimezone()
      else if (area.wasOpen) calendar.close()
      else calendar.open()
    }
  }

  BarTooltip {
    target: root
    bar: root.bar
    text: "Right click: next format  ·  Middle click: timezone"
    shown: area.containsMouse && !calendar.opened
    delay: 900
  }

  SystemClock {
    id: clock
    precision: root.showsSeconds ? SystemClock.Seconds : SystemClock.Minutes
  }

  CalendarPanel {
    id: calendar
    bar: root.bar
    anchorItem: root
    settings: root.settings
  }
}
