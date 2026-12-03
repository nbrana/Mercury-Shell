pragma Singleton

import QtQuick
import Quickshell
import Quickshell.Io
import qs.Commons

// Weather from Open-Meteo (current conditions with day/night, and a 7-day forecast),
// ported from Omarchy's weather panel. No API key.
// Location: Config `weather.location` = { name, latitude, longitude } (a bare place name
// still works: it is geocoded once). Unset means the machine is located by IP (ipinfo.io,
// then ipapi.co as a fallback). bin/mercury-weather-location edits it from scripts.
// Units: Config `weather.units` "metric" | "imperial"; unset follows the place's country
// (US, Liberia, Myanmar use imperial), then the system locale.
//
// State: ready, loading, error, location, latitude, longitude, autoLocated, temp,
//   feelsLike, unit ("C" | "F"), condition, code (wttr.in-style code, for Glyphs.weather),
//   wmoCode, night, wind ("12 km/h NW"), windSpeed, windUnit, humidity ("54%"),
//   sunrise, sunset (Date or null), forecast: [{ date, dayName, max, min, code, wmoCode,
//   condition, rainChance }] (today first, 7 days), updatedAt, configured, imperial.
// Actions: refresh(), relocate() (forget the IP location and look it up again),
//   setLocation({ name, latitude, longitude }), clearLocation(),
//   searchPlaces(text, done([{ name, description, latitude, longitude, country }])),
//   forecastText() (the whole report as text), notifyForecast() (notify-send),
//   conditionFor(wmo), codeFor(wmo).
// IPC target `weather`: refresh, status, notify, location <name> (geocoded), auto.
Singleton {
  id: root

  readonly property string userAgent: "mercury-shell (Quickshell)"

  property bool ready: false
  property bool loading: false
  property string error: ""
  property string location: ""
  property real latitude: 0
  property real longitude: 0
  property bool autoLocated: false
  property string country: ""
  property int temp: 0
  property int feelsLike: 0
  readonly property string unit: root.imperial ? "F" : "C"
  property string condition: ""
  property int code: 113
  property int wmoCode: 0
  property bool night: false
  property string wind: ""
  property int windSpeed: 0
  readonly property string windUnit: root.imperial ? "mph" : "km/h"
  property string humidity: ""
  property var sunrise: null
  property var sunset: null
  property var forecast: []
  property var updatedAt: null

  readonly property var configured: Config.get("weather.location", null)
  readonly property string unitsSetting: String(Config.get("weather.units", "") || "").toLowerCase()
  readonly property bool imperial: {
    if (root.unitsSetting === "imperial") return true
    if (root.unitsSetting === "metric") return false
    var c = root.country.toLowerCase()
    if (c !== "") return ["us", "usa", "united states", "united states of america", "lr", "liberia", "mm", "myanmar", "burma"].indexOf(c) >= 0
    return Qt.locale().measurementSystem === Locale.ImperialUSSystem
  }

  // The detected place, kept between refreshes: { name, latitude, longitude, country }.
  property var detected: null
  property var geocodedName: null

  // --- codes ------------------------------------------------------------------------

  // WMO weather code -> words.
  function conditionFor(wmo) {
    var c = Number(wmo)
    if (c === 0) return "Clear"
    if (c === 1) return "Mainly clear"
    if (c === 2) return "Partly cloudy"
    if (c === 3) return "Overcast"
    if (c === 45 || c === 48) return "Fog"
    if (c >= 51 && c <= 55) return "Drizzle"
    if (c === 56 || c === 57) return "Freezing drizzle"
    if (c === 61 || c === 63) return "Rain"
    if (c === 65) return "Heavy rain"
    if (c === 66 || c === 67) return "Freezing rain"
    if (c === 71 || c === 73) return "Snow"
    if (c === 75) return "Heavy snow"
    if (c === 77) return "Snow grains"
    if (c >= 80 && c <= 82) return "Rain showers"
    if (c === 85 || c === 86) return "Snow showers"
    if (c === 95) return "Thunderstorm"
    if (c === 96 || c === 99) return "Thunderstorm with hail"
    return "Unknown"
  }

  // WMO code -> the wttr.in code Glyphs.weather draws (Omarchy's iconForOpenMeteoCode).
  function codeFor(wmo) {
    var c = Number(wmo)
    if (c === 0) return 113
    if (c === 1 || c === 2) return 116
    if (c === 3) return 119
    if (c === 45 || c === 48) return 143
    if ([51, 53, 55, 56, 57, 61].indexOf(c) >= 0) return 266
    if ([63, 65, 66, 67, 80, 81, 82].indexOf(c) >= 0) return 308
    if ([71, 73, 75, 77, 85, 86].indexOf(c) >= 0) return 338
    if ([95, 96, 99].indexOf(c) >= 0) return 389
    return 119
  }

  function compass(deg) {
    var names = ["N", "NE", "E", "SE", "S", "SW", "W", "NW"]
    var d = Number(deg)
    return isFinite(d) ? names[Math.round(((d % 360) + 360) % 360 / 45) % 8] : ""
  }

  function dayName(dateString, index) {
    if (index === 0) return "Today"
    if (index === 1) return "Tomorrow"
    var d = new Date(String(dateString) + "T12:00:00")
    return isNaN(d.getTime()) ? "" : Qt.formatDate(d, "dddd")
  }

  // --- location ---------------------------------------------------------------------

  function hasCoords(loc) {
    return !!loc && typeof loc === "object" && isFinite(Number(loc.latitude)) && isFinite(Number(loc.longitude))
      && loc.latitude !== null && loc.longitude !== null && Math.abs(Number(loc.latitude)) <= 90 && Math.abs(Number(loc.longitude)) <= 180
  }

  // The place to report for, or null while it still needs looking up.
  function target() {
    var loc = root.configured
    if (root.hasCoords(loc)) return { name: String(loc.name || ""), latitude: Number(loc.latitude), longitude: Number(loc.longitude), country: String(loc.country || ""), auto: false }
    var name = typeof loc === "string" ? loc.trim() : (loc && loc.name ? String(loc.name).trim() : "")
    if (name !== "") {
      if (root.geocodedName && root.geocodedName.query === name) {
        let g = root.geocodedName
        return { name: g.name, latitude: g.latitude, longitude: g.longitude, country: g.country, auto: false }
      }
      return null
    }
    if (root.detected) return { name: root.detected.name, latitude: root.detected.latitude, longitude: root.detected.longitude, country: root.detected.country, auto: true }
    return null
  }

  function refresh() {
    var loc = root.configured
    var name = typeof loc === "string" ? loc.trim() : (loc && !root.hasCoords(loc) && loc.name ? String(loc.name).trim() : "")
    var t = root.target()
    if (t) {
      root.fetch(t)
      return
    }
    root.loading = true
    if (name !== "") {
      root.searchPlaces(name, function(results) {
        if (results.length === 0) {
          root.loading = false
          root.error = "No place called " + name
          return
        }
        var r = results[0]
        root.geocodedName = { query: name, name: r.name, latitude: r.latitude, longitude: r.longitude, country: r.country }
        root.fetch(root.target())
      })
    } else {
      root.detectLocation(function() {
        var next = root.target()
        if (next) root.fetch(next)
        else {
          root.loading = false
          root.error = "Could not find your location"
        }
      })
    }
  }

  function relocate() {
    root.detected = null
    root.refresh()
  }

  // IP geolocation: ipinfo.io first, ipapi.co if that fails.
  function detectLocation(done) {
    Util.capture(["curl", "-fsS", "--max-time", "5", "-A", root.userAgent, "https://ipinfo.io/json"], function(out, code) {
      var place = null
      try {
        let d = JSON.parse(out)
        let parts = String(d.loc || "").split(",")
        if (parts.length === 2 && isFinite(Number(parts[0])) && isFinite(Number(parts[1])))
          place = { name: String(d.city || ""), latitude: Number(parts[0]), longitude: Number(parts[1]), country: String(d.country || "") }
      } catch (e) {
        place = null
      }
      if (place) {
        root.detected = place
        done()
        return
      }
      Util.capture(["curl", "-fsS", "--max-time", "5", "-A", root.userAgent, "https://ipapi.co/json/"], function(out2, code2) {
        try {
          let d2 = JSON.parse(out2)
          if (isFinite(Number(d2.latitude)) && isFinite(Number(d2.longitude)) && d2.latitude !== null)
            root.detected = { name: String(d2.city || ""), latitude: Number(d2.latitude), longitude: Number(d2.longitude), country: String(d2.country_code || d2.country || "") }
        } catch (e) {
          root.detected = null
        }
        done()
      })
    })
  }

  // Open-Meteo geocoding. done([{ name, description, latitude, longitude, country }]).
  function searchPlaces(text, done) {
    var q = String(text || "").trim()
    if (q.length < 2) {
      done([])
      return
    }
    var url = "https://geocoding-api.open-meteo.com/v1/search?name=" + encodeURIComponent(q) + "&count=8&language=en&format=json"
    Util.capture(["curl", "-fsS", "--max-time", "6", "-A", root.userAgent, url], function(out, code) {
      var list = []
      try {
        let results = JSON.parse(out).results
        let n = Array.isArray(results) ? Math.min(results.length, 8) : 0
        for (let i = 0; i < n; i++) {
          let r = results[i]
          if (!r || !r.name || !isFinite(Number(r.latitude)) || !isFinite(Number(r.longitude))) continue
          list.push({
            name: String(r.name),
            description: [r.admin1, r.country].filter(function(p) { return !!p }).join(", "),
            latitude: Number(r.latitude),
            longitude: Number(r.longitude),
            country: String(r.country_code || r.country || ""),
            timezone: String(r.timezone || "")
          })
        }
      } catch (e) {
        list = []
      }
      done(list)
    })
  }

  function setLocation(place) {
    if (!root.hasCoords(place)) return
    Config.set("weather.location", {
      name: String(place.name || ""),
      latitude: Math.round(Number(place.latitude) * 10000) / 10000,
      longitude: Math.round(Number(place.longitude) * 10000) / 10000,
      country: String(place.country || "")
    })
  }

  function clearLocation() {
    Config.unset("weather.location")
  }

  // --- fetch ------------------------------------------------------------------------

  function fetch(t) {
    root.loading = true
    var url = "https://api.open-meteo.com/v1/forecast?latitude=" + t.latitude + "&longitude=" + t.longitude
      + "&current=temperature_2m,apparent_temperature,relative_humidity_2m,wind_speed_10m,wind_direction_10m,weather_code,is_day"
      + "&daily=weather_code,temperature_2m_max,temperature_2m_min,sunrise,sunset,precipitation_probability_max"
      + "&timezone=auto&forecast_days=7"
      + (root.imperial ? "&temperature_unit=fahrenheit&wind_speed_unit=mph" : "")
    var asked = { imperial: root.imperial }
    Util.capture(["curl", "-fsS", "--max-time", "10", "-A", root.userAgent, url], function(out, code) {
      root.loading = false
      root.parse(out, code, t, asked)
    })
  }

  function parse(out, code, t, asked) {
    var data = null
    try {
      data = JSON.parse(out)
    } catch (e) {
      data = null
    }
    var cur = data ? data.current : null
    if (code !== 0 || !cur || cur.temperature_2m === undefined || cur.temperature_2m === null) {
      root.error = "Weather unavailable"
      retry.restart()
      return
    }
    // The units changed while this was in flight: ask again.
    if (asked.imperial !== root.imperial) {
      root.fetch(t)
      return
    }
    root.location = t.name
    root.latitude = t.latitude
    root.longitude = t.longitude
    root.autoLocated = t.auto
    root.country = t.country || root.country
    root.temp = Math.round(Number(cur.temperature_2m))
    root.feelsLike = Math.round(Number(cur.apparent_temperature))
    root.wmoCode = Number(cur.weather_code) || 0
    root.condition = root.conditionFor(root.wmoCode)
    root.code = root.codeFor(root.wmoCode)
    root.night = Number(cur.is_day) === 0
    root.windSpeed = Math.round(Number(cur.wind_speed_10m) || 0)
    root.wind = root.windSpeed + " " + root.windUnit + " " + root.compass(cur.wind_direction_10m)
    root.humidity = Math.round(Number(cur.relative_humidity_2m) || 0) + "%"

    var daily = data.daily || {}
    var times = Array.isArray(daily.time) ? daily.time : []
    var list = []
    for (let i = 0; i < Math.min(times.length, 7); i++) {
      let wmo = daily.weather_code ? Number(daily.weather_code[i]) : 0
      list.push({
        date: String(times[i]),
        dayName: root.dayName(times[i], i),
        max: Math.round(Number(daily.temperature_2m_max ? daily.temperature_2m_max[i] : 0)),
        min: Math.round(Number(daily.temperature_2m_min ? daily.temperature_2m_min[i] : 0)),
        wmoCode: wmo,
        code: root.codeFor(wmo),
        condition: root.conditionFor(wmo),
        rainChance: daily.precipitation_probability_max && daily.precipitation_probability_max[i] !== null
          ? Math.round(Number(daily.precipitation_probability_max[i])) : -1
      })
    }
    root.sunrise = daily.sunrise && daily.sunrise[0] ? new Date(String(daily.sunrise[0])) : null
    root.sunset = daily.sunset && daily.sunset[0] ? new Date(String(daily.sunset[0])) : null
    root.forecast = list
    root.error = ""
    root.ready = true
    root.updatedAt = new Date()
  }

  // --- report ---------------------------------------------------------------------

  function forecastText() {
    if (!root.ready) return root.error !== "" ? root.error : "Fetching the weather..."
    var u = "°" + root.unit
    var lines = [root.temp + u + "  " + root.condition + " (feels like " + root.feelsLike + u + ")",
      "Wind " + root.wind + ", humidity " + root.humidity]
    for (let i = 0; i < root.forecast.length; i++) {
      let d = root.forecast[i]
      lines.push(d.dayName + ": " + d.condition + ", " + d.max + "° / " + d.min + "°"
        + (d.rainChance > 0 ? ", " + d.rainChance + "% rain" : ""))
    }
    return lines.join("\n")
  }

  function notifyForecast() {
    if (!Util.has("notify-send")) return
    Util.run(["notify-send", "-a", "Weather", root.location !== "" ? root.location : "Weather", root.forecastText()])
  }

  // --- triggers -----------------------------------------------------------------------

  onConfiguredChanged: refreshSoon.restart()
  onImperialChanged: refreshSoon.restart()

  Timer {
    id: refreshSoon
    interval: 300
    onTriggered: root.refresh()
  }

  Timer {
    id: retry
    interval: 120000
    onTriggered: root.refresh()
  }

  Timer {
    interval: 1800000
    running: true
    repeat: true
    triggeredOnStart: true
    onTriggered: root.refresh()
  }

  // The IP location can change with the network (travel); look again every 6 hours.
  Timer {
    interval: 6 * 3600 * 1000
    running: root.autoLocated
    repeat: true
    onTriggered: root.relocate()
  }

  IpcHandler {
    target: "weather"

    function refresh(): void { root.refresh() }
    function status(): string {
      return JSON.stringify({ ready: root.ready, location: root.location, temp: root.temp, unit: root.unit,
        condition: root.condition, night: root.night, error: root.error })
    }
    function notify(): void { root.notifyForecast() }
    function location(name: string): string {
      var q = String(name || "").trim()
      if (q === "") return root.location
      root.searchPlaces(q, function(results) {
        if (results.length > 0) root.setLocation(results[0])
      })
      return "looking up " + q
    }
    function auto(): void {
      root.clearLocation()
      root.relocate()
    }
  }
}
