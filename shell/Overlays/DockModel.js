// The dock's state that needs no Quickshell (Overlays/Dock.qml), ported from
// omarchy/shell/plugins/dock/DockModel.js with niri's window list in place of Hyprland's.
// Windows here are { key, hasEntry, workspaceId, minimized, focused, id }.

var POSITIONS = ["top", "bottom", "left", "right"]
var VISIBILITIES = ["always", "first-app", "hidden", "off"]
// Minimising moves a window to this named niri workspace; the dock brings it back.
var MINIMIZED_WORKSPACE = "minimized"

function normalizePosition(value) {
  var p = String(value || "").trim().toLowerCase()
  return POSITIONS.indexOf(p) >= 0 ? p : "bottom"
}

function normalizeVisibility(value) {
  var v = String(value || "").trim().toLowerCase()
  return VISIBILITIES.indexOf(v) >= 0 ? v : "always"
}

function isVertical(position) {
  var p = normalizePosition(position)
  return p === "left" || p === "right"
}

// The screen edge a point is nearest to, never the excluded one (the bar's).
function nearestEdge(x, y, width, height, excluded) {
  var distances = { left: x, right: width - x, top: y, bottom: height - y }
  var best = ""
  for (var i = 0; i < POSITIONS.length; i++) {
    var edge = POSITIONS[i]
    if (edge === excluded) continue
    if (!best || distances[edge] < distances[best]) best = edge
  }
  return best
}

function normalizeId(value) {
  var id = String(value || "").trim()
  if (id.slice(-8) === ".desktop") id = id.slice(0, -8)
  return id
}

function pinnedIds(source) {
  var ids = []
  var list = Array.isArray(source) ? source : []
  for (var i = 0; i < list.length; i++) {
    var id = normalizeId(list[i])
    if (id && ids.indexOf(id) === -1) ids.push(id)
  }
  return ids
}

// App windows on ordinary workspaces belong in the dock; a minimised one always does,
// since the dock is the only way back to it.
function isDockWindow(window) {
  if (!window || !window.key) return false
  if (window.minimized === true) return true
  return window.hasEntry === true && window.workspaceId !== null && window.workspaceId !== undefined
}

// Pinned apps first, in pin order; then running apps in the order their first window
// appears.
function buildItems(pinned, windows) {
  var items = []
  var byKey = {}
  function itemFor(key, isPinned) {
    if (!byKey[key]) {
      byKey[key] = { key: key, pinned: isPinned, windows: [] }
      items.push(byKey[key])
    }
    return byKey[key]
  }
  for (var i = 0; i < (pinned || []).length; i++) {
    if (pinned[i]) itemFor(pinned[i], true)
  }
  for (var j = 0; j < (windows || []).length; j++) {
    if (isDockWindow(windows[j])) itemFor(windows[j].key, false).windows.push(windows[j])
  }
  return items
}

// The session order: an app keeps its slot while it stays; newcomers go at the end.
function orderItems(items, order) {
  var byKey = {}
  for (var i = 0; i < (items || []).length; i++) byKey[items[i].key] = items[i]
  var result = []
  var placed = {}
  for (var j = 0; j < (order || []).length; j++) {
    var key = order[j]
    if (byKey[key] && !placed[key]) {
      result.push(byKey[key])
      placed[key] = true
    }
  }
  for (var k = 0; k < (items || []).length; k++) {
    if (!placed[items[k].key]) result.push(items[k])
  }
  return result
}

// Whether the session order still shows the pins in their saved order.
function orderKeepsPins(order, pins) {
  var shown = orderItems((pins || []).map(function(key) { return { key: key } }), order)
  for (var i = 0; i < shown.length; i++) {
    if (shown[i].key !== pins[i]) return false
  }
  return true
}

function orderWithKeyAt(order, key, index) {
  var keys = (order || []).filter(function(other) { return other !== key })
  keys.splice(Math.max(0, Math.min(keys.length, index)), 0, key)
  return keys
}

// Where a dragged icon lands: its slot moved by the slots the pointer travelled.
function dropIndex(fromIndex, offset, slotSize, count) {
  if (count <= 0 || !(slotSize > 0)) return fromIndex
  return Math.max(0, Math.min(count - 1, fromIndex + Math.round(offset / slotSize)))
}

// The pins to save for an order: pinned apps in that order, then pins the dock does not
// show (not installed) as they were.
function pinsInOrder(order, pinned, allPinned) {
  var result = (order || []).filter(function(key) { return pinned[key] === true })
  for (var i = 0; i < (allPinned || []).length; i++) {
    if (result.indexOf(allPinned[i]) === -1 && (order || []).indexOf(allPinned[i]) === -1) result.push(allPinned[i])
  }
  return result
}

// The window a click brings forward: the workspace in front first, then minimised ones,
// then the rest; clicking again while one is focused moves on to the next.
function pickWindow(windows, workspaceId) {
  var list = windows || []
  if (list.length === 0) return -1
  function rank(w) {
    if (w.minimized) return 1
    return w.workspaceId === workspaceId ? 0 : 2
  }
  var order = list.map(function(w, i) { return i })
  order.sort(function(a, b) { return rank(list[a]) - rank(list[b]) || a - b })
  for (var i = 0; i < order.length; i++) {
    if (list[order[i]].focused) return order[(i + 1) % order.length]
  }
  return order[0]
}
