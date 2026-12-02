// Menu tree helpers. Parses Menu/menu.json (JSONC) into nodes keyed by dotted id: the
// parent of "setup.default.browser" is "setup.default". stripComments is also used on
// niri's KDL config (same comment syntax) by Keybinds.js callers. No QML types here.
.pragma library

// Drops // and /* */ comments. String contents are kept as they are.
function stripComments(src) {
  var out = ""
  var inStr = false
  var i = 0
  while (i < src.length) {
    var c = src.charAt(i)
    if (inStr) {
      out += c
      if (c === "\\") out += src.charAt(++i)
      else if (c === "\"") inStr = false
      i++
    } else if (c === "\"") {
      inStr = true
      out += c
      i++
    } else if (c === "/" && src.charAt(i + 1) === "/") {
      while (i < src.length && src.charAt(i) !== "\n") i++
    } else if (c === "/" && src.charAt(i + 1) === "*") {
      var end = src.indexOf("*/", i + 2)
      i = end < 0 ? src.length : end + 2
    } else {
      out += c
      i++
    }
  }
  return out
}

function isArgv(v) {
  return Array.isArray(v) && v.length > 0 && v.every(function(s) { return typeof s === "string" })
}

// Returns { nodes, root, error }. `nodes` maps id to node, `root` lists the top-level ids.
function parse(text) {
  try {
    // Trailing commas are removed too (outside strings in practice: menu.json has none in strings).
    var raw = JSON.parse(stripComments(text).replace(/,(\s*[}\]])/g, "$1"))
    var ids = Object.keys(raw)
    var nodes = {}
    ids.forEach(function(id) {
      var s = raw[id]
      var dot = id.lastIndexOf(".")
      nodes[id] = {
        id: id,
        parent: dot < 0 ? "" : id.slice(0, dot),
        label: s.label || id,
        icon: s.icon || "",
        action: isArgv(s.action) ? s.action : null,
        list: isArgv(s.list) ? s.list : null,
        apply: isArgv(s.apply) ? s.apply : null,
        mode: s.mode || "",
        provider: s.provider || "",
        terminal: s.terminal === true,
        children: []
      }
    })
    var top = []
    ids.forEach(function(id) {
      var parent = nodes[id].parent
      if (parent !== "" && nodes[parent]) nodes[parent].children.push(id)
      else top.push(id)
    })
    return { nodes: nodes, root: top, error: "" }
  } catch (e) {
    return { nodes: {}, root: [], error: String(e) }
  }
}

// "menu" (has children), "mode", "provider", "list", "action", or "empty".
function kind(node) {
  if (node.children.length > 0) return "menu"
  if (node.mode) return "mode"
  if (node.provider) return "provider"
  if (node.list) return "list"
  if (node.action) return "action"
  return "empty"
}

// Child ids of `id` ("" is the top level).
function children(tree, id) {
  if (id === "") return tree.root
  return tree.nodes[id] ? tree.nodes[id].children : []
}

// Every id under `id`, depth first. Does not include `id`.
function descendants(tree, id) {
  var out = []
  children(tree, id).forEach(function(child) {
    out.push(child)
    out = out.concat(descendants(tree, child))
  })
  return out
}

// Ids from the top level down to the parent of `id`.
function ancestors(tree, id) {
  var out = []
  var node = tree.nodes[id]
  while (node && node.parent !== "") {
    out.unshift(node.parent)
    node = tree.nodes[node.parent]
  }
  return out
}

// "Appearance › Theme" for the node `id`.
function pathLabel(tree, id) {
  var labels = []
  var node = tree.nodes[id]
  while (node) {
    labels.unshift(node.label)
    node = node.parent !== "" ? tree.nodes[node.parent] : null
  }
  return labels.join(" › ")
}
