pragma Singleton
pragma ComponentBehavior: Bound

// World clock state for the Elsewhen panel (port of Omarchy's elsewhen model, scoped to the
// city list, times, weather, people and the timezone change; the globe is not ported).
// Qt's JavaScript engine has no Intl, so zone offsets come from the tz database through one
// `zdump` run (ElsewhenZones.js), repeated when the cities change and every hour (which also
// picks up a new system timezone). Until it answers, times read "--:--".
//
// Settings (Config): elsewhen.cities is a list of { label, zone, latitude, longitude,
//   people: [string] }. The default is three cities. elsewhen.hour24 (bool) overrides the
//   locale's clock format.
// State: cities, rows (one per city: label, zone, latitude, longitude, time, day, offset,
//   temp, code, night, people, isLocal, hasWeather, hourNow (fraction of the city's local
//   hour), daylight (24 booleans for the city's local day, one per hour)), localZone,
//   localLabel, catalogue (bundled city list), sun (subsolar point, for the globe),
//   weatherReady, weatherLoading, now (ms, ticks on the minute through WallClock).
// Actions: addCity(place), removeCity(index), setPeople(index, text), makeLocal(index),
//   search(text, limit) -> [place], refreshWeather().
// IPC target `elsewhen`: status, refresh, add <label>|<zone>, remove <index>.
import QtQuick
import Quickshell
import Quickshell.Io
import qs.Commons
import qs.Services
import "../Bar/panels/ElsewhenGlobe.js" as Globe
import "ElsewhenZones.js" as Zones

