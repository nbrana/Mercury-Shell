// Pure helpers for DisplayPanel.qml, ported from omarchy/shell/plugins/panels/monitor/Model.js
// and adapted to niri's `niri msg -j outputs`: display parsing, the obvious resolutions and
// refresh rates, scale presets, names and specs, and the drag-to-arrange layout maths
// (dropDisplay snaps a dragged display against the side of another, placeDisplay puts it on
// one side of the rest). Rects are { name, x, y, w, h } in niri's logical pixels.
.pragma library

function isBuiltIn(name) {
  return /^(eDP|LVDS|DSI)-/.test(String(name || ""))
}

// niri reports a refresh rate in millihertz (120001); modes are named "2880x1800@120.001".
function rateText(milli) {
  var hz = Number(milli) / 1000
  return String(Math.round(hz * 1000) / 1000)
}

function modeName(mode) {
  return mode.width + "x" + mode.height + "@" + rateText(mode.refresh_rate)
}

// "Normal", "_90", "Flipped270" -> quarter turns counter-clockwise (0..3).
function quarterTurns(transform) {
  var m = /(\d+)/.exec(String(transform || ""))
  var deg = m ? Number(m[1]) : 0
  return Math.round(deg / 90) % 4
}

// niri's output map -> a list in a stable order (built-in first, then by position).
function parseOutputs(data) {
  var list = []
  if (!data || typeof data !== "object") return list
  for (var key in data) {
    var o = data[key]
    if (!o) continue
    var modes = Array.isArray(o.modes) ? o.modes : []
    var cur = typeof o.current_mode === "number" && o.current_mode >= 0 ? modes[o.current_mode] : null
    var logical = o.logical || null
    var physical = Array.isArray(o.physical_size) ? o.physical_size : [0, 0]
    var available = []
    for (var i = 0; i < modes.length; i++) available.push(modeName(modes[i]))
    list.push({
      name: String(o.name || key),
      make: String(o.make || ""),
      model: String(o.model || ""),
      serial: o.serial ? String(o.serial) : "",
      enabled: !!logical && !!cur,
      builtIn: isBuiltIn(o.name || key),
      width: cur ? cur.width : 0,
      height: cur ? cur.height : 0,
      refreshRate: cur ? cur.refresh_rate / 1000 : 0,
      mode: cur ? modeName(cur) : "",
      scale: logical ? Number(logical.scale) || 1 : 1,
      transform: logical ? quarterTurns(logical.transform) : 0,
      x: logical ? logical.x : 0,
      y: logical ? logical.y : 0,
      logicalWidth: logical ? logical.width : 0,
      logicalHeight: logical ? logical.height : 0,
      physicalWidth: Number(physical[0]) || 0,
      physicalHeight: Number(physical[1]) || 0,
      availableModes: available
    })
  }
  list.sort(function(a, b) {
    if (a.builtIn !== b.builtIn) return a.builtIn ? -1 : 1
    return a.x - b.x || a.y - b.y || a.name.localeCompare(b.name)
  })
  return list
}

function clampBrightness(value) {
  var n = Number(value)
  if (!isFinite(n)) return 1
  return Math.max(1, Math.min(100, Math.round(n)))
}

// ---- scale ----

var SCALE_PRESETS = ["1", "1.25", "1.5", "1.75", "2", "3"]

// The presets that leave a usable desktop (at least 960 logical pixels across).
function scaleOptions(width, height) {
  var w = Math.max(Number(width) || 0, Number(height) || 0)
  return SCALE_PRESETS.filter(function(s) { return w === 0 || w / Number(s) >= 960 })
}

function scaleIndex(options, scale) {
  var best = -1
  var bestDistance = 0.02
  for (var i = 0; i < options.length; i++) {
    var d = Math.abs(Number(options[i]) - Number(scale))
    if (d <= bestDistance) {
      best = i
      bestDistance = d
    }
  }
  return best
}

