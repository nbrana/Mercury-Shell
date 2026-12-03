pragma Singleton

import QtQuick
import Quickshell
import Quickshell.Io
import qs.Services

// Every live Ui.Panel registers here (Panel does it itself). Gives Tab its next panel
// when the bar has no cyclePanel(), and answers the `panel` IPC target:
//   qs -c mercury ipc call panel open <id>       open <id> on the focused monitor's bar
//   qs -c mercury ipc call panel close <id>      ("" or "all" closes whatever is open)
//   qs -c mercury ipc call panel toggle <id>
//   qs -c mercury ipc call panel togglePanelAt <section> <n>   n-th panel (1-based) in a
//        bar section; uses bar.togglePanelAt(section, n) when the bar provides it, else
//        counts panels by position: left third = "left", middle = "center*", right = "right"/"tray".
// API: panels (list), add(panel), remove(panel), panelsOn(bar) (sorted along the bar),
//      cycle(panel, step), focusedBar(), find(id, bar), panelFor(item).
Singleton {
  id: root

  property var panels: []

  function add(panel) {
    if (root.panels.indexOf(panel) < 0) root.panels = root.panels.concat([panel])
  }

  function remove(panel) {
    var i = root.panels.indexOf(panel)
    if (i < 0) return
    var next = root.panels.slice()
    next.splice(i, 1)
    root.panels = next
  }

  // The Panel whose content holds `item`, or null (walks up to the content column).
  function panelFor(item): var {
    var it = root.asVar(item)
    for (; it; it = root.asVar(it.parent)) {
      if (it.mercuryPanel !== undefined) return it.mercuryPanel
    }
    return null
  }

  function asVar(item): var {
    return item
  }

  function axisPos(panel) {
    var bar = panel.bar
    if (!panel.anchorItem || !bar || !bar.contentItem) return 0
    var p = panel.anchorItem.mapToItem(bar.contentItem, 0, 0)
    return panel.vertical ? p.y : p.x
  }

  function shown(panel) {
    var a = panel.anchorItem
    if (!a || !a.visible || a.width <= 0 || a.height <= 0) return false
    // A chip inside a hidden parent reports visible false itself; check the chain anyway.
    for (let it = a.parent; it; it = it.parent) {
      if (!it.visible) return false
    }
    return panel.panelId !== ""
  }

  // Panels on `bar` whose chips are showing, ordered along the bar.
  function panelsOn(bar) {
    var out = []
    var seen = {}
    for (let i = 0; i < root.panels.length; i++) {
      let p = root.panels[i]
      if (p.bar !== bar || !root.shown(p) || seen[p.panelId]) continue
      seen[p.panelId] = true
      out.push(p)
    }
    out.sort(function(a, b) { return root.axisPos(a) - root.axisPos(b) })
    return out
  }

  function cycle(panel, step) {
    var list = root.panelsOn(panel.bar)
    if (list.length < 2) return
    var i = list.indexOf(panel)
    var next = list[((i < 0 ? 0 : i + step) % list.length + list.length) % list.length]
    next.open()
  }

  function bars() {
    var out = []
    for (let i = 0; i < root.panels.length; i++) {
      let b = root.panels[i].bar
      if (b && out.indexOf(b) < 0) out.push(b)
    }
    return out
  }

  function focusedBar() {
    var all = root.bars()
    for (let i = 0; i < all.length; i++) {
      if (all[i].screen && all[i].screen.name === Niri.focusedOutput) return all[i]
    }
    return all.length > 0 ? all[0] : null
  }

  function find(id, bar) {
    for (let i = 0; i < root.panels.length; i++) {
      let p = root.panels[i]
      if (p.panelId === id && (!bar || p.bar === bar)) return p
    }
    return null
  }

  function sectionOf(panel) {
    var bar = panel.bar
    var length = panel.vertical ? bar.height : bar.width
    var pos = root.axisPos(panel) + (panel.vertical ? panel.anchorH : panel.anchorW) / 2
    if (length <= 0) return "left"
    if (pos < length / 3) return "left"
    if (pos > length * 2 / 3) return "right"
    return "center"
  }

  IpcHandler {
    target: "panel"

    function open(id: string): void {
      var p = root.find(id, root.focusedBar()) || root.find(id, null)
      if (p) p.open()
    }

    function close(id: string): void {
      for (let i = 0; i < root.panels.length; i++) {
        let p = root.panels[i]
        if (id === "" || id === "all" || p.panelId === id) p.close()
      }
    }

    function toggle(id: string): void {
      var p = root.find(id, root.focusedBar()) || root.find(id, null)
      if (p) p.toggle()
    }

    function togglePanelAt(section: string, n: int): void {
      var bar = root.focusedBar()
      if (!bar) return
      if (typeof bar.togglePanelAt === "function") {
        bar.togglePanelAt(section, n)
        return
      }
      var want = section.indexOf("center") === 0 ? "center" : (section === "tray" ? "right" : section)
      var list = root.panelsOn(bar).filter(function(p) { return root.sectionOf(p) === want })
      if (n >= 1 && n <= list.length) list[n - 1].toggle()
    }
  }
}
