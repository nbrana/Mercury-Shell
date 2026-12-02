// Keybindings for the menu's Keybindings view. Reads every `binds { }` block of niri's
// KDL config and returns one { key, title, action } per bind. Input must already have
// its comments removed (Tree.stripComments). This lists binds; it is not a KDL parser.
.pragma library

// Index of `ch` at or after `from`, outside strings. -1 when absent.
function indexOutside(src, ch, from) {
  var inStr = false
  for (var i = from; i < src.length; i++) {
    var c = src.charAt(i)
    if (inStr) {
      if (c === "\\") i++
      else if (c === "\"") inStr = false
    } else if (c === "\"") {
      inStr = true
    } else if (c === ch) {
      return i
    }
  }
  return -1
}

// Index of the brace that closes the `{` at `open`. -1 when unbalanced.
function closeBrace(src, open) {
  var depth = 0
  var inStr = false
  for (var i = open; i < src.length; i++) {
    var c = src.charAt(i)
    if (inStr) {
      if (c === "\\") i++
      else if (c === "\"") inStr = false
    } else if (c === "\"") {
      inStr = true
    } else if (c === "{") {
      depth++
    } else if (c === "}") {
      depth--
      if (depth === 0) return i
    }
  }
  return -1
}

// Splits a bind body into statements at `;` and newlines, outside strings.
function statements(body) {
  var out = []
  var cur = ""
  var inStr = false
  for (var i = 0; i < body.length; i++) {
    var c = body.charAt(i)
    if (inStr) {
      cur += c
      if (c === "\\") cur += body.charAt(++i)
      else if (c === "\"") inStr = false
    } else if (c === ";" || c === "\n") {
      if (cur.trim() !== "") out.push(cur.trim())
      cur = ""
    } else {
      if (c === "\"") inStr = true
      cur += c
    }
  }
  if (cur.trim() !== "") out.push(cur.trim())
  return out
}

// Entries of one binds block: `Mod+Key hotkey-overlay-title="..." { action; }`.
function parseBlock(block) {
  var out = []
  var i = 0
  while (i < block.length) {
    if (/[\s;]/.test(block.charAt(i))) {
      i++
      continue
    }
    var open = indexOutside(block, "{", i)
    if (open < 0) break
    var close = closeBrace(block, open)
    if (close < 0) break
    var header = block.slice(i, open).trim()
    var title = /hotkey-overlay-title="((?:[^"\\]|\\.)*)"/.exec(header)
    out.push({
      key: header.split(/\s+/)[0],
      title: title ? title[1].replace(/\\(.)/g, "$1") : "",
      action: statements(block.slice(open + 1, close)).join("; ")
    })
    i = close + 1
  }
  return out
}

// All binds in KDL text, in file order.
function parse(src) {
  var out = []
  var re = /(^|[\s;}])binds\s*\{/g
  var m
  while ((m = re.exec(src)) !== null) {
    var open = src.indexOf("{", m.index)
    var close = closeBrace(src, open)
    if (close < 0) break
    out = out.concat(parseBlock(src.slice(open + 1, close)))
    re.lastIndex = close + 1
  }
  return out
}