function scaleText(scale) {
  return String(Math.round(Number(scale) * 100) / 100)
}

// ---- resolution and refresh ----

// The obvious resolutions, smallest first: the native one, then smaller modes of the same
// shape down to 1080p, at most a handful. The current one always shows.
var RESOLUTION_LIMIT = 5
var RESOLUTION_MIN_HEIGHT = 1080

function resolutionOptions(availableModes, width, height) {
  if (!availableModes || !availableModes.length) return []
  var sizes = {}
  for (var i = 0; i < availableModes.length; i++) {
    var match = /^(\d+)x(\d+)@/.exec(String(availableModes[i]))
    if (!match) continue
    var w = Number(match[1])
    var h = Number(match[2])
    if (w > 0 && h > 0) sizes[w + "x" + h] = { w: w, h: h }
  }
  var all = Object.keys(sizes).map(function(key) { return sizes[key] })
  if (all.length === 0) return []
  all.sort(function(a, b) { return b.w * b.h - a.w * a.h || b.w - a.w })
  var native = all[0]
  var aspect = native.w / native.h
  var options = all.filter(function(size) {
    return size.h >= RESOLUTION_MIN_HEIGHT && Math.abs(size.w / size.h - aspect) < 0.01
  }).slice(0, RESOLUTION_LIMIT).map(function(size) { return size.w + "x" + size.h })
  var current = Number(width) + "x" + Number(height)
  if (sizes[current] && options.indexOf(current) < 0) {
    options.push(current)
    options.sort(function(a, b) { return sizes[b].w * sizes[b].h - sizes[a].w * sizes[a].h })
  }
  return options.reverse()
}

function resolutionLabel(resolution) {
  var match = /^(\d+)x(\d+)$/.exec(String(resolution))
  if (!match) return String(resolution)
  var w = Number(match[1])
  var h = Number(match[2])
  if (h >= 4320) return "8K"
  if (w >= 6000) return "6K"
  if (w >= 5120 && h >= 2880) return "5K"
  if (w >= 5120 && h >= 2160) return "5K2K"
  if (w >= 3840 && h >= 2160) return "4K"
  return h + "p"
}

// The fastest mode at a resolution, as a mode name ("2560x1440@143.912").
function bestModeFor(availableModes, resolution) {
  var prefix = String(resolution) + "@"
  var best = ""
  var bestRate = -1
  for (var i = 0; availableModes && i < availableModes.length; i++) {
    var mode = String(availableModes[i])
    if (mode.indexOf(prefix) !== 0) continue
    var rate = parseFloat(mode.slice(prefix.length))
    if (rate > bestRate) {
      best = mode
      bestRate = rate
    }
  }
  return best || String(resolution)
}

// The refresh rates at the current resolution, slowest first, one per whole rate, from 60 Hz
// up; offered only when one of them beats 60 Hz.
var REFRESH_MIN = 59.5

function refreshOptions(availableModes, width, height) {
  if (!availableModes || !availableModes.length) return []
  var prefix = Number(width) + "x" + Number(height) + "@"
  var rates = {}
  for (var i = 0; i < availableModes.length; i++) {
    var mode = String(availableModes[i])
    if (mode.indexOf(prefix) !== 0) continue
    var rate = parseFloat(mode.slice(prefix.length))
    if (!(rate >= REFRESH_MIN)) continue
    var whole = Math.round(rate)
    if (!rates[whole] || rate > rates[whole]) rates[whole] = rate
  }
  var wholes = Object.keys(rates).map(Number).sort(function(a, b) { return a - b })
  if (wholes.length < 2 || wholes[wholes.length - 1] <= 60) return []
  return wholes.map(function(whole) {
    return { label: String(whole), mode: prefix + String(Math.round(rates[whole] * 1000) / 1000) }
  })
}

// ---- names ----

