// Menu tree helpers. Parses Menu/menu.json (JSONC) into nodes keyed by dotted id: the
// parent of "setup.default.browser" is "setup.default". A user file
// (~/.config/mercury/menu.json) is merged over it: a key with an object adds a node or
// overrides fields of an existing one, a key set to null removes that node and its
// descendants. Conditions (`when`, `checked`, `disabled`) are argv lists or small
// condition objects; see menu.json's header for the language. collectLeaves() gathers
// every leaf that needs a process so Menu.qml can run them in one batch, and evaluate()
// folds the answers back. stripComments is also used on niri's KDL config (same comment
// syntax) by Keybinds.js callers. No QML types here.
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

// Removes trailing commas before } or ], outside strings.
function stripTrailingCommas(src) {
  var out = ""
  var inStr = false
  for (var i = 0; i < src.length; i++) {
    var c = src.charAt(i)
    if (inStr) {
      out += c
      if (c === "\\") out += src.charAt(++i)
      else if (c === "\"") inStr = false
    } else if (c === "\"") {
      inStr = true
      out += c
    } else if (c === ",") {
      var j = i + 1
      while (j < src.length && /\s/.test(src.charAt(j))) j++
      if (src.charAt(j) !== "}" && src.charAt(j) !== "]") out += c
    } else {
      out += c
    }
  }
  return out
}

function parseJsonc(text) {
  return JSON.parse(stripTrailingCommas(stripComments(text)))
}

function isArgv(v) {
  return Array.isArray(v) && v.length > 0 && v.every(function(s) { return typeof s === "string" })
}

function strings(v) {
  if (typeof v === "string") return [v]
  if (Array.isArray(v)) return v.filter(function(s) { return typeof s === "string" })
  return []
}

// A condition is kept when it is an argv list or a plain object; anything else is dropped.
function condition(v) {
  if (isArgv(v)) return v
  if (v && typeof v === "object" && !Array.isArray(v)) return v
  return null
}

function makeNode(id, s) {
  var dot = id.lastIndexOf(".")
  return {
    id: id,
    parent: dot < 0 ? "" : id.slice(0, dot),
    label: typeof s.label === "string" ? s.label : id,
    icon: typeof s.icon === "string" ? s.icon : "",
    description: typeof s.description === "string" ? s.description : "",
    title: typeof s.title === "string" ? s.title : "",
    aliases: strings(s.aliases),
    action: isArgv(s.action) ? s.action : null,
    op: typeof s.op === "string" ? s.op : "",
    args: Array.isArray(s.args) ? s.args : [],
    list: isArgv(s.list) ? s.list : null,
    apply: isArgv(s.apply) ? s.apply : null,
    current: isArgv(s.current) ? s.current : null,
    volatile: s.volatile === true,
    mode: typeof s.mode === "string" ? s.mode : "",
    provider: typeof s.provider === "string" ? s.provider : "",
    terminal: s.terminal === true,
    when: condition(s.when),
    checked: condition(s.checked),
    disabled: condition(s.disabled),
    alt: typeof s.alt === "string" ? s.alt : "",
    hidden: s.hidden === true,
    children: []
  }
}

