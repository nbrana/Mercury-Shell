// Keyboard layout chip (Omarchy's keyboard-layout widget, on niri). Shows the active
// layout as a short code ("US", "DE"), and only when niri has more than one layout, so
// a single-layout seat never sees it. Left click and wheel down switch to the next
// layout (niri's switch-layout), right click and wheel up to the previous one. The
// tooltip has the full layout name. Codes come from xkb's evdev.lst (description ->
// layout name); a description not found there falls back to its first word.
// Layouts are configured in niri's input block (Setup menu: ~/.config/mercury/niri/input.kdl).

import QtQuick
import Quickshell.Io
import qs.Commons
import qs.Services

StatusButton {
  id: root

  // Layout description -> xkb layout name ("English (US)" -> "us").
  property var briefs: ({})
  property bool briefsRead: false
  readonly property bool multiple: Niri.keyboardLayouts.length > 1

  function shortLabel(description) {
    var d = String(description || "")
    if (d === "") return ""
    var brief = root.briefs[d]
    var label = typeof brief === "string" && brief !== "" ? brief.split("-")[0] : d.split(/\s+/)[0]
    return label.substring(0, 3).toUpperCase()
  }

  // `! layout` lines are "  us              English (US)"; `! variant` lines are
  // "  intl            us: English (US, intl.)".
  function parseBriefs(text) {
    var out = {}
    var section = ""
    var lines = String(text || "").split("\n")
    for (let i = 0; i < lines.length; i++) {
      let line = lines[i]
      let head = line.match(/^!\s*(\w+)/)
      if (head) {
        section = head[1]
        continue
      }
      let m = line.match(/^\s+(\S+)\s+(.+)$/)
      if (!m) continue
      if (section === "layout") out[m[2].trim()] = m[1]
      else if (section === "variant") {
        let v = m[2].match(/^([^:]+):\s*(.+)$/)
        if (v && out[v[2].trim()] === undefined) out[v[2].trim()] = v[1]
      }
    }
    root.briefs = out
  }

  shown: root.multiple && Niri.keyboardLayout !== ""
  text: root.shortLabel(Niri.keyboardLayout)
  verticalText: root.text
  tooltipText: Niri.keyboardLayout + " (click: next layout)"

  onPrimaryClicked: Niri.switchLayout("next")
  onSecondaryClicked: Niri.switchLayout("prev")
  onScrolled: (delta) => Niri.switchLayout(delta > 0 ? "prev" : "next")

  // Read once, and only once there is a label to show.
  FileView {
    path: root.multiple || root.briefsRead ? "/usr/share/X11/xkb/rules/evdev.lst" : ""
    printErrors: false
    onLoaded: {
      root.briefsRead = true
      root.parseBriefs(text())
    }
  }
}
