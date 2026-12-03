// Pure helpers for the image picker carousel (Overlays/ImagePicker.qml), ported from
// omarchy/shell/plugins/image-picker/ImagePickerModel.js. No Quickshell.
//   parseRows(text)                   "value\tthumb\tlabel\tdeletable" lines ->
//                                     [{ value, thumb, label, video, deletable }]
//   labelForPath(path)                "1-blue-eye.webp" -> "1 Blue Eye"
//   matches(item, filter)             case-insensitive match on the label or file name
//   matchingIndices(items, filter)    indices that match, in order
//   visibleWindow(indices, sel, r)    [{ imageIndex, relativeIndex }] around the selection
//   syncWindow(model, items)          updates a ListModel in place so delegates survive
//   createScrubAnchor / scrubPosition pointer scrubbing across the carousel

var VIDEO_RE = /\.(mp4|m4v|mov|webm|mkv|avi)$/i

function nameForPath(path) {
  return String(path || "").split("/").pop().replace(/\.[^/.]+$/, "")
}

function labelForPath(path) {
  return nameForPath(path).replace(/[-_]+/g, " ").replace(/\b\w/g, function(m) { return m.toUpperCase() })
}

function isVideo(path) {
  return VIDEO_RE.test(String(path || ""))
}

function parseRows(text) {
  var items = []
  var seen = {}
  var lines = String(text || "").split("\n")
  for (var i = 0; i < lines.length; i++) {
    if (!lines[i]) continue
    var cols = lines[i].split("\t")
    var value = cols[0]
    if (!value || seen[value]) continue
    seen[value] = true
    var thumb = cols.length > 1 ? cols[1] : value
    items.push({
      value: value,
      thumb: thumb,
      label: cols[2] || labelForPath(value),
      video: isVideo(value) || isVideo(thumb),
      deletable: cols[3] === "1"
    })
  }
  return items
}

function matches(item, filter) {
  var needle = String(filter || "").toLowerCase()
  if (!needle) return true
  if (!item) return false
  return String(item.label).toLowerCase().indexOf(needle) >= 0
    || nameForPath(item.value).toLowerCase().indexOf(needle) >= 0
}

function matchingIndices(items, filter) {
  var out = []
  for (var i = 0; i < (items || []).length; i++) {
    if (matches(items[i], filter)) out.push(i)
  }
  return out
}

function visibleWindow(indices, selectedIndex, radius) {
  var position = indices.indexOf(selectedIndex)
  if (position < 0) position = 0
  var out = []
  for (var i = Math.max(0, position - radius); i < Math.min(indices.length, position + radius + 1); i++) {
    out.push({ imageIndex: indices[i], relativeIndex: i - position })
  }
  return out
}

function syncWindow(model, items) {
  var wanted = {}
  for (var i = 0; i < items.length; i++) wanted[items[i].imageIndex] = true
  for (var j = model.count - 1; j >= 0; j--) {
    if (!wanted[model.get(j).imageIndex]) model.remove(j)
  }
  for (var k = 0; k < items.length; k++) {
    var existing = k
    while (existing < model.count && model.get(existing).imageIndex !== items[k].imageIndex) existing++
    if (existing === model.count) {
      model.insert(k, items[k])
    } else {
      if (existing !== k) model.move(existing, k, 1)
      model.setProperty(k, "relativeIndex", items[k].relativeIndex)
    }
  }
}

var SCRUB_EDGE_MARGIN = 40
var SCRUB_MIN_PITCH = 32
var SCRUB_MAX_PITCH = 96
var SCRUB_HYSTERESIS = 6

// Anchors scrubbing at the first pointer move: left of it maps down to the first item at
// the left margin, right of it up to the last, each item 32-96 px apart.
function createScrubAnchor(count, selectedPos, x, width) {
  var anchorPos = Math.max(0, Math.min(Math.max(0, count - 1), selectedPos))
  var left = SCRUB_EDGE_MARGIN
  var right = Math.max(left, width - SCRUB_EDGE_MARGIN)
  var leftCount = anchorPos
  var rightCount = Math.max(0, count - 1 - anchorPos)
  return {
    anchorX: x,
    anchorPos: anchorPos,
    leftPitch: leftCount > 0 ? Math.max(SCRUB_MIN_PITCH, Math.min(SCRUB_MAX_PITCH, Math.max(0, x - left) / leftCount)) : SCRUB_MAX_PITCH,
    rightPitch: rightCount > 0 ? Math.max(SCRUB_MIN_PITCH, Math.min(SCRUB_MAX_PITCH, Math.max(0, right - x) / rightCount)) : SCRUB_MAX_PITCH
  }
}

function scrubPosition(count, selectedPos, anchor, x) {
  if (count <= 0 || selectedPos < 0 || selectedPos >= count || !anchor) return selectedPos
  function centerOf(pos) {
    return pos >= anchor.anchorPos
      ? anchor.anchorX + (pos - anchor.anchorPos) * anchor.rightPitch
      : anchor.anchorX - (anchor.anchorPos - pos) * anchor.leftPitch
  }
  var lo = selectedPos > 0 ? (centerOf(selectedPos - 1) + centerOf(selectedPos)) / 2 : -Infinity
  var hi = selectedPos < count - 1 ? (centerOf(selectedPos) + centerOf(selectedPos + 1)) / 2 : Infinity
  if (x >= lo - SCRUB_HYSTERESIS && x <= hi + SCRUB_HYSTERESIS) return selectedPos
  var raw = x >= anchor.anchorX
    ? anchor.anchorPos + Math.round((x - anchor.anchorX) / anchor.rightPitch)
    : anchor.anchorPos - Math.round((anchor.anchorX - x) / anchor.leftPitch)
  return Math.max(0, Math.min(count - 1, raw))
}