// Returns { nodes, root, aliases, altTargets, error }. `nodes` maps id to node, `root`
// lists the top-level ids, `aliases` maps alias to id, `altTargets` marks ids that only
// stand in for another row while Alt is held. `userText` may be empty.
function parse(text, userText) {
  var error = ""
  var raw
  try {
    raw = parseJsonc(text)
  } catch (e) {
    return { nodes: {}, root: [], aliases: {}, altTargets: {}, error: "menu.json: " + String(e) }
  }
  var specs = {}
  var order = []
  Object.keys(raw).forEach(function(id) {
    if (raw[id] && typeof raw[id] === "object") {
      specs[id] = raw[id]
      order.push(id)
    }
  })

  if (userText && userText.trim() !== "") {
    try {
      var user = parseJsonc(userText)
      Object.keys(user).forEach(function(id) {
        var s = user[id]
        if (s === null) {
          // Remove the node and everything under it.
          order = order.filter(function(x) { return x !== id && x.indexOf(id + ".") !== 0 })
          Object.keys(specs).forEach(function(x) {
            if (x === id || x.indexOf(id + ".") === 0) delete specs[x]
          })
        } else if (s && typeof s === "object") {
          if (specs[id]) {
            var merged = {}
            Object.keys(specs[id]).forEach(function(k) { merged[k] = specs[id][k] })
            Object.keys(s).forEach(function(k) { merged[k] = s[k] })
            specs[id] = merged
          } else {
            specs[id] = s
            order.push(id)
          }
        }
      })
    } catch (e2) {
      error = "~/.config/mercury/menu.json: " + String(e2)
    }
  }

  var nodes = {}
  order.forEach(function(id) { nodes[id] = makeNode(id, specs[id]) })
  var top = []
  var aliases = {}
  var altTargets = {}
  order.forEach(function(id) {
    var node = nodes[id]
    if (node.parent !== "" && nodes[node.parent]) nodes[node.parent].children.push(id)
    else top.push(id)
    node.aliases.forEach(function(a) { if (!aliases[a]) aliases[a] = id })
    if (node.alt && nodes[node.alt]) altTargets[node.alt] = true
  })
  return { nodes: nodes, root: top, aliases: aliases, altTargets: altTargets, error: error }
}

// Resolves an id or an alias to a node id, or "".
function resolve(tree, name) {
  if (!name) return ""
  if (tree.nodes[name]) return name
  return tree.aliases[name] || ""
}

// "menu" (has children), "mode", "provider", "list", "action", "op", or "empty".
function kind(node) {
  if (node.children.length > 0) return "menu"
  if (node.mode) return "mode"
  if (node.provider) return "provider"
  if (node.list) return "list"
  if (node.action) return "action"
  if (node.op) return "op"
  return "empty"
}

// Whether choosing the node runs something straight away (no new view).
function isLeafAction(node) {
  var k = kind(node)
  return k === "action" || k === "op"
}