// The built-in panel by what it is (laptops report a panel code as the model), any other
// by its model, else its make, else its connector.
function displayTitle(display) {
  if (!display) return "Display"
  if (display.builtIn) return "Built-in Display"
  var model = String(display.model || "").trim()
  if (model && !/^(0x)?[0-9a-f]+$/i.test(model)) return model
  return String(display.make || "").trim() || display.name
}

function pixelDensity(width, height, physicalWidth, physicalHeight) {
  if (!(width > 0 && height > 0 && physicalWidth > 0 && physicalHeight > 0)) return 0
  var across = width / (physicalWidth / 25.4)
  var down = height / (physicalHeight / 25.4)
  if (Math.abs(across - down) / Math.max(across, down) > 0.1) return 0
  var ppi = Math.round((across + down) / 2)
  return ppi >= 50 && ppi <= 600 ? ppi : 0
}

// "2880×1800 · 120 Hz · 291 ppi"
function displaySpecs(display) {
  if (!display) return ""
  var parts = []
  if (display.width > 0 && display.height > 0) parts.push(display.width + "×" + display.height)
  var refresh = Math.round(Number(display.refreshRate))
  if (refresh > 0) parts.push(refresh + " Hz")
  var ppi = pixelDensity(display.width, display.height, display.physicalWidth, display.physicalHeight)
  if (ppi > 0) parts.push(ppi + " ppi")
  return parts.join(" · ")
}

var ROTATIONS = [
  { value: "0", label: "0°" },
  { value: "90", label: "90°" },
  { value: "180", label: "180°" },
  { value: "270", label: "270°" }
]

// ---- layout ----

function logicalRect(display) {
  return {
    name: String(display.name),
    x: Number(display.x) || 0,
    y: Number(display.y) || 0,
    w: Math.max(1, Number(display.logicalWidth) || 1),
    h: Math.max(1, Number(display.logicalHeight) || 1)
  }
}

function copyRects(rects) {
  var list = []
  for (var i = 0; rects && i < rects.length; i++)
    list.push({ name: rects[i].name, x: rects[i].x, y: rects[i].y, w: rects[i].w, h: rects[i].h })
  return list
}

function overlaps(a, b) {
  return a.x < b.x + b.w && b.x < a.x + a.w && a.y < b.y + b.h && b.y < a.y + a.h
}

function layoutBounds(rects) {
  var bounds = { x: Infinity, y: Infinity, right: -Infinity, bottom: -Infinity }
  for (var i = 0; i < rects.length; i++) {
    bounds.x = Math.min(bounds.x, rects[i].x)
    bounds.y = Math.min(bounds.y, rects[i].y)
    bounds.right = Math.max(bounds.right, rects[i].x + rects[i].w)
    bounds.bottom = Math.max(bounds.bottom, rects[i].y + rects[i].h)
  }
  if (rects.length === 0) bounds = { x: 0, y: 0, right: 1, bottom: 1 }
  bounds.w = Math.max(1, bounds.right - bounds.x)
  bounds.h = Math.max(1, bounds.bottom - bounds.y)
  return bounds
}

function normalizeLayout(rects) {
  var bounds = layoutBounds(rects)
  return rects.map(function(rect) {
    return { name: rect.name, x: rect.x - bounds.x, y: rect.y - bounds.y, w: rect.w, h: rect.h }
  })
}

// Along an edge shared with another display: keep at least a pixel of it shared, and take
// the other's start, centre or end when within `snap`.
function alignAlong(pos, size, start, length, snap) {
  var aligned = Math.round(Math.max(start - size + 1, Math.min(start + length - 1, pos)))
  var targets = [start, start + (length - size) / 2, start + length - size]
  var best = aligned
  var bestDistance = snap
  for (var i = 0; i < targets.length; i++) {
    var distance = Math.abs(aligned - targets[i])
    if (distance <= bestDistance) {
      best = Math.round(targets[i])
      bestDistance = distance
    }
  }
  return best
}

