// The dock's state that needs no Quickshell (Overlays/Dock.qml, Overlays/DockAppGrid.qml),
// ported from omarchy/shell/plugins/dock/DockModel.js with niri's window list in place of
// Hyprland's. Windows here are { key, hasEntry, workspaceId, minimized, focused, id }.

var POSITIONS = ["top", "bottom", "left", "right"]
var VISIBILITIES = ["always", "first-app", "hidden", "off"]
// Minimising moves a window to this named niri workspace; the dock brings it back. It must
// be declared in the niri config (a `workspace "minimized"` block), or niri will not move
// windows there.
var MINIMIZED_WORKSPACE = "minimized"

function normalizePosition(value) {
  let p = String(value || "").trim().toLowerCase()
  return POSITIONS.indexOf(p) >= 0 ? p : "bottom"
}

function normalizeVisibility(value) {
  let v = String(value || "").trim().toLowerCase()
  return VISIBILITIES.indexOf(v) >= 0 ? v : "always"
}

function isVertical(position) {
  let p = normalizePosition(position)
  return p === "left" || p === "right"
}

// The screen edge a point is nearest to, never the excluded one (the bar's edge).
function nearestEdge(x, y, width, height, excluded) {
  let distances = { left: x, right: width - x, top: y, bottom: height - y }
  let best = ""
  for (let i = 0; i < POSITIONS.length; i++) {
    let edge = POSITIONS[i]
    if (edge === excluded) continue
    if (!best || distances[edge] < distances[best]) best = edge
  }
  return best
}

function normalizeId(value) {
  let id = String(value || "").trim()
  if (id.slice(-8) === ".desktop") id = id.slice(0, -8)
  return id
}

function pinnedIds(source) {
  let ids = []
  let list = Array.isArray(source) ? source : []
  for (let i = 0; i < list.length; i++) {
    let id = normalizeId(list[i])
    if (id && ids.indexOf(id) === -1) ids.push(id)
  }
  return ids
}

// Whether niri has a workspace with this name (named workspaces are declared in the config).
function hasNamedWorkspace(workspaces, name) {
  let list = workspaces || []
  for (let i = 0; i < list.length; i++) {
    if (list[i].name === name) return true
  }
  return false
}

// App windows on ordinary workspaces belong in the dock; a minimised one always does,
// since the dock is the only way back to it.
function isDockWindow(window) {
  if (!window || !window.key) return false
  if (window.minimized === true) return true
  return window.hasEntry === true && window.workspaceId !== null && window.workspaceId !== undefined
}

// Pinned apps first, in pin order (kept even when not installed); then running apps in the
// order their first window appears.
function buildItems(pinned, windows) {
  let items = []
  let byKey = {}
  function itemFor(key, isPinned) {
    if (!byKey[key]) {
      byKey[key] = { key: key, pinned: isPinned, windows: [] }
      items.push(byKey[key])
    }
    return byKey[key]
  }
  for (let i = 0; i < (pinned || []).length; i++) {
    if (pinned[i]) itemFor(pinned[i], true)
  }
  for (let j = 0; j < (windows || []).length; j++) {
    if (isDockWindow(windows[j])) itemFor(windows[j].key, false).windows.push(windows[j])
  }
  return items
}

// The pins in a new order: `key` moved to `index` (clamped), the others keep their order.
function orderWithKeyAt(order, key, index) {
  let keys = (order || []).filter(function(other) { return other !== key })
  keys.splice(Math.max(0, Math.min(keys.length, index)), 0, key)
  return keys
}

// Where a dragged icon lands: its slot moved by the slots the pointer travelled.
function dropIndex(fromIndex, offset, slotSize, count) {
  if (count <= 0 || !(slotSize > 0)) return fromIndex
  return Math.max(0, Math.min(count - 1, fromIndex + Math.round(offset / slotSize)))
}

// How far a slot shifts aside while the icon from `from` is dragged to `to`, along the
// dock: the slots between the two move one step back toward the gap.
function slotShift(index, from, to, step) {
  if (from < 0 || index === from) return 0
  if (to > from && index > from && index <= to) return -step
  if (to < from && index >= to && index < from) return step
  return 0
}

// The window a click brings forward: the workspace in front first, then minimised ones,
// then the rest; clicking again while one is focused moves on to the next.
function pickWindow(windows, workspaceId) {
  let list = windows || []
  if (list.length === 0) return -1
  function rank(w) {
    if (w.minimized) return 1
    return w.workspaceId === workspaceId ? 0 : 2
  }
  let order = list.map(function(w, i) { return i })
  order.sort(function(a, b) { return rank(list[a]) - rank(list[b]) || a - b })
  for (let i = 0; i < order.length; i++) {
    if (list[order[i]].focused) return order[(i + 1) % order.length]
  }
  return order[0]
}
