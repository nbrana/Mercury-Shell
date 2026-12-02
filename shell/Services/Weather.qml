pragma Singleton

import QtQuick
import Quickshell
import qs.Commons

// Current conditions and a three-day forecast from wttr.in (format j1), as
// omarchy/bin/omarchy-weather-status and the weather panel do. The location is
// Config `weather.location`: a place name, or { name, latitude, longitude }.
// Without one, wttr.in locates the machine by IP. Config `weather.units` is
// "metric" (default) or "imperial". Icons are the widget's job (Bar/Glyphs.js).
Singleton {
  id: root

  property bool ready: false
  // Last error, "" when the last refresh worked. Old data stays on show.
  property string error: ""
  property string location: ""
  // Current conditions, in the configured units.
  property int temp: 0
  property int feelsLike: 0
  property string unit: "C"
  property string condition: ""
  // wttr.in weatherCode, and whether the sun is down at the place.
  property int code: 113
  property bool night: false
  property string wind: ""
  property string humidity: ""
  // [{ date, dayName, max, min, code }], today first. code is the midday weatherCode.
  property var forecast: []
  property var updatedAt: null

  readonly property var configured: Config.get("weather.location", null)
  readonly property bool imperial: Config.get("weather.units", "metric") === "imperial"

  // The wttr.in path: the place, coordinates, or "" for IP detection.
  function queryPath() {
    var loc = root.configured
    if (typeof loc === "string" && loc.trim() !== "") return encodeURIComponent(loc.trim())
    if (loc && typeof loc === "object") {
      if (loc.latitude !== undefined && loc.longitude !== undefined) {
        return encodeURIComponent(loc.latitude + "," + loc.longitude)
      }
      if (loc.name) return encodeURIComponent(String(loc.name))
    }
    return ""
  }

  function refresh() {
    Util.capture(["curl", "-fsS", "--max-time", "10", "https://wttr.in/" + root.queryPath() + "?format=j1"],
      function(out, code) { root.parse(out, code) })
  }

  // "06:45 AM" to minutes after midnight, or -1.
  function minutesOf(clock) {
    var m = String(clock || "").match(/^(\d{1,2}):(\d{2})\s*([AP]M)$/i)
    if (!m) return -1
    var h = Number(m[1]) % 12
    if (m[3].toUpperCase() === "PM") h += 12
    return h * 60 + Number(m[2])
  }

  function dayName(dateString) {
    var parts = String(dateString).split("-")
    if (parts.length !== 3) return ""
    var d = new Date(Number(parts[0]), Number(parts[1]) - 1, Number(parts[2]))
    return Qt.formatDate(d, "ddd")
  }

  function parse(out, code) {
    var data = null
    try {
      data = JSON.parse(out)
    } catch (e) {
      data = null
    }
    if (code !== 0 || !data || !data.current_condition || data.current_condition.length === 0) {
      root.error = "Weather unavailable"
      return
    }

    var cur = data.current_condition[0]
    var days = data.weather || []
    var today = days.length > 0 ? days[0] : null
    var astro = today && today.astronomy && today.astronomy.length > 0 ? today.astronomy[0] : {}

    var now = new Date()
    var minutes = now.getHours() * 60 + now.getMinutes()
    var rise = root.minutesOf(astro.sunrise)
    var set = root.minutesOf(astro.sunset)
    var isNight = rise >= 0 && set >= 0 && (minutes < rise || minutes >= set)

    var area = data.nearest_area && data.nearest_area.length > 0 ? data.nearest_area[0] : null
    root.location = area && area.areaName && area.areaName.length > 0 ? String(area.areaName[0].value || "") : ""

    root.unit = root.imperial ? "F" : "C"
    root.temp = Number(root.imperial ? cur.temp_F : cur.temp_C)
    root.feelsLike = Number(root.imperial ? cur.FeelsLikeF : cur.FeelsLikeC)
    root.condition = cur.weatherDesc && cur.weatherDesc.length > 0 ? String(cur.weatherDesc[0].value || "") : ""
    root.code = Number(cur.weatherCode) || 113
    root.night = isNight
    root.wind = String(cur.windspeedKmph || "") + " km/h " + String(cur.winddir16Point || "")
    root.humidity = String(cur.humidity || "") + "%"

    var list = []
    for (var i = 0; i < Math.min(days.length, 3); i++) {
      var d = days[i]
      var hourly = d.hourly || []
      // Midday (1200) stands for the day's weather.
      var noon = hourly.length > 4 ? hourly[4] : (hourly.length > 0 ? hourly[0] : {})
      list.push({
        date: String(d.date || ""),
        dayName: i === 0 ? "Today" : root.dayName(d.date),
        max: Number(root.imperial ? d.maxtempF : d.maxtempC),
        min: Number(root.imperial ? d.mintempF : d.mintempC),
        code: Number(noon.weatherCode) || 113
      })
    }
    root.forecast = list
    root.error = ""
    root.ready = true
    root.updatedAt = now
  }

  Connections {
    target: Config
    function onMergedChanged() { root.refresh() }
  }

  Timer {
    interval: 1800000
    running: true
    repeat: true
    triggeredOnStart: true
    onTriggered: root.refresh()
  }
}
