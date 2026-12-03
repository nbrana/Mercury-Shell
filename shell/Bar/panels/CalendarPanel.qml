// The clock's calendar (port of omarchy/shell/plugins/panels/clock/Panel.qml), id
// "calendar". A read-out, not a picker: today is the only marked day; what moves is the
// month on screen.
//   - hero: today's date (click it to come back to today's month)
//   - year line: how much of the year is behind you
//   - month grid: six rows, ISO week numbers in the first column; click the "W" header
//     to switch the week start between Monday and Sunday (saved as the clock entry's
//     weekStartDay with bar.setWidgetSetting)
//   - month row: chevrons step the month; the wheel over the grid does too
// Keys: Left/Right (h/l) step the month on the month row, Up/Down (j/k) move between
// rows, Enter on the hero goes to today and on the week header flips the week start;
// [ and ] step a month, { and } a year, t today, w week start. Esc closes, Tab moves on.
// Hosted by ClockWidget, which passes `settings` (its bar entry).

pragma ComponentBehavior: Bound

import QtQuick
import Quickshell
import qs.Commons
import qs.Ui

PanelPopup {
  id: panel

  property var settings: ({})

  panelId: "calendar"
  implicitWidth: UiStyle.space(380)

  property date today: new Date()
  property int viewYear: panel.today.getFullYear()
  property int viewMonth: panel.today.getMonth()
  property real wheelAccumulator: 0

  readonly property bool viewingCurrentMonth: panel.viewYear === panel.today.getFullYear() && panel.viewMonth === panel.today.getMonth()
  readonly property var weekdayNames: ["sunday", "monday", "tuesday", "wednesday", "thursday", "friday", "saturday"]
  readonly property int weekStart: panel.normalizedWeekStart(panel.settings ? panel.settings.weekStartDay : null, Qt.locale().firstDayOfWeek)
  readonly property var weekdays: {
    var out = []
    for (let i = 0; i < 7; i++) out.push((panel.weekStart + i) % 7)
    return out
  }
  readonly property string todayKey: panel.dateKey(panel.today.getFullYear(), panel.today.getMonth(), panel.today.getDate())
  readonly property var weeks: panel.monthGrid(panel.viewYear, panel.viewMonth, panel.weekStart, panel.todayKey)
  readonly property real yearDone: {
    var y = panel.today.getFullYear()
    var total = Math.round((Date.UTC(y, 11, 31) - Date.UTC(y, 0, 1)) / 86400000) + 1
    var done = Math.round((Date.UTC(y, panel.today.getMonth(), panel.today.getDate()) - Date.UTC(y, 0, 1)) / 86400000)
    return Math.max(0, Math.min(1, done / total))
  }

  readonly property int weekColumnWidth: UiStyle.space(28)
  readonly property int gutterWidth: UiStyle.space(10)
  readonly property int cellSpacing: UiStyle.space(2)
  readonly property real cellWidth: Math.floor((panel.contentArea.width - panel.weekColumnWidth - panel.gutterWidth - panel.cellSpacing * 8) / 7)
  readonly property int cellHeight: UiStyle.space(28)

  // ---- date maths (Omarchy's clock Model.js) ----------------------------------

  function pad2(n) {
    return (n < 10 ? "0" : "") + n
  }

  function dateKey(y, m, d) {
    return y + "-" + panel.pad2(m + 1) + "-" + panel.pad2(d)
  }

  function normalizedWeekStart(value, fallback) {
    function coerce(v) {
      if (v === undefined || v === null) return null
      if (typeof v === "number") return isFinite(v) ? ((Math.round(v) % 7) + 7) % 7 : null
      var t = String(v).trim().toLowerCase()
      if (t === "") return null
      for (let i = 0; i < 7; i++) {
        if (panel.weekdayNames[i] === t || panel.weekdayNames[i].substr(0, 3) === t) return i
      }
      var n = parseInt(t, 10)
      return isFinite(n) ? ((n % 7) + 7) % 7 : null
    }
    var c = coerce(value)
    if (c !== null) return c
    var f = coerce(fallback)
    return f === null ? 1 : f
  }

  function isoWeek(y, m, d) {
    var date = new Date(Date.UTC(y, m, d))
    var wd = date.getUTCDay() || 7
    date.setUTCDate(date.getUTCDate() + 4 - wd)
    var start = new Date(Date.UTC(date.getUTCFullYear(), 0, 1))
    return Math.ceil(((date.getTime() - start.getTime()) / 86400000 + 1) / 7)
  }

  // Six rows of seven days, walked in UTC (every day is 24 hours there). Each row is
  // numbered by the ISO week owning its Thursday.
  function monthGrid(year, month, start, todayKey) {
    var leading = (new Date(Date.UTC(year, month, 1)).getUTCDay() - start + 7) % 7
    var cursor = new Date(Date.UTC(year, month, 1 - leading))
    var out = []
    for (let w = 0; w < 6; w++) {
      let days = []
      let thursday = null
      for (let i = 0; i < 7; i++) {
        let y = cursor.getUTCFullYear()
        let m = cursor.getUTCMonth()
        let d = cursor.getUTCDate()
        let wd = cursor.getUTCDay()
        if (wd === 4) thursday = { year: y, month: m, day: d }
        let key = panel.dateKey(y, m, d)
        days.push({ key: key, day: d, inMonth: m === month && y === year, weekend: wd === 0 || wd === 6, today: key === todayKey })
        cursor.setUTCDate(cursor.getUTCDate() + 1)
      }
      let a = thursday || { year: year, month: month, day: 1 }
      out.push({ week: panel.isoWeek(a.year, a.month, a.day), days: days })
    }
    return out
  }

  function moveMonth(delta) {
    var t = new Date(Date.UTC(panel.viewYear, panel.viewMonth + delta, 1))
    panel.viewYear = t.getUTCFullYear()
    panel.viewMonth = t.getUTCMonth()
  }

  function goToToday() {
    panel.today = new Date()
    panel.viewYear = panel.today.getFullYear()
    panel.viewMonth = panel.today.getMonth()
  }

  // Monday <-> Sunday; any other configured start lands on Monday.
  function toggleWeekStart() {
    var next = panel.weekStart === 1 ? 0 : 1
    if (panel.bar && typeof panel.bar.setWidgetSetting === "function")
      panel.bar.setWidgetSetting("clock", "weekStartDay", panel.weekdayNames[next])
  }

  function wheel(delta) {
    delta = Math.max(-120, Math.min(120, delta))
    if (panel.wheelAccumulator * delta < 0) panel.wheelAccumulator = 0
    var total = panel.wheelAccumulator + delta
    var steps = total < 0 ? Math.ceil(total / 120) : Math.floor(total / 120)
    panel.wheelAccumulator = total - steps * 120
    if (steps !== 0) panel.moveMonth(-steps)
  }

  onOpenedChanged: {
    if (!panel.opened) return
    panel.goToToday()
    Qt.callLater(function() { if (panel.opened) panel.setCursor(monthRow) })
  }

  onTextKey: (text, modifiers) => {
    if (text === "[") panel.moveMonth(-1)
    else if (text === "]") panel.moveMonth(1)
    else if (text === "{") panel.moveMonth(-12)
    else if (text === "}") panel.moveMonth(12)
    else if (text === "t" || text === "T") panel.goToToday()
    else if (text === "w" || text === "W") panel.toggleWeekStart()
  }

  // Midnight rolls today over; a view on the current month follows it.
  SystemClock {
    id: clock
    precision: SystemClock.Minutes
    onDateChanged: {
      var d = clock.date
      if (d.getDate() === panel.today.getDate() && d.getMonth() === panel.today.getMonth()) return
      var follow = panel.viewingCurrentMonth
      panel.today = d
      if (follow) panel.goToToday()
    }
  }

  // ---- hero -------------------------------------------------------------------

  CursorSurface {
    id: hero
    property bool panelFocusable: true
    property var ownerPanel: null
    function panelActivate(modifiers) {
      panel.goToToday()
    }

    width: parent.width
    height: heroRow.implicitHeight + UiStyle.space(8)

    Row {
      id: heroRow
      anchors.centerIn: parent
      spacing: UiStyle.space(14)

      Text {
        anchors.verticalCenter: parent.verticalCenter
        text: "󰃭"
        color: heroMouse.containsMouse && !panel.viewingCurrentMonth ? Theme.accent : Theme.foreground
        font.family: Theme.iconFamily
        font.pixelSize: UiStyle.fontDisplay
      }

      Text {
        anchors.verticalCenter: parent.verticalCenter
        text: Qt.formatDate(panel.today, "d MMMM")
        textFormat: Text.PlainText
        color: heroMouse.containsMouse && !panel.viewingCurrentMonth ? Theme.accent : Theme.foreground
        font.family: Theme.fontFamily
        font.pixelSize: UiStyle.fontDisplay
        font.bold: true
      }
    }

    MouseArea {
      id: heroMouse
      anchors.fill: parent
      hoverEnabled: true
      cursorShape: panel.viewingCurrentMonth ? Qt.ArrowCursor : Qt.PointingHandCursor
      onClicked: panel.goToToday()
      onPositionChanged: (mouse) => panel.hoverRow(hero, mouse)
    }

    ToolTip {
      visible: heroMouse.containsMouse && !panel.viewingCurrentMonth
      text: "Back to today"
    }
  }

  // ---- year line ----------------------------------------------------------------

  Item {
    width: parent.width
    height: Math.max(yearLabel.implicitHeight, UiStyle.space(12))

    Text {
      id: yearLabel
      anchors.left: parent.left
      anchors.verticalCenter: parent.verticalCenter
      text: String(panel.today.getFullYear())
      color: Theme.muted
      font.family: Theme.fontFamily
      font.pixelSize: UiStyle.fontSmall
      font.letterSpacing: 1
    }

    Text {
      id: yearPercent
      anchors.right: parent.right
      anchors.verticalCenter: parent.verticalCenter
      text: Math.round(panel.yearDone * 100) + "%"
      color: Theme.foreground
      font.family: Theme.fontFamily
      font.pixelSize: UiStyle.fontSmall
    }

    Rectangle {
      anchors.left: yearLabel.right
      anchors.right: yearPercent.left
      anchors.leftMargin: UiStyle.gapLg
      anchors.rightMargin: UiStyle.gapLg
      anchors.verticalCenter: parent.verticalCenter
      height: UiStyle.space(6)
      radius: height / 2
      color: Util.alpha(Theme.foreground, 0.12)

      Rectangle {
        width: Math.round(parent.width * panel.yearDone)
        height: parent.height
        radius: parent.radius
        color: Theme.accent
      }
    }
  }

  // ---- grid -----------------------------------------------------------------------

  Item {
    width: parent.width
    height: grid.implicitHeight + UiStyle.gapSm

    WheelHandler {
      onWheel: (event) => panel.wheel(event.angleDelta.y)
    }

    Column {
      id: grid
      anchors.horizontalCenter: parent.horizontalCenter
      spacing: UiStyle.space(2)

      Row {
        spacing: panel.cellSpacing

        CursorSurface {
          id: weekHeader
          property bool panelFocusable: true
          property var ownerPanel: null
          function panelActivate(modifiers) {
            panel.toggleWeekStart()
          }

          width: panel.weekColumnWidth
          height: UiStyle.space(18)

          Text {
            anchors.centerIn: parent
            text: "W"
            color: weekMouse.containsMouse ? Theme.accent : Theme.muted
            font.family: Theme.fontFamily
            font.pixelSize: UiStyle.fontSmall
            font.bold: true
          }

          MouseArea {
            id: weekMouse
            anchors.fill: parent
            hoverEnabled: true
            cursorShape: Qt.PointingHandCursor
            onClicked: panel.toggleWeekStart()
            onPositionChanged: (mouse) => panel.hoverRow(weekHeader, mouse)
          }

          ToolTip {
            visible: weekMouse.containsMouse
            text: "Start weeks on " + Qt.locale().dayName(panel.weekStart === 1 ? 0 : 1, Locale.LongFormat)
          }
        }

        Item {
          width: panel.gutterWidth
          height: 1
        }

        Repeater {
          model: panel.weekdays

          Text {
            required property int modelData
            width: panel.cellWidth
            height: UiStyle.space(18)
            horizontalAlignment: Text.AlignHCenter
            verticalAlignment: Text.AlignVCenter
            text: Qt.locale().dayName(modelData, Locale.ShortFormat).toUpperCase()
            color: Theme.muted
            font.family: Theme.fontFamily
            font.pixelSize: UiStyle.fontSmall
            font.bold: true
          }
        }
      }

      Repeater {
        model: panel.weeks

        Row {
          id: weekRow
          required property var modelData
          spacing: panel.cellSpacing

          Text {
            width: panel.weekColumnWidth
            height: panel.cellHeight
            horizontalAlignment: Text.AlignHCenter
            verticalAlignment: Text.AlignVCenter
            text: weekRow.modelData.week
            color: Util.alpha(Theme.muted, 0.7)
            font.family: Theme.fontFamily
            font.pixelSize: UiStyle.fontSmall
          }

          Rectangle {
            width: panel.gutterWidth
            height: panel.cellHeight
            color: "transparent"

            Rectangle {
              anchors.horizontalCenter: parent.horizontalCenter
              width: 1
              height: parent.height
              color: UiStyle.separator
            }
          }

          Repeater {
            model: weekRow.modelData.days

            Rectangle {
              id: cell
              required property var modelData

              width: panel.cellWidth
              height: panel.cellHeight
              radius: Theme.radius - 2
              color: cell.modelData.today ? UiStyle.selectedFill : "transparent"
              border.width: cell.modelData.today ? 1 : 0
              border.color: Theme.accent

              Text {
                anchors.centerIn: parent
                text: cell.modelData.day
                color: !cell.modelData.inMonth ? Util.alpha(Theme.muted, 0.45)
                  : cell.modelData.weekend ? Theme.muted
                  : Theme.foreground
                font.family: Theme.fontFamily
                font.pixelSize: UiStyle.fontBody
                font.bold: cell.modelData.today
              }
            }
          }
        }
      }
    }
  }

  // ---- month row ----------------------------------------------------------------

  CursorSurface {
    id: monthRow
    property bool panelFocusable: true
    property var ownerPanel: null
    function panelAdjust(step) {
      panel.moveMonth(step)
    }
    function panelActivate(modifiers) {
      panel.goToToday()
    }

    width: parent.width
    height: UiStyle.rowHeight

    PanelActionButton {
      anchors.left: parent.left
      anchors.verticalCenter: parent.verticalCenter
      iconText: "󰅁"
      tooltipText: "Previous month"
      onClicked: panel.moveMonth(-1)
    }

    Text {
      anchors.centerIn: parent
      text: Qt.formatDate(new Date(panel.viewYear, panel.viewMonth, 1, 12), "MMMM yyyy").toUpperCase()
      textFormat: Text.PlainText
      color: panel.viewingCurrentMonth ? Theme.foreground : Theme.accent
      font.family: Theme.fontFamily
      font.pixelSize: UiStyle.fontBody
      font.letterSpacing: 1
    }

    PanelActionButton {
      anchors.right: parent.right
      anchors.verticalCenter: parent.verticalCenter
      iconText: "󰅂"
      tooltipText: "Next month"
      onClicked: panel.moveMonth(1)
    }

    MouseArea {
      anchors.fill: parent
      z: -1
      hoverEnabled: true
      acceptedButtons: Qt.NoButton
      onPositionChanged: (mouse) => panel.hoverRow(monthRow, mouse)
    }
  }
}
