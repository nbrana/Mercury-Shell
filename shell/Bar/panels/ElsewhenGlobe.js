.pragma library

// Orthographic globe and solar maths for the Elsewhen panel (the globe and day strip).
// A trimmed port of omarchy/shell/plugins/panels/elsewhen/GlobeModel.js: projection, the
// subsolar point, daylight tests and clipping of coastline rings to the visible disc.

var DEG = Math.PI / 180
var AXIAL_TILT = 23.44

// Orthographic projection onto a disc of radius r, seen from (viewLat, spin).
// Returns screen-space x and y relative to the disc centre (y grows downwards).
function project(lat, lon, spin, viewLat, r) {
  var phi = lat * DEG
  var lam = (lon - spin) * DEG
  var p0 = viewLat * DEG
  var cosc = Math.sin(p0) * Math.sin(phi) + Math.cos(p0) * Math.cos(phi) * Math.cos(lam)
  return {
    x: r * Math.cos(phi) * Math.sin(lam),
    y: -r * (Math.cos(p0) * Math.sin(phi) - Math.sin(p0) * Math.cos(phi) * Math.cos(lam)),
    visible: cosc > 0
  }
}

// Inverse of project for a screen point (relative to the centre, y down). Returns null
// outside the disc, else { lat, lon }.
function unproject(x, y, spin, viewLat, r) {
  var u = x / r
  var v = -y / r
  var rho = Math.sqrt(u * u + v * v)
  if (rho > 1) return null
  if (rho === 0) return { lat: viewLat, lon: spin }
  var c = Math.asin(rho)
  var p0 = viewLat * DEG
  var lat = Math.asin(Math.cos(c) * Math.sin(p0) + v * Math.sin(c) * Math.cos(p0) / rho)
  var lon = spin + Math.atan2(u * Math.sin(c), rho * Math.cos(p0) * Math.cos(c) - v * Math.sin(p0) * Math.sin(c)) / DEG
  return { lat: lat / DEG, lon: ((lon + 540) % 360) - 180 }
}

// The point with the sun directly overhead (good to a fraction of a degree).
function subsolarPoint(ms) {
  var d = new Date(ms)
  var jd = ms / 86400000 + 2440587.5
  var n = jd - 2451545.0
  var L = (280.460 + 0.9856474 * n) % 360
  var g = ((357.528 + 0.9856003 * n) % 360) * DEG
  var lambda = (L + 1.915 * Math.sin(g) + 0.020 * Math.sin(2 * g)) * DEG
  var eps = (AXIAL_TILT - 0.0000004 * n) * DEG
  var decl = Math.asin(Math.sin(eps) * Math.sin(lambda)) / DEG
  var alpha = Math.atan2(Math.cos(eps) * Math.sin(lambda), Math.cos(lambda)) / DEG
  var eot = (L - alpha + 540) % 360 - 180
  var utcHours = d.getUTCHours() + d.getUTCMinutes() / 60 + d.getUTCSeconds() / 3600
  var lon = -15 * (utcHours - 12) - eot
  lon = ((lon + 540) % 360) - 180
  return { lat: decl, lon: lon }
}

// Degrees above the horizon, negative below it.
function solarElevation(lat, lon, sub) {
  var cosz = Math.sin(lat * DEG) * Math.sin(sub.lat * DEG)
           + Math.cos(lat * DEG) * Math.cos(sub.lat * DEG) * Math.cos((lon - sub.lon) * DEG)
  return Math.asin(Math.max(-1, Math.min(1, cosz))) / DEG
}

// -0.833 allows for refraction and the sun's disc, as sunrise tables do.
function isDaylight(lat, lon, sub) {
  return solarElevation(lat, lon, sub) > -0.833
}

// Where a [lat, lon] segment crosses the horizon, by bisection.
function limbCrossing(a, b, spin, viewLat, r) {
  if (Math.abs(b[1] - a[1]) > 180) return null
  var lo = 0, hi = 1
  for (var i = 0; i < 8; i++) {
    var m = (lo + hi) / 2
    var p = project(a[0] + (b[0] - a[0]) * m, a[1] + (b[1] - a[1]) * m, spin, viewLat, r)
    if (p.visible) lo = m; else hi = m
  }
  return project(a[0] + (b[0] - a[0]) * lo, a[1] + (b[1] - a[1]) * lo, spin, viewLat, r)
}

// A flat [lon, lat, lon, lat, ...] ring clipped to the visible hemisphere as one polygon
// that follows the limb. Returns [{x, y}] relative to the disc centre.
function clipRingToDisc(ring, spin, viewLat, r) {
  var pts = []
  for (var k = 0; k < ring.length; k += 2) pts.push([ring[k + 1], ring[k]])
  var out = []
  for (var i = 0; i < pts.length; i++) {
    var A = pts[i], B = pts[(i + 1) % pts.length]
    var pa = project(A[0], A[1], spin, viewLat, r)
    var pb = project(B[0], B[1], spin, viewLat, r)
    if (pa.visible && pb.visible) out.push({ p: pb, limb: false })
    else if (pa.visible) {
      var ex = limbCrossing(A, B, spin, viewLat, r)
      if (ex) out.push({ p: ex, limb: true })
    } else if (pb.visible) {
      var en = limbCrossing(B, A, spin, viewLat, r)
      if (en) out.push({ p: en, limb: true })
      out.push({ p: pb, limb: false })
    }
  }
  if (out.length < 3) return []

  // Where the polygon leaves and re-enters the limb, walk the rim so the fill closes.
  var res = []
  for (var j = 0; j < out.length; j++) {
    res.push({ x: out[j].p.x, y: out[j].p.y })
    var nx = out[(j + 1) % out.length]
    if (!out[j].limb || !nx.limb) continue
    var a0 = Math.atan2(out[j].p.y, out[j].p.x)
    var a1 = Math.atan2(nx.p.y, nx.p.x)
    var d = a1 - a0
    while (d > Math.PI) d -= 2 * Math.PI
    while (d < -Math.PI) d += 2 * Math.PI
    var steps = Math.max(1, Math.round(Math.abs(d) / 0.15))
    for (var t = 1; t < steps; t++) {
      var a = a0 + d * t / steps
      res.push({ x: r * Math.cos(a), y: r * Math.sin(a) })
    }
  }
  return res
}

// Signed degrees in (-180, 180] to turn from one longitude to another.
function shortestTurn(from, to) {
  var d = ((to - from) % 360 + 360) % 360
  return d > 180 ? d - 360 : d
}

// Hours (0-23) of the zone's local day that have daylight at (lat, lon), for the civil
// day that contains `ms`. `midnightMs` is the UTC time of that local midnight; each hour is
// sampled at its middle.
function daylightHours(midnightMs, lat, lon) {
  var out = []
  for (var h = 0; h < 24; h++) {
    var t = midnightMs + (h + 0.5) * 3600000
    out.push(isDaylight(lat, lon, subsolarPoint(t)))
  }
  return out
}
