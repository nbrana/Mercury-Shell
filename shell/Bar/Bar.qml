pragma ComponentBehavior: Bound

import QtQuick
import Quickshell
import Quickshell.Io
import Quickshell.Wayland
import qs.Commons
import qs.Services
import qs.Ui
import "drag"

// The bar: one window per monitor, all following Config `bar.*`. Modelled on Omarchy's
// plugins/bar/Bar.qml and BarModel.js.
//   bar.position    top | bottom | left | right
//   bar.background  none (clear) | glassy (translucent, blurred by niri) | opaque
//   bar.mist        true (default) | false: a soft haze behind a clear bar for contrast
//   bar.layout      sections left, centerBegin, center, centerEnd, right, tray. Each is a
//                   list of entries { id, ...settings } (a bare id string also works). The
//                   center box is centred on the bar and centerBegin / centerEnd hang off
//                   its two edges. `tray` is not drawn here: the tray widget shows it in
//                   its drawer (WidgetSlot entries with section "tray").
//   bar.height      thickness of a horizontal bar; bar.verticalWidth of a vertical one.
// Hidden while ~/.local/state/mercury/toggles/bar-off exists (Services Toggles).
// Double-click empty bar space to cycle the background.
//
// Each bar window (what widgets get as `bar`) exposes: modelData (its ShellScreen), screen,
// position, vertical, thickness, background, layout, activePanel (open panel id, "" none),
// launcherWindow, barRoot (this Scope), entries(section), cyclePanel(panelId, step),
// togglePanelAt(section, n), and forwards the layout writers below.
// Layout writers (persisted with Config.set): moveWidget(id, section, index),
// moveEntry(fromSection, fromIndex, toSection, toIndex), removeEntry(section, index),
// setWidgetSetting(id, key, value), setPosition(p), setBackground(b), cycleBackground(),
// restoreDefaults().
//
// IPC target "bar" (qs -c mercury ipc call bar <fn> ...):
//   toggle, show, hide, status (JSON), position <p|"">, background <none|glassy|opaque|cycle|"">,
//   move <id> <section> <index>, set <id> <key> <json>, defaults,
//   openPanel <id>, closePanel, togglePanel <id>, togglePanelAt <section> <n>
//   (panel calls act on the bar of the focused output only).
Scope {
  id: root

  // The Menu instance from shell.qml; its toggle() opens the launcher.
  property var launcherWindow: null

  readonly property var sectionNames: ["left", "centerBegin", "center", "centerEnd", "right", "tray"]
  readonly property var centerSections: ["centerBegin", "center", "centerEnd"]
  readonly property var backgrounds: ["none", "glassy", "opaque"]

  readonly property string position: root.normalizePosition(Config.get("bar.position", "top"))
  readonly property bool vertical: root.position === "left" || root.position === "right"
  readonly property string background: root.normalizeBackground(Config.get("bar.background", "none"))
  readonly property bool hidden: Toggles.isOn("bar-off")
  readonly property var layout: root.normalizeLayout(Config.get("bar.layout", null))
  readonly property int horizontalThickness: Config.get("bar.height", Theme.barHeight)
  readonly property int thickness: root.vertical
    ? Config.get("bar.verticalWidth", root.horizontalThickness + 4)
    : root.horizontalThickness
  readonly property color fill: root.background === "opaque" ? Theme.background
    : root.background === "glassy" ? Util.alpha(Theme.background, Math.min(Theme.background.a, 0.35))
    : "transparent"

  // Live bar windows, one per screen.
  property var windows: []

  // --- normalising -------------------------------------------------------------

  function normalizePosition(value) {
    var p = String(value || "").trim()
    return /^(top|bottom|left|right)$/.test(p) ? p : "top"
  }

  function normalizeBackground(value) {
    var b = String(value || "").trim()
    if (b === "transparent" || b === "clear") return "none"
    return root.backgrounds.indexOf(b) !== -1 ? b : "none"
  }

  function entryId(entry) {
    if (typeof entry === "string") return entry
    if (entry && typeof entry === "object" && !Array.isArray(entry) && entry.id !== undefined && entry.id !== null)
      return String(entry.id)
    return ""
  }

  // Every section as a list of { id, ...settings } objects; unknown sections are dropped.
  function normalizeLayout(layout) {
    var src = layout && typeof layout === "object" && !Array.isArray(layout) ? layout : {}
    var out = {}
    for (let s = 0; s < root.sectionNames.length; s++) {
      let name = root.sectionNames[s]
      let list = Array.isArray(src[name]) ? src[name] : []
      let entries = []
      for (let i = 0; i < list.length; i++) {
        let id = root.entryId(list[i])
        if (id === "") continue
        let entry = { id: id }
        if (typeof list[i] === "object") {
          for (let key in list[i]) {
            if (key !== "id") entry[key] = list[i][key]
          }
        }
        entries.push(entry)
      }
      out[name] = entries
    }
    return out
  }

  function entries(section) {
    var list = root.layout[section]
    return Array.isArray(list) ? list : []
  }

  // --- layout writes -----------------------------------------------------------

  function copyLayout() {
    return JSON.parse(JSON.stringify(root.layout))
  }

  function writeLayout(next) {
    Config.set("bar.layout", next)
  }

  function findEntry(layout, id) {
    for (let s = 0; s < root.sectionNames.length; s++) {
      let list = layout[root.sectionNames[s]]
      for (let i = 0; i < list.length; i++) {
        if (list[i].id === id) return { section: root.sectionNames[s], index: i }
      }
    }
    return null
  }

  // Moves the first widget with `id` to `section` at `index` (clamped). A widget not on
  // the bar yet is added there. Returns "" or an error message.
  function moveWidget(id, section, index) {
    id = String(id)
    if (id === "") return "missing widget id"
    if (root.sectionNames.indexOf(section) === -1) return "unknown section: " + section
    var next = root.copyLayout()
    var at = root.findEntry(next, id)
    var entry = { id: id }
    if (at) entry = next[at.section].splice(at.index, 1)[0]
    var list = next[section]
    var i = Math.max(0, Math.min(Math.round(Number(index) || 0), list.length))
    list.splice(i, 0, entry)
    root.writeLayout(next)
    return ""
  }

  function moveEntry(fromSection, fromIndex, toSection, toIndex) {
    if (root.sectionNames.indexOf(fromSection) === -1 || root.sectionNames.indexOf(toSection) === -1) return
    var next = root.copyLayout()
    if (fromIndex < 0 || fromIndex >= next[fromSection].length) return
    var entry = next[fromSection].splice(fromIndex, 1)[0]
    var list = next[toSection]
    list.splice(Math.max(0, Math.min(toIndex, list.length)), 0, entry)
    root.writeLayout(next)
  }

  function removeEntry(section, index) {
    if (root.sectionNames.indexOf(section) === -1) return
    var next = root.copyLayout()
    if (index < 0 || index >= next[section].length) return
    next[section].splice(index, 1)
    root.writeLayout(next)
  }

  // Sets one setting on the first widget with `id`. Returns "" or an error message.
  function setWidgetSetting(id, key, value) {
    if (key === "" || key === "id") return "bad key: " + key
    var next = root.copyLayout()
    var at = root.findEntry(next, String(id))
    if (!at) return "not on the bar: " + id
    if (value === undefined || value === null) delete next[at.section][at.index][key]
    else next[at.section][at.index][key] = value
    root.writeLayout(next)
    return ""
  }

  function setPosition(p) {
    Config.set("bar.position", root.normalizePosition(p))
  }

  function setBackground(b) {
    Config.set("bar.background", root.normalizeBackground(b))
  }

  // none -> glassy -> opaque -> none.
  function cycleBackground() {
    var i = root.backgrounds.indexOf(root.background)
    root.setBackground(root.backgrounds[(i + 1) % root.backgrounds.length])
  }

  function restoreDefaults() {
    Config.unset("bar.layout")
    Config.unset("bar.position")
    Config.unset("bar.background")
  }

  // --- windows and panels --------------------------------------------------------

  function addWindow(w) {
    if (root.windows.indexOf(w) < 0) root.windows = root.windows.concat([w])
  }

  function removeWindow(w) {
    root.windows = root.windows.filter(function(x) { return x !== w })
  }

  // The bar on the focused output, else the first one.
  function focusedWindow() {
    for (let i = 0; i < root.windows.length; i++) {
      let w = root.windows[i]
      if (w.screen && w.screen.name === Niri.focusedOutput) return w
    }
    return root.windows.length > 0 ? root.windows[0] : null
  }

  // Panel tabbing and positional hotkeys take the center as one region.
  function navigationRegions(section) {
    return root.centerSections.indexOf(section) !== -1 ? root.centerSections.slice() : [String(section)]
  }

  // { section, index } of the WidgetSlot holding a panel's chip, or null.
  function slotOf(panel) {
    for (let it = panel ? panel.anchorItem : null; it; it = it.parent) {
      if (it.isBarSlot === true) return { section: it.section, index: it.slotIndex }
    }
    return null
  }

  // Panels on window `w` whose chips are showing, in bar order, limited to `regions`
  // (a list of section names) when given.
  function orderedPanels(w, regions) {
    var list = []
    var shown = PanelRegistry.panelsOn(w)
    for (let i = 0; i < shown.length; i++) {
      let at = root.slotOf(shown[i])
      if (!at) continue
      if (regions && regions.indexOf(at.section) === -1) continue
      list.push({ panel: shown[i], section: root.sectionNames.indexOf(at.section), index: at.index, order: i })
    }
    list.sort(function(a, b) {
      return (a.section - b.section) || (a.index - b.index) || (a.order - b.order)
    })
    return list.map(function(x) { return x.panel })
  }

  // Tab / Shift+Tab inside an open panel: the next panel in the same region, or along
  // the whole bar when the region has only this one.
  function cyclePanel(w, panelId, step) {
    var current = PanelRegistry.find(panelId, w)
    var at = root.slotOf(current)
    var list = at ? root.orderedPanels(w, root.navigationRegions(at.section)) : []
    if (list.length < 2) list = root.orderedPanels(w, null)
    if (list.length < 2) return
    var i = list.indexOf(current)
    var next = list[((i < 0 ? 0 : i + (step < 0 ? -1 : 1)) % list.length + list.length) % list.length]
    if (next && next !== current) next.open()
  }

  // The n-th (1-based) panel showing in `section` (the center counts as one region).
  function togglePanelAt(w, section, n) {
    if (!w) return
    var list = root.orderedPanels(w, root.navigationRegions(section))
    var p = list[Math.round(Number(n)) - 1]
    if (p) p.toggle()
  }

  function openPanel(id) {
    var w = root.focusedWindow()
    var p = w ? PanelRegistry.find(id, w) : null
    if (p) p.open()
  }

  function togglePanel(id) {
    var w = root.focusedWindow()
    var p = w ? PanelRegistry.find(id, w) : null
    if (p) p.toggle()
  }

  function closePanel() {
    var w = root.focusedWindow()
    if (w) w.activePanel = ""
  }

  IpcHandler {
    target: "bar"

    function toggle(): void {
      Toggles.toggle("bar-off")
    }

    function show(): void {
      Toggles.set("bar-off", false)
    }

    function hide(): void {
      Toggles.set("bar-off", true)
    }

    function status(): string {
      return JSON.stringify({ position: root.position, background: root.background, hidden: root.hidden, layout: root.layout })
    }

    // Prints the position; with an argument, sets it first.
    function position(p: string): string {
      if (p !== "") {
        if (!/^(top|bottom|left|right)$/.test(p)) return "error: position must be top, bottom, left or right"
        root.setPosition(p)
      }
      return root.normalizePosition(Config.get("bar.position", "top"))
    }

    // Prints the background; with an argument (or "cycle"), sets it first.
    function background(b: string): string {
      if (b === "cycle") root.cycleBackground()
      else if (b !== "") {
        if (root.backgrounds.indexOf(b) === -1) return "error: background must be none, glassy, opaque or cycle"
        root.setBackground(b)
      }
      return root.normalizeBackground(Config.get("bar.background", "none"))
    }

    function move(id: string, section: string, index: int): string {
      var err = root.moveWidget(id, section, index)
      return err === "" ? "ok" : "error: " + err
    }

    // `value` is JSON ("\"HH:mm\"", 5, true, null to remove); text that is not JSON is
    // taken as a plain string.
    function set(id: string, key: string, value: string): string {
      var parsed
      try {
        parsed = JSON.parse(value)
      } catch (e) {
        parsed = value
      }
      var err = root.setWidgetSetting(id, key, parsed)
      return err === "" ? "ok" : "error: " + err
    }

    function defaults(): void {
      root.restoreDefaults()
    }

    function openPanel(id: string): void {
      root.openPanel(id)
    }

    function closePanel(): void {
      root.closePanel()
    }

    function togglePanel(id: string): void {
      root.togglePanel(id)
    }

    function togglePanelAt(section: string, n: int): void {
      root.togglePanelAt(root.focusedWindow(), section, n)
    }
  }

  // One section: a row (horizontal bar) or column (vertical bar) of WidgetSlots. The
  // model only changes when this section's entries do, so editing one section does not
  // rebuild the widgets in the others.
  component Section: Grid {
    id: sectionGrid

    property string name: ""
    property var barWindow: null
    property var model: []
    readonly property int count: repeater.count
    readonly property string modelKey: sectionGrid.barWindow ? JSON.stringify(sectionGrid.barWindow.entries(sectionGrid.name)) : "[]"

    onModelKeyChanged: {
      var next = JSON.parse(sectionGrid.modelKey)
      if (JSON.stringify(sectionGrid.model) !== sectionGrid.modelKey) sectionGrid.model = next
    }
    Component.onCompleted: sectionGrid.model = JSON.parse(sectionGrid.modelKey)

    columns: sectionGrid.barWindow && sectionGrid.barWindow.vertical ? 1 : Math.max(1, repeater.count)
    rowSpacing: sectionGrid.barWindow ? sectionGrid.barWindow.spacing : 0
    columnSpacing: sectionGrid.barWindow ? sectionGrid.barWindow.spacing : 0
    horizontalItemAlignment: Grid.AlignHCenter
    verticalItemAlignment: Grid.AlignVCenter

    Repeater {
      id: repeater
      model: sectionGrid.model

      delegate: WidgetSlot {
        required property var modelData
        required property int index
        entry: modelData
        slotIndex: index
        section: sectionGrid.name
        ownerBar: sectionGrid.barWindow
      }
    }
  }

  // --- glass backdrop ------------------------------------------------------------
  // A glassy bar is tinted and blurred on its own surface ("mercury-bar-glass", on the
  // Bottom layer, under the bar). niri blurs it through the layer-rule in
  // niri/mercury.kdl. The bar's own surface never carries the blur, so a clear bar
  // stays clear.
  Variants {
    model: root.background === "glassy" && !root.hidden ? Quickshell.screens : []

    delegate: PanelWindow {
      required property var modelData

      screen: modelData
      anchors {
        top: root.position !== "bottom"
        bottom: root.position !== "top"
        left: root.position !== "right"
        right: root.position !== "left"
      }
      implicitWidth: root.thickness
      implicitHeight: root.thickness
      exclusionMode: ExclusionMode.Ignore
      color: root.fill
      mask: Region {}
      WlrLayershell.namespace: "mercury-bar-glass"
      WlrLayershell.layer: WlrLayer.Bottom
      WlrLayershell.keyboardFocus: WlrKeyboardFocus.None
    }
  }

  // --- mist behind a clear bar ----------------------------------------------------
  // A soft Theme.background haze along the bar's edge, so text stays readable over a bright
  // wallpaper. Only with the clear background and Config "bar.mist" (default true). It sits on
  // the Bottom layer, so it softens the wallpaper and never windows, and ignores input.
  readonly property bool mistWanted: root.background === "none" && !root.hidden
    && Config.get("bar.mist", true) !== false
  property real mistLevel: root.mistWanted ? 1 : 0
  Behavior on mistLevel { NumberAnimation { duration: UiStyle.duration(200); easing.type: Easing.OutCubic } }

  Variants {
    model: root.mistWanted || root.mistLevel > 0 ? Quickshell.screens : []

    delegate: PanelWindow {
      required property var modelData

      screen: modelData
      anchors {
        top: root.position === "top" || root.vertical
        bottom: root.position === "bottom" || root.vertical
        left: root.position === "left" || !root.vertical
        right: root.position === "right" || !root.vertical
      }
      implicitWidth: root.vertical ? Math.round(root.thickness * 1.5) : 0
      implicitHeight: root.vertical ? 0 : Math.round(root.thickness * 1.5)
      exclusionMode: ExclusionMode.Ignore
      color: "transparent"
      mask: Region {}
      WlrLayershell.namespace: "mercury-bar-mist"
      WlrLayershell.layer: WlrLayer.Bottom
      WlrLayershell.keyboardFocus: WlrKeyboardFocus.None

      EdgeMist {
        anchors.fill: parent
        opacity: root.mistLevel
        tint: Theme.background
        edge: root.position
      }
    }
  }

  // --- the bars ------------------------------------------------------------------
  Variants {
    model: Quickshell.screens

    delegate: PanelWindow {
      id: bar

      required property var modelData
      readonly property var barRoot: root
      readonly property var launcherWindow: root.launcherWindow
      // Name of the open panel ("audio", "network", ...), or "" for none.
      property string activePanel: ""
      readonly property string position: root.position
      readonly property bool vertical: root.vertical
      readonly property int thickness: root.thickness
      readonly property string background: root.background
      readonly property var layout: root.layout
      readonly property int spacing: UiStyle.gapMd
      readonly property alias dragLayer: dragLayer

      function entries(section) { return root.entries(section) }
      function cyclePanel(panelId, step) { root.cyclePanel(bar, panelId, step) }
      function togglePanelAt(section, n) { root.togglePanelAt(bar, section, n) }
      function moveWidget(id, section, index) { return root.moveWidget(id, section, index) }
      function moveEntry(fs, fi, ts, ti) { root.moveEntry(fs, fi, ts, ti) }
      function removeEntry(section, index) { root.removeEntry(section, index) }
      function setWidgetSetting(id, key, value) { return root.setWidgetSetting(id, key, value) }
      function setPosition(p) { root.setPosition(p) }
      function setBackground(b) { root.setBackground(b) }
      function cycleBackground() { root.cycleBackground() }

      screen: bar.modelData
      visible: !root.hidden
      onVisibleChanged: if (!bar.visible) bar.activePanel = ""

      anchors {
        top: root.position !== "bottom"
        bottom: root.position !== "top"
        left: root.position !== "right"
        right: root.position !== "left"
      }
      implicitWidth: root.thickness
      implicitHeight: root.thickness
      exclusiveZone: root.thickness
      color: "transparent"
      WlrLayershell.namespace: "mercury-bar"
      WlrLayershell.layer: WlrLayer.Top

      Component.onCompleted: root.addWindow(bar)
      Component.onDestruction: root.removeWindow(bar)

      Rectangle {
        anchors.fill: parent
        // Glassy is tinted on the backdrop surface beneath, so it is not tinted twice.
        color: root.background === "opaque" ? root.fill : "transparent"
        Behavior on color {
          ColorAnimation { duration: UiStyle.duration(200) }
        }
      }

      // Empty bar space: double-click cycles the background. Widgets sit above it.
      MouseArea {
        anchors.fill: parent
        acceptedButtons: Qt.LeftButton
        onDoubleClicked: root.cycleBackground()
      }

      Item {
        id: strip
        anchors.fill: parent

        readonly property int edgeMargin: UiStyle.gapMd

        Section {
          id: leftSection
          barWindow: bar
          name: "left"
          x: bar.vertical ? 0 : strip.edgeMargin
          y: bar.vertical ? strip.edgeMargin : 0
        }

        Section {
          id: rightSection
          barWindow: bar
          name: "right"
          x: bar.vertical ? 0 : strip.width - width - strip.edgeMargin
          y: bar.vertical ? strip.height - height - strip.edgeMargin : 0
        }

        Section {
          id: centerSection
          barWindow: bar
          name: "center"
          x: bar.vertical ? 0 : Math.round((strip.width - width) / 2)
          y: bar.vertical ? Math.round((strip.height - height) / 2) : 0
        }

        // centerBegin and centerEnd hang off the center box; a gap only where both sides
        // have something, so an empty center lets them meet in the middle.
        Section {
          id: beginSection
          barWindow: bar
          name: "centerBegin"
          readonly property int gap: centerSection.count > 0 && count > 0 ? bar.spacing : 0
          x: bar.vertical ? 0 : centerSection.x - width - gap
          y: bar.vertical ? centerSection.y - height - gap : 0
        }

        Section {
          id: endSection
          barWindow: bar
          name: "centerEnd"
          readonly property int gap: centerSection.count > 0 && count > 0 ? bar.spacing : 0
          x: bar.vertical ? 0 : centerSection.x + centerSection.width + gap
          y: bar.vertical ? centerSection.y + centerSection.height + gap : 0
        }
      }

      // Drag-rearrange and bar move. Takes no clicks until a press moves past the threshold.
      BarDragLayer {
        id: dragLayer
        ownerBar: bar
        anchors.fill: parent
        z: 10
      }
    }
  }
}
