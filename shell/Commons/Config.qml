pragma Singleton

import QtQuick
import Quickshell
import Quickshell.Io

// Settings: shell/defaults.json (shipped) overlaid by ~/.config/mercury/shell.json (user).
// Read with Config.get("bar.height", 32). Dotted paths walk nested objects; a missing
// path returns the fallback. Objects merge key by key, arrays are replaced whole.
// Write with Config.set("bar.position", "left") and Config.unset("bar.position"): both
// update the in-memory copy at once (so bindings follow without waiting for the file)
// and persist through bin/mercury-config, whose write the FileView below then reloads.
Singleton {
  id: root

  readonly property string userFile: Quickshell.env("HOME") + "/.config/mercury/shell.json"
  // bin/mercury-config beside this shell/ folder. shellDir may be the
  // ~/.config/quickshell/mercury link; the kernel resolves ".." after following it, so
  // this works before mercury-install has linked the command into ~/.local/bin.
  readonly property string configTool: Quickshell.shellDir + "/../bin/mercury-config"
  property var defaults: ({})
  property var user: ({})
  property var merged: ({})

  function get(path, fallback) {
    var node = root.merged
    var parts = String(path).split(".")
    for (var i = 0; i < parts.length; i++) {
      if (node === null || typeof node !== "object" || !(parts[i] in node)) return fallback
      node = node[parts[i]]
    }
    return node === undefined ? fallback : node
  }

  // Persists `value` (any JSON-serialisable value) at the dotted `path` in the user file.
  function set(path, value) {
    var json = JSON.stringify(value === undefined ? null : value)
    root.user = root.withPath(root.user, String(path).split("."), JSON.parse(json))
    root.rebuild()
    Util.run([root.configTool, "set", String(path), json])
  }

  // Removes the user override at `path`, so the shipped default applies again.
  function unset(path) {
    root.user = root.withPath(root.user, String(path).split("."), undefined)
    root.rebuild()
    Util.run([root.configTool, "unset", String(path)])
  }

  // Copy of `node` with `parts` set to `value` (deleted when value is undefined).
  // Copies along the path only, so property bindings on `user` see a new object.
  function withPath(node, parts, value) {
    var isArray = Array.isArray(node)
    var out = isArray ? node.slice() : {}
    var key
    if (!isArray && root.isObject(node)) {
      for (key in node) out[key] = node[key]
    }
    key = parts[0]
    if (isArray && /^[0-9]+$/.test(key)) key = Number(key)
    if (parts.length === 1) {
      if (value === undefined) {
        if (isArray && typeof key === "number") out.splice(key, 1)
        else delete out[key]
      } else {
        out[key] = value
      }
      return out
    }
    var child = (out[key] !== null && typeof out[key] === "object") ? out[key] : {}
    if (value === undefined && !(key in out)) return out
    out[key] = root.withPath(child, parts.slice(1), value)
    return out
  }

  function isObject(value) {
    return value !== null && typeof value === "object" && !Array.isArray(value)
  }

  function mergeInto(base, over) {
    var out = {}
    var key
    for (key in base) out[key] = base[key]
    for (key in over) {
      out[key] = (isObject(base[key]) && isObject(over[key])) ? mergeInto(base[key], over[key]) : over[key]
    }
    return out
  }

  function parse(text) {
    try {
      var value = JSON.parse(text)
      return isObject(value) ? value : ({})
    } catch (e) {
      return ({})
    }
  }

  function rebuild() {
    root.merged = root.mergeInto(root.defaults, root.user)
  }

  FileView {
    path: Quickshell.shellDir + "/defaults.json"
    printErrors: false
    onLoaded: {
      root.defaults = root.parse(text())
      root.rebuild()
    }
  }

  FileView {
    path: root.userFile
    watchChanges: true
    printErrors: false
    onFileChanged: reload()
    onLoaded: {
      root.user = root.parse(text())
      root.rebuild()
    }
    onLoadFailed: {
      root.user = ({})
      root.rebuild()
    }
  }
}
