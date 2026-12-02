pragma Singleton

import QtQuick
import Quickshell
import Quickshell.Io

// Palette and metrics for every module. The built-in values are Catppuccin Mocha.
// ~/.config/mercury/theme/colors.json (written by bin/mercury-theme-set) overrides
// any key listed in `keys` below. Use these properties; do not hard-code colours.
Singleton {
  id: root

  property color background: "#1e1e2e"
  property color surface: "#313244"
  property color overlay: "#45475a"
  property color foreground: "#cdd6f4"
  property color muted: "#a6adc8"
  property color accent: "#89b4fa"
  property color urgent: "#f38ba8"
  property color warning: "#f9e2af"
  property color success: "#a6e3a1"

  property string fontFamily: "JetBrainsMono Nerd Font"
  property string iconFamily: "JetBrainsMono Nerd Font"
  property int fontSize: 13
  property int radius: 8
  property int barHeight: 32

  readonly property var keys: [
    "background", "surface", "overlay", "foreground", "muted",
    "accent", "urgent", "warning", "success",
    "fontFamily", "iconFamily", "fontSize", "radius", "barHeight"
  ]

  readonly property string themeFile: Quickshell.env("HOME") + "/.config/mercury/theme/colors.json"

  function apply(values) {
    for (var i = 0; i < root.keys.length; i++) {
      var key = root.keys[i]
      if (values[key] !== undefined) root[key] = values[key]
    }
  }

  FileView {
    path: root.themeFile
    watchChanges: true
    printErrors: false
    onFileChanged: reload()
    onLoaded: {
      try {
        root.apply(JSON.parse(text()))
      } catch (e) {
        // A malformed theme file keeps the last good palette.
      }
    }
  }
}
