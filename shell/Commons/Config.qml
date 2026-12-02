pragma Singleton

import QtQuick
import Quickshell
import Quickshell.Io

// Settings: shell/defaults.json (shipped) overlaid by ~/.config/mercury/shell.json (user).
// Read with Config.get("bar.height", 32). Dotted paths walk nested objects; a missing
// path returns the fallback. Objects merge key by key, arrays are replaced whole.
Singleton {
  id: root

  readonly property string userFile: Quickshell.env("HOME") + "/.config/mercury/shell.json"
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