// Where a display dropped with its corner at (x, y) lands: against a side of one of the
// others, at the spot nearest the drop that overlaps nothing. The whole layout, normalised,
// or null when nothing fits.
function dropDisplay(rects, name, x, y, snap) {
  var all = copyRects(rects)
  var moving = null
  var others = []
  for (var i = 0; i < all.length; i++) {
    if (all[i].name === name) moving = all[i]
    else others.push(all[i])
  }
  if (!moving || others.length === 0) return null
  var best = null
  var bestDistance = Infinity
  for (var j = 0; j < others.length; j++) {
    var other = others[j]
    var alongY = alignAlong(y, moving.h, other.y, other.h, snap)
    var alongX = alignAlong(x, moving.w, other.x, other.w, snap)
    var candidates = [
      { x: other.x - moving.w, y: alongY },
      { x: other.x + other.w, y: alongY },
      { x: alongX, y: other.y - moving.h },
      { x: alongX, y: other.y + other.h }
    ]
    for (var c = 0; c < candidates.length; c++) {
      var placed = { name: name, x: candidates[c].x, y: candidates[c].y, w: moving.w, h: moving.h }
      var clash = false
      for (var k = 0; k < others.length; k++) if (overlaps(placed, others[k])) clash = true
      if (clash) continue
      var distance = Math.hypot(placed.x - x, placed.y - y)
      if (distance < bestDistance) {
        best = placed
        bestDistance = distance
      }
    }
  }
  if (!best) return null
  return normalizeLayout(all.map(function(rect) { return rect.name === name ? best : rect }))
}

// A display moved to one side of all the others ("left", "right", "above", "below"),
// centred along it.
function placeDisplay(rects, name, side) {
  var all = copyRects(rects)
  var moving = null
  for (var i = 0; i < all.length; i++) if (all[i].name === name) moving = all[i]
  var others = all.filter(function(rect) { return rect.name !== name })
  if (!moving || others.length === 0) return null
  var bounds = layoutBounds(others)
  var centerX = Math.round(bounds.x + (bounds.w - moving.w) / 2)
  var centerY = Math.round(bounds.y + (bounds.h - moving.h) / 2)
  var point = side === "left" ? { x: bounds.x - moving.w, y: centerY }
    : side === "right" ? { x: bounds.right, y: centerY }
    : side === "above" ? { x: centerX, y: bounds.y - moving.h }
    : { x: centerX, y: bounds.bottom }
  return dropDisplay(all, name, point.x, point.y, Infinity)
}

function sameLayout(a, b) {
  if (!a || !b || a.length !== b.length) return false
  for (var i = 0; i < a.length; i++) {
    var match = null
    for (var j = 0; j < b.length; j++) if (b[j].name === a[i].name) match = b[j]
    if (!match || match.x !== a[i].x || match.y !== a[i].y) return false
  }
  return true
}

// Shifts a normalised layout back so the displays that did not move keep their place (niri
// takes negative positions), so a move only rewrites the display that moved.
function anchorLayout(rects, current, movedName) {
  if (!rects) return rects
  var dx = 0
  var dy = 0
  for (var i = 0; i < rects.length; i++) {
    if (rects[i].name === movedName) continue
    for (var j = 0; current && j < current.length; j++) {
      if (current[j].name !== rects[i].name) continue
      dx = current[j].x - rects[i].x
      dy = current[j].y - rects[i].y
      i = rects.length
      break
    }
  }
  return rects.map(function(r) { return { name: r.name, x: r.x + dx, y: r.y + dy, w: r.w, h: r.h } })
}

// mercury-display-apply layout arguments: only the displays that moved.
function layoutArgs(rects, current) {
  var args = []
  for (var i = 0; i < rects.length; i++) {
    var was = null
    for (var j = 0; current && j < current.length; j++) if (current[j].name === rects[i].name) was = current[j]
    if (was && was.x === rects[i].x && was.y === rects[i].y) continue
    args.push(rects[i].name + "=" + rects[i].x + "," + rects[i].y)
  }
  return args
}
