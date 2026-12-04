.pragma library

// Time zone maths for Services/Elsewhen.qml. Qt's JavaScript engine has no Intl (and
// toLocaleString ignores timeZone), so offsets come from the system tz database instead:
// `zdump -v -c FROM,TO zone...` (tzdata) prints, for each zone, the UTC instants on both
// sides of every offset change in that range, plus edge lines far in the past and future.
//   parseZdump(text) -> { zone: { changes: [[utcMs, offsetMinutes], ...] (ascending),
//                                 tail: offsetMinutes or null } }
//                       tail is the offset on the far-future edge line: the only offset a
//                       zone without changes in the range (Asia/Tokyo) has.
//   offsetAt(table, zone, ms) -> minutes east of UTC at `ms`, or null for a zone not in table
//   partsAt(table, zone, ms)  -> { year, month (1-12), day, hour, minute, second,
//                                  weekday (0 = Sunday) } of the wall clock there, or null

var MONTHS = { Jan: 0, Feb: 1, Mar: 2, Apr: 3, May: 4, Jun: 5, Jul: 6, Aug: 7, Sep: 8, Oct: 9, Nov: 10, Dec: 11 }

// "America/New_York  Sun Mar  8 07:00:00 2026 UT = Sun Mar  8 03:00:00 2026 EDT isdst=1 gmtoff=-14400"
var LINE = /^(\S+)\s+\w{3} (\w{3})\s+(\d+) (\d+):(\d+):(\d+) (-?\d+) UT = .* gmtoff=(-?\d+)\s*$/

function parseZdump(text) {
  var out = {}
  var lines = String(text || "").split("\n")
  for (let i = 0; i < lines.length; i++) {
    let m = LINE.exec(lines[i])
    if (!m || MONTHS[m[2]] === undefined) continue
    let zone = m[1]
    let year = Number(m[7])
    let offset = Math.round(Number(m[8]) / 60)
    let entry = out[zone] || (out[zone] = { changes: [], tail: null })
    // Edge lines sit billions of years out; only the future one is worth keeping.
    if (year > 9999) {
      entry.tail = offset
      continue
    }
    if (year < 1000) continue
    let ms = Date.UTC(year, MONTHS[m[2]], Number(m[3]), Number(m[4]), Number(m[5]), Number(m[6]))
    entry.changes.push([ms, offset])
  }
  for (let zone in out) out[zone].changes.sort(function (a, b) { return a[0] - b[0] })
  return out
}

function offsetAt(table, zone, ms) {
  var entry = table ? table[zone] : undefined
  if (!entry) return null
  var list = entry.changes
  if (list.length === 0) return entry.tail
  // Before the first listed change: that line is one second before it, at the old offset.
  var offset = list[0][1]
  for (let i = 0; i < list.length && list[i][0] <= ms; i++) offset = list[i][1]
  return offset
}

function partsAt(table, zone, ms) {
  var offset = offsetAt(table, zone, ms)
  if (offset === null) return null
  var d = new Date(ms + offset * 60000)
  return {
    year: d.getUTCFullYear(),
    month: d.getUTCMonth() + 1,
    day: d.getUTCDate(),
    hour: d.getUTCHours(),
    minute: d.getUTCMinutes(),
    second: d.getUTCSeconds(),
    weekday: d.getUTCDay()
  }
}