Singleton {
  id: root

  // The machine's zone, from the /etc/localtime link (set with the zone table).
  property string localZone: "UTC"
  // ElsewhenZones.parseZdump output for the local zone and every city's zone.
  property var zoneTable: ({})
  property int zoneRun: 0
  readonly property bool localHour24: {
    var setting = Config.get("elsewhen.hour24", null)
    if (typeof setting === "boolean") return setting
    // The locale's short time format has an AM/PM field ("h:mm AP") when it is a 12-hour one.
    return !/a/i.test(Qt.locale().timeFormat(Locale.ShortFormat))
  }

  // One zdump over last year to two years ahead: every DST change in that range is exact.
  function refreshZones() {
    var zones = []
    for (let i = 0; i < root.cities.length; i++) {
      if (zones.indexOf(root.cities[i].zone) === -1) zones.push(root.cities[i].zone)
    }
    var run = ++root.zoneRun
    Util.capture(["sh", "-c",
      'z=$(readlink /etc/localtime 2>/dev/null) || z=""; z=${z#*zoneinfo/}; z=${z:-UTC}; ' +
      'echo "local $z"; y=$(date +%Y); zdump -v -c "$((y - 1)),$((y + 2))" "$z" "$@" 2>/dev/null; true',
      "sh"].concat(zones), function(out) {
      if (run !== root.zoneRun) return
      var first = String(out).split("\n")[0]
      if (first.indexOf("local ") === 0) root.localZone = first.slice(6).trim() || "UTC"
      root.zoneTable = Zones.parseZdump(out)
    })
  }

  onCitiesChanged: root.refreshZones()
  // Hourly: a changed system timezone, and a range that slides with the year.
  onNowChanged: if (new Date(root.now).getMinutes() === 0) root.refreshZones()
  Component.onCompleted: root.refreshZones()

  readonly property var defaultCities: [
    { label: "Los Angeles", zone: "America/Los_Angeles", latitude: 34.05, longitude: -118.24, people: [] },
    { label: "Paris", zone: "Europe/Paris", latitude: 48.85, longitude: 2.35, people: [] },
    { label: "Tokyo", zone: "Asia/Tokyo", latitude: 35.68, longitude: 139.69, people: [] }
  ]

  readonly property var cities: {
    var raw = Config.get("elsewhen.cities", null)
    if (!Array.isArray(raw)) return root.defaultCities
    var out = []
    for (let i = 0; i < raw.length; i++) {
      let c = raw[i]
      if (!c || typeof c !== "object" || !c.zone || !c.label) continue
      out.push({
        label: String(c.label),
        zone: String(c.zone),
        latitude: Number(c.latitude) || 0,
        longitude: Number(c.longitude) || 0,
        people: Array.isArray(c.people) ? c.people.map(function(p) { return String(p) }) : []
      })
    }
    return out
  }

  // Ticks on the minute, with the bar clock, and re-reads the time after resume.
  readonly property real now: minuteClock.date.getTime()
  WallClock {
    id: minuteClock
  }

  // Bundled catalogue of cities: rows of [name, zone, latitude, longitude, tier].
  property var catalogue: []
  FileView {
    path: Quickshell.shellDir + "/Bar/panels/ElsewhenCities.json"
    printErrors: false
    onLoaded: {
      try {
        let data = JSON.parse(text())
        root.catalogue = Array.isArray(data) ? data.map(function(r) {
          return { label: String(r[0]), zone: String(r[1]), latitude: Number(r[2]), longitude: Number(r[3]) }
        }) : []
      } catch (e) {
        root.catalogue = []
      }
    }
  }

  // Returns the offset from UTC of `zone` at `ms`, in minutes.
  function offsetMinutes(ms, zone) {
    var offset = Zones.offsetAt(root.zoneTable, zone, ms)
    return offset === null ? 0 : offset
  }

  // The wall clock in `zone` at `ms`: { year, month, day, hour, minute, second, weekday },
  // or null while the zone table has not loaded or does not know the zone.
  function partsIn(ms, zone) {
    return Zones.partsAt(root.zoneTable, zone, ms)
  }

  // Signed hour label relative to the machine's own time ("Same time", "+9h", "-5:30h").
  function offsetLabel(delta) {
    if (delta === 0) return "Same time"
    var sign = delta > 0 ? "+" : "-"
    var mins = Math.abs(delta)
    var h = Math.floor(mins / 60)
    var m = mins % 60
    return sign + h + (m ? ":" + (m < 10 ? "0" : "") + m : "") + "h"
  }

  function formatClock(parts) {
    var h = parts.hour % 24
    var mm = (parts.minute < 10 ? "0" : "") + parts.minute
    if (root.localHour24) return (h < 10 ? "0" : "") + h + ":" + mm
    var h12 = h % 12 === 0 ? 12 : h % 12
    return h12 + ":" + mm + (h < 12 ? " AM" : " PM")
  }

  // "Today", "Tomorrow" or "Yesterday" relative to the machine's date, else a weekday.
  function dayLabel(ms, zone) {
    var here = root.partsIn(ms, root.localZone)
    var there = root.partsIn(ms, zone)
    if (!here || !there) return ""
    var a = Date.UTC(here.year, here.month - 1, here.day)
    var b = Date.UTC(there.year, there.month - 1, there.day)
    var days = Math.round((b - a) / 86400000)
    if (days === 0) return "Today"
    if (days === 1) return "Tomorrow"
    if (days === -1) return "Yesterday"
    return ["Sunday", "Monday", "Tuesday", "Wednesday", "Thursday", "Friday", "Saturday"][there.weekday]
  }

  function weatherFor(city) {
    var key = root.cityKey(city)
    return root.weather[key] || null
  }

  function cityKey(city) {
    return city.label + "|" + city.zone
  }

  property var weather: ({})
  property bool weatherLoading: false
  property bool weatherReady: false
  readonly property string userAgent: "mercury-shell (Quickshell)"

  // One batched Open-Meteo call for every city (its multi-location form).
  function refreshWeather() {
    var list = root.cities
    if (list.length === 0 || root.weatherLoading) return
    root.weatherLoading = true
    var lats = list.map(function(c) { return c.latitude }).join(",")
    var lons = list.map(function(c) { return c.longitude }).join(",")
    var url = "https://api.open-meteo.com/v1/forecast?latitude=" + lats + "&longitude=" + lons
      + "&current=temperature_2m,weather_code,is_day&timezone=auto"
      + (Weather.imperial ? "&temperature_unit=fahrenheit" : "")
    var asked = list.map(root.cityKey)
    Util.capture(["curl", "-fsS", "--max-time", "10", "-A", root.userAgent, url], function(out, code) {
      root.weatherLoading = false
      if (code !== 0) return
      var data = null
      try { data = JSON.parse(out) } catch (e) { return }
      var results = Array.isArray(data) ? data : [data]
      var next = {}
      for (let i = 0; i < asked.length && i < results.length; i++) {
        let cur = results[i] && results[i].current
        if (!cur) continue
        next[asked[i]] = {
          temp: Math.round(Number(cur.temperature_2m)),
          code: Weather.codeFor(Number(cur.weather_code)),
          night: Number(cur.is_day) !== 1
        }
      }
      root.weather = next
      root.weatherReady = true
    })
  }

  // Where the sun is overhead now (the globe's terminator and sun marker).
  readonly property var sun: Globe.subsolarPoint(root.now)

  // Daylight for each hour of the city's local day at `ms` (24 booleans). `offMin` is the
  // zone's offset from UTC in minutes; the civil midnight is found from the wall-clock parts.
  function dayProfile(ms, city, offMin) {
    var parts = root.partsIn(ms, city.zone)
    if (!parts) return []
    var midnight = Date.UTC(parts.year, parts.month - 1, parts.day) - offMin * 60000
    return Globe.daylightHours(midnight, city.latitude, city.longitude)
  }

  // Rows for the panel. Re-evaluated when `now` ticks or the settings change.
  readonly property var rows: {
    var ms = root.now
    var list = root.cities
    var localParts = root.partsIn(ms, root.localZone)
    var localOff = root.offsetMinutes(ms, root.localZone)
    var out = []
    for (let i = 0; i < list.length; i++) {
      let c = list[i]
      let parts = root.partsIn(ms, c.zone)
      let off = root.offsetMinutes(ms, c.zone)
      let w = root.weather[root.cityKey(c)] || null
      out.push({
        index: i,
        label: c.label,
        zone: c.zone,
        latitude: c.latitude,
        longitude: c.longitude,
        hourNow: parts ? (parts.hour % 24) + parts.minute / 60 : 0,
        daylight: root.dayProfile(ms, c, off),
        time: parts ? root.formatClock(parts) : "--:--",
        day: root.dayLabel(ms, c.zone),
        offset: root.offsetLabel(off - localOff),
        isLocal: c.zone === root.localZone,
        temp: w ? w.temp : null,
        code: w ? w.code : 113,
        night: w ? w.night : (parts ? parts.hour < 6 || parts.hour >= 18 : false),
        people: c.people,
        hasWeather: !!w
      })
    }
    return out
  }

  readonly property string localLabel: {
    for (let i = 0; i < root.cities.length; i++) {
      if (root.cities[i].zone === root.localZone) return root.cities[i].label
    }
    return root.localZone.split("/").pop().replace(/_/g, " ")
  }

  function writeCities(list) {
    Config.set("elsewhen.cities", list)
    Qt.callLater(root.refreshWeather)
  }

  function addCity(place) {
    if (!place || !place.zone || !place.label) return false
    var list = root.cities.slice()
    for (let i = 0; i < list.length; i++) {
      if (list[i].zone === place.zone && list[i].label === place.label) return false
    }
    list.push({
      label: String(place.label),
      zone: String(place.zone),
      latitude: Number(place.latitude) || 0,
      longitude: Number(place.longitude) || 0,
      people: []
    })
    root.writeCities(list)
    return true
  }

  function removeCity(index) {
    var list = root.cities.slice()
    if (index < 0 || index >= list.length) return
    list.splice(index, 1)
    root.writeCities(list)
  }

  // "Emir, Sam" becomes a people list; an empty text clears it.
  function setPeople(index, text) {
    var list = root.cities.slice()
    if (index < 0 || index >= list.length) return
    var names = String(text || "").split(",").map(function(s) { return s.trim() }).filter(function(s) { return s !== "" })
    list[index] = Object.assign({}, list[index], { people: names.slice(0, 12) })
    root.writeCities(list)
  }

  // Sets this machine's timezone to city `index`. The change needs root, so it runs in a
  // terminal that waits for Enter (a sudo prompt lands there), never sudo directly.
  function makeLocal(index) {
    var c = root.cities[index]
    if (!c || c.zone === root.localZone) return
    if (!Util.has("xdg-terminal-exec")) return
    Util.run(["xdg-terminal-exec", "--title=Set time zone", "-e", "bash", "-c",
      'sudo timedatectl set-timezone "$1"; echo; read -r -p "Press Enter to close " _', "bash", c.zone])
  }

  // Catalogue matches for `text`: name or zone contains it; names that start with it first.
  function search(text, limit) {
    var q = String(text || "").trim().toLowerCase()
    if (q === "") return []
    var starts = []
    var inside = []
    for (let i = 0; i < root.catalogue.length; i++) {
      let p = root.catalogue[i]
      let name = p.label.toLowerCase()
      if (name.indexOf(q) === 0) starts.push(p)
      else if (name.indexOf(q) > 0 || p.zone.toLowerCase().indexOf(q) >= 0) inside.push(p)
    }
    return starts.concat(inside).slice(0, limit || 8)
  }

  Timer {
    interval: 20 * 60 * 1000
    running: root.cities.length > 0
    repeat: true
    triggeredOnStart: true
    onTriggered: root.refreshWeather()
  }

  IpcHandler {
    target: "elsewhen"

    function status(): string {
      return JSON.stringify(root.rows.map(function(r) { return { label: r.label, time: r.time, day: r.day, offset: r.offset } }))
    }
    function refresh(): void { root.refreshWeather() }
    function remove(index: int): void { root.removeCity(index) }
    function add(spec: string): void {
      var parts = String(spec || "").split("|")
      if (parts.length < 2) return
      var hit = root.search(parts[0], 1)[0]
      root.addCity({ label: parts[0], zone: parts[1].trim(), latitude: hit ? hit.latitude : 0, longitude: hit ? hit.longitude : 0 })
    }
  }
}