// Child ids of `id` ("" is the top level), without hidden nodes and Alt stand-ins.
function children(tree, id) {
  var ids = id === "" ? tree.root : (tree.nodes[id] ? tree.nodes[id].children : [])
  return ids.filter(function(x) { return !tree.nodes[x].hidden && !tree.altTargets[x] })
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

// Conditions ---------------------------------------------------------------------

function expandHome(path, home) {
  var p = String(path)
  if (p === "~") return home
  if (p.indexOf("~/") === 0) return home + p.slice(1)
  return p.replace(/^\$HOME(?=\/|$)/, home)
}

// The argv a process leaf runs, or null when the leaf is answered another way.
function leafArgv(c, home) {
  if (isArgv(c)) return c
  if (!c || typeof c !== "object") return null
  if (isArgv(c.run)) return c.run
  if (typeof c.cmd === "string") return ["sh", "-c", "command -v -- \"$1\" >/dev/null", "sh", c.cmd]
  if (typeof c.file === "string") return ["test", "-f", expandHome(c.file, home)]
  if (typeof c.dir === "string") return ["test", "-d", expandHome(c.dir, home)]
  if (typeof c.exists === "string") return ["sh", "-c", "for f in \"$@\"; do [ -e \"$f\" ] && exit 0; done; exit 1", "sh"].concat([expandHome(c.exists, home)])
  if (typeof c.glob === "string") return ["sh", "-c", "for f in $1; do [ -e \"$f\" ] && exit 0; done; exit 1", "sh", expandHome(c.glob, home)]
  if (typeof c.hw === "string") return ["mercury-system-hw", c.hw]
  return null
}

// Walks a condition and calls visit(leaf) for each leaf.
function eachLeaf(c, visit) {
  if (c === null || c === undefined) return
  if (isArgv(c)) {
    visit(c)
    return
  }
  if (typeof c !== "object") return
  if (c.not !== undefined) eachLeaf(c.not, visit)
  else if (Array.isArray(c.all)) c.all.forEach(function(x) { eachLeaf(x, visit) })
  else if (Array.isArray(c.any)) c.any.forEach(function(x) { eachLeaf(x, visit) })
  else visit(c)
}

// Every leaf in the tree that needs a process, plus the package names to ask pacman about
// and the command names to look up on PATH (both answered by one process each).
// Returns { procs: [{ key, argv }], pkgs: [name], cmds: [name] }. `key` is the leaf's JSON text.
function collectLeaves(tree, home) {
  var seen = {}
  var procs = []
  var pkgSet = {}
  var cmdSet = {}
  Object.keys(tree.nodes).forEach(function(id) {
    var n = tree.nodes[id]
    ;[n.when, n.checked, n.disabled].forEach(function(c) {
      eachLeaf(c, function(leaf) {
        if (leaf && leaf.pkg !== undefined) {
          strings(leaf.pkg).forEach(function(p) { pkgSet[p] = true })
          return
        }
        if (leaf && typeof leaf.cmd === "string") {
          cmdSet[leaf.cmd] = true
          return
        }
        var argv = leafArgv(leaf, home)
        if (!argv) return
        var key = JSON.stringify(leaf)
        if (seen[key]) return
        seen[key] = true
        procs.push({ key: key, argv: argv })
      })
    })
  })
  return { procs: procs, pkgs: Object.keys(pkgSet), cmds: Object.keys(cmdSet) }
}

// Three-valued result: true, false or undefined (not answered yet).
// `ctx` = { procs: key -> bool, pkgs: name -> bool (complete once pkgsKnown),
//           pkgsKnown: bool, cmds: name -> bool, cmdsKnown: bool,
//           native(leaf) -> bool|null (null: not a native leaf) }
function evaluate(c, ctx) {
  if (c === null || c === undefined) return true
  if (isArgv(c)) return ctx.procs[JSON.stringify(c)]
  if (typeof c !== "object") return undefined
  if (c.not !== undefined) {
    var v = evaluate(c.not, ctx)
    return v === undefined ? undefined : !v
  }
  if (Array.isArray(c.all)) {
    var unknown = false
    for (var i = 0; i < c.all.length; i++) {
      var a = evaluate(c.all[i], ctx)
      if (a === false) return false
      if (a === undefined) unknown = true
    }
    return unknown ? undefined : true
  }
  if (Array.isArray(c.any)) {
    var unknownAny = false
    for (var j = 0; j < c.any.length; j++) {
      var b = evaluate(c.any[j], ctx)
      if (b === true) return true
      if (b === undefined) unknownAny = true
    }
    return unknownAny ? undefined : false
  }
  if (typeof c.cmd === "string") {
    if (!ctx.cmdsKnown) return undefined
    return ctx.cmds[c.cmd] === true
  }
  if (c.pkg !== undefined) {
    if (!ctx.pkgsKnown) return undefined
    return strings(c.pkg).every(function(p) { return ctx.pkgs[p] === true })
  }
  if (c.anyPkg !== undefined) {
    if (!ctx.pkgsKnown) return undefined
    return strings(c.anyPkg).some(function(p) { return ctx.pkgs[p] === true })
  }
  var native = ctx.native(c)
  if (native !== null) return native
  return ctx.procs[JSON.stringify(c)]
}

// Compares a value against a condition's eq/ne/in. With none of them, it is truthy-ness.
function compare(value, c) {
  if (c.eq !== undefined) return JSON.stringify(value) === JSON.stringify(c.eq)
  if (c.ne !== undefined) return JSON.stringify(value) !== JSON.stringify(c.ne)
  if (Array.isArray(c["in"])) {
    var s = JSON.stringify(value)
    return c["in"].some(function(x) { return JSON.stringify(x) === s })
  }
  return !!value
}

// Folds the anyPkg leaves into collectLeaves' pkg list as well.
function collectAnyPkgs(tree) {
  var out = {}
  Object.keys(tree.nodes).forEach(function(id) {
    var n = tree.nodes[id]
    ;[n.when, n.checked, n.disabled].forEach(function(c) {
      eachLeaf(c, function(leaf) {
        if (leaf && leaf.anyPkg !== undefined) strings(leaf.anyPkg).forEach(function(p) { out[p] = true })
      })
    })
  })
  return Object.keys(out)
}
