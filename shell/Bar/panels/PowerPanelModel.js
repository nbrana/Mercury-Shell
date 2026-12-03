// Pure helpers for PowerPanel.qml, ported from omarchy/shell/plugins/panels/power/Model.js.
.pragma library

// The last 24 hours, oldest first, from Battery.usage ({ "<hour epoch>": { screen, plugged,
// used, level } }). An hour with no level of its own (asleep or off) sits on the line between
// its neighbours, marked unmeasured; `change` is the level against the hour before.
function usageChart(hours, nowSeconds) {
  var tallies = hours || {}
  var current = nowSeconds - nowSeconds % 3600
  var columns = []
  for (var i = 23; i >= 0; i--) {
    var start = current - i * 3600
    var hour = tallies[start] || {}
    columns.push({
      start: start,
      level: typeof hour.level === "number" ? hour.level : -1,
      measured: typeof hour.level === "number",
      screen: Math.min(3600, hour.screen || 0),
      plugged: Math.min(3600, hour.plugged || 0),
      change: 0
    })
  }

  var before = -1
  for (var c = 0; c < columns.length; c++) {
    if (!columns[c].measured) continue
    if (before >= 0) {
      for (var gap = before + 1; gap < c; gap++)
        columns[gap].level = columns[before].level + (columns[c].level - columns[before].level) * (gap - before) / (c - before)
    }
    before = c
  }

  var screen = 0
  var used = 0
  for (var n = 0; n < columns.length; n++) {
    screen += columns[n].screen
    used += (tallies[columns[n].start] || {}).used || 0
    if (n > 0 && columns[n - 1].level >= 0 && columns[n].level >= 0)
      columns[n].change = columns[n].level - columns[n - 1].level
  }
  return { columns: columns, screen: screen, used: used }
}

// "2h 05m", "45m", "3h"; "" for nothing.
function duration(seconds) {
  var minutes = Math.round((Number(seconds) || 0) / 60)
  if (minutes <= 0) return ""
  if (minutes < 60) return minutes + "m"
  if (minutes % 60 === 0) return Math.floor(minutes / 60) + "h"
  return Math.floor(minutes / 60) + "h " + String(minutes % 60).padStart(2, "0") + "m"
}

function hourLabel(seconds) {
  var d = new Date(seconds * 1000)
  return String(d.getHours()).padStart(2, "0") + ":" + String(d.getMinutes()).padStart(2, "0")
}

// Tooltip text for one chart column.
function hourText(hour) {
  if (!hour) return ""
  var span = hourLabel(hour.start) + " - " + hourLabel(hour.start + 3600)
  var change = Math.abs(hour.change) < 9.95 ? Math.round(hour.change * 10) / 10 : Math.round(hour.change)
  if (hour.level < 0 || change === 0) return span
  return span + (change > 0 ? " gained " : " used ") + Math.abs(change) + "%"
}

var CHARGING_PHRASES = ["Pumping power", "Injecting electrons", "Pouring juice", "Amassing watts",
  "Hoarding joules", "Sucking volts", "Topping reserves", "Soaking amps", "Inhaling kilowatts"]
var DISCHARGING_PHRASES = ["Slurping power", "Spending joules", "Draining watts", "Burning electrons",
  "Sipping juice", "Spending coulombs", "Bleeding amps", "Guzzling volts", "Munching reserves"]
