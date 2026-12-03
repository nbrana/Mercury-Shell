// Drag-rearrange for one bar window (port of the widget and bar drags in
// omarchy/shell/plugins/bar/Bar.qml). Lies over the whole bar and takes no clicks: a
// single DragHandler only takes over a press once it has moved past the threshold,
// so clicks, double clicks, hover and the wheel still reach the widgets and Bar.qml.
//   Drag a widget      a ghost follows the pointer and a line marks where it will land:
//                      beside another widget, into an empty section, into the center box
//                      (outlined while dragging), or onto the tray (its drawer opens and
//                      the widget joins the `tray` section). Pull it well off the bar
//                      (into the screen) and the ghost turns red: letting go there
//                      removes the widget from the layout (`bar defaults` restores it).
//                      Writes go through bar.moveEntry / bar.removeEntry (Config.set).
//   Drag empty space   moves the bar: the screen edge nearest the pointer (split along
//                      the screen's diagonals) lights up, and letting go there calls
//                      bar.setPosition(edge).
// API: ownerBar (the bar PanelWindow: vertical, position, thickness, layout, screen,
//   moveEntry, removeEntry, setPosition, contentItem), dragging (a widget drag is in
//   progress; the tray opens its drawer on it), moving (a bar move is in progress),
//   enabled (false switches both drags off; Config `bar.dragEnabled`, default true).
// Bar.qml places one over its strip: `BarDragLayer { id: dragLayer; ownerBar: bar;
//   anchors.fill: parent; z: 10 }`, and exposes it as `bar.dragLayer`.

pragma ComponentBehavior: Bound

import QtQuick
import Quickshell
import Quickshell.Wayland
import qs.Commons
import qs.Ui

Item {
  id: root

  property var ownerBar: null
  readonly property bool vertical: !!root.ownerBar && root.ownerBar.vertical === true
  readonly property var sectionNames: ["left", "centerBegin", "center", "centerEnd", "right", "tray"]

  property string mode: ""
  readonly property bool dragging: root.mode === "widget"
  readonly property bool moving: root.mode === "bar"

  // Widget drag state.
  property Item sourceSlot: null
  property string fromSection: ""
  property int fromIndex: -1
  property point pressOffset: Qt.point(0, 0)
  property point pointer: Qt.point(0, 0)
  property var target: null          // { section, index, pos } or null
  property bool removeArmed: false
  property string layoutKey: ""
  readonly property real removeDistance: UiStyle.space(48)

  // Bar move state.
  property string edgeCandidate: ""

  objectName: "mercuryBarDragLayer"
  enabled: Config.get("bar.dragEnabled", true) !== false

  // --- finding things on the bar -------------------------------------------------

  function walk(item, out) {
    if (!item || item === root) return
    var kids = item.children
    for (let i = 0; i < kids.length; i++) {
      let kid = kids[i]
      if (!kid || kid === root) continue
      if (kid.isBarSlot === true) out.slots.push(kid)
      else if (kid.isTrayWidget === true) out.trays.push(kid)
      else if (kid.barWindow !== undefined && typeof kid.name === "string" && root.sectionNames.indexOf(kid.name) !== -1) out.sections[kid.name] = kid
      root.walk(kid, out)
    }
  }

  function scan() {
    var out = { slots: [], trays: [], sections: {} }
    if (root.ownerBar && root.ownerBar.contentItem) root.walk(root.ownerBar.contentItem, out)
    return out
  }

  function rectOf(item) {
    var p = item.mapToItem(root, 0, 0)
    return Qt.rect(p.x, p.y, item.width, item.height)
  }

  function contains(r, p) {
    return p.x >= r.x && p.x < r.x + r.width && p.y >= r.y && p.y < r.y + r.height
  }

  function along(p) {
    return root.vertical ? p.y : p.x
  }

  // Shown on screen: visible all the way up (a slot in a closed tray drawer is not).
  function shown(item) {
    for (let it = item; it; it = it.parent) {
      if (!it.visible || it.opacity === 0) return false
    }
    return true
  }

  // The innermost slot under `p` (a tray-section slot sits inside the tray's slot).
  function slotAt(found, p) {
    var best = null
    for (let i = 0; i < found.slots.length; i++) {
      let s = found.slots[i]
      if (s.width <= 0 || s.height <= 0 || !root.shown(s)) continue
      let r = root.rectOf(s)
      if (!root.contains(r, p)) continue
      if (!best || r.width * r.height < best.area) best = { slot: s, area: r.width * r.height }
    }
    return best ? best.slot : null
  }

  // Every place the dragged widget could land: { section, index, pos } where index is
  // its index after it leaves its own place.
  function candidates(found, includeTray) {
    var out = []
    for (let s = 0; s < root.sectionNames.length; s++) {
      let name = root.sectionNames[s]
      if (name === "tray" && !includeTray) continue
      let list = []
      for (let i = 0; i < found.slots.length; i++) {
        let slot = found.slots[i]
        if (slot === root.sourceSlot || slot.section !== name) continue
        if (name === "tray" && !root.shown(slot)) continue
        let r = root.rectOf(slot)
        let idx = slot.slotIndex - (name === root.fromSection && slot.slotIndex > root.fromIndex ? 1 : 0)
        list.push({ index: idx, start: root.vertical ? r.y : r.x, end: root.vertical ? r.y + r.height : r.x + r.width })
      }
      list.sort(function(a, b) { return a.index - b.index })
      if (list.length === 0) {
        let sec = found.sections[name]
        let pos = 0
        if (name === "tray") {
          if (found.trays.length === 0) continue
          let tr = root.rectOf(found.trays[0])
          pos = root.vertical ? tr.y + tr.height / 2 : tr.x + tr.width / 2
        } else if (sec) {
          let sr = root.rectOf(sec)
          let start = root.vertical ? sr.y : sr.x
          let len = root.vertical ? sr.height : sr.width
          pos = name === "centerBegin" ? start + len : name === "center" ? start + len / 2 : start
        } else continue
        out.push({ section: name, index: 0, pos: pos })
        continue
      }
      for (let k = 0; k < list.length; k++) {
        let before = k === 0 ? list[k].start : (list[k - 1].end + list[k].start) / 2
        out.push({ section: name, index: list[k].index, pos: before })
      }
      let last = list[list.length - 1]
      out.push({ section: name, index: last.index + 1, pos: last.end })
    }
    return out
  }

  function computeTarget(p) {
    var found = root.scan()
    var overTray = false
    for (let t = 0; t < found.trays.length; t++) {
      if (root.contains(root.rectOf(found.trays[t]), p)) overTray = true
    }
    var list = root.candidates(found, overTray)
    if (overTray) list = list.filter(function(c) { return c.section === "tray" })
    var best = null
    var at = root.along(p)
    for (let i = 0; i < list.length; i++) {
      let d = Math.abs(list[i].pos - at)
      if (!best || d < best.d) best = { d: d, c: list[i] }
    }
    return best ? best.c : null
  }

  // How far `p` is past the bar's inner edge, into the screen.
  function offBarDistance(p) {
    var pos = root.ownerBar ? String(root.ownerBar.position) : "top"
    if (pos === "bottom") return -p.y
    if (pos === "left") return p.x - root.width
    if (pos === "right") return -p.x
    return p.y - root.height
  }

  // --- widget drag ---------------------------------------------------------------

  function beginWidget(slot, press) {
    var r = root.rectOf(slot)
    root.sourceSlot = slot
    root.fromSection = String(slot.section)
    root.fromIndex = slot.slotIndex
    root.pressOffset = Qt.point(press.x - r.x, press.y - r.y)
    root.layoutKey = JSON.stringify(root.ownerBar ? root.ownerBar.layout : null)
    root.mode = "widget"
  }

  function updateWidget(p) {
    if (!root.sourceSlot) {
      root.cancel()
      return
    }
    root.pointer = p
    root.removeArmed = root.offBarDistance(p) > root.removeDistance
    root.target = root.removeArmed ? null : root.computeTarget(p)
  }

  function finishWidget() {
    var b = root.ownerBar
    var from = root.fromSection
    var fromIndex = root.fromIndex
    var t = root.target
    var remove = root.removeArmed
    var alive = !!root.sourceSlot
    root.cancel()
    if (!alive || !b) return
    if (remove) {
      if (typeof b.removeEntry === "function") b.removeEntry(from, fromIndex)
      return
    }
    if (!t || (t.section === from && t.index === fromIndex)) return
    if (typeof b.moveEntry === "function") b.moveEntry(from, fromIndex, t.section, t.index)
  }

  // --- bar move ------------------------------------------------------------------

  function screenPoint(p) {
    var b = root.ownerBar
    var x = p.x
    var y = p.y
    if (b && b.screen) {
      if (b.position === "bottom") y += Math.max(0, b.screen.height - root.height)
      else if (b.position === "right") x += Math.max(0, b.screen.width - root.width)
    }
    return Qt.point(x, y)
  }

  // Split along the diagonals in normalised space, so wide screens do not favour sides.
  function nearestEdge(sp) {
    var sc = root.ownerBar ? root.ownerBar.screen : null
    var nx = sc && sc.width > 0 ? Util.clamp(sp.x / sc.width, 0, 1) : 0.5
    var ny = sc && sc.height > 0 ? Util.clamp(sp.y / sc.height, 0, 1) : 0.5
    var edge = "top"
    var best = ny
    if (1 - ny < best) { edge = "bottom"; best = 1 - ny }
    if (nx < best) { edge = "left"; best = nx }
    if (1 - nx < best) { edge = "right"; best = 1 - nx }
    return edge
  }

  function finishBar() {
    var edge = root.edgeCandidate
    var b = root.ownerBar
    root.cancel()
    if (b && edge !== "" && edge !== String(b.position) && typeof b.setPosition === "function") b.setPosition(edge)
  }

  // --- shared --------------------------------------------------------------------

  function cancel() {
    root.mode = ""
    root.sourceSlot = null
    root.fromSection = ""
    root.fromIndex = -1
    root.target = null
    root.removeArmed = false
    root.edgeCandidate = ""
  }

  function begin() {
    var press = dragHandler.centroid.pressPosition
    var slot = root.slotAt(root.scan(), press)
    if (slot && slot.section !== "" && root.sectionNames.indexOf(slot.section) !== -1) root.beginWidget(slot, press)
    else {
      root.mode = "bar"
      root.edgeCandidate = root.ownerBar ? String(root.ownerBar.position) : ""
    }
    root.update()
  }

  function update() {
    var p = dragHandler.centroid.position
    if (root.mode === "widget") root.updateWidget(p)
    else if (root.mode === "bar") root.edgeCandidate = root.nearestEdge(root.screenPoint(p))
  }

  function finish() {
    if (root.mode === "widget") root.finishWidget()
    else if (root.mode === "bar") root.finishBar()
    else root.cancel()
  }

  // A layout written from elsewhere mid-drag leaves the indices stale: let go.
  Connections {
    target: root.ownerBar
    ignoreUnknownSignals: true
    function onLayoutChanged() {
      if (root.mode === "widget" && JSON.stringify(root.ownerBar.layout) !== root.layoutKey) root.cancel()
    }
  }

  DragHandler {
    id: dragHandler
    target: null
    acceptedButtons: Qt.LeftButton
    dragThreshold: UiStyle.space(8)
    cursorShape: root.mode === "bar" ? Qt.SizeAllCursor : Qt.ClosedHandCursor
    onActiveChanged: {
      if (dragHandler.active) root.begin()
      else root.finish()
    }
    onCentroidChanged: if (dragHandler.active) root.update()
    onCanceled: root.cancel()
  }

  // --- visuals -------------------------------------------------------------------

  // The dragged widget's own place.
  Rectangle {
    readonly property rect r: root.sourceSlot && root.dragging ? root.rectOf(root.sourceSlot) : Qt.rect(0, 0, 0, 0)
    visible: root.dragging && !!root.sourceSlot
    x: r.x
    y: r.y
    width: r.width
    height: r.height
    radius: 4
    color: "transparent"
    border.width: 1
    border.color: Util.alpha(Theme.foreground, 0.35)
  }

  // The center box, outlined while a widget is dragged (a line when it is empty).
  Rectangle {
    id: centerOutline
    readonly property var section: root.dragging ? root.scan().sections["center"] : null
    readonly property rect r: centerOutline.section ? root.rectOf(centerOutline.section) : Qt.rect(0, 0, 0, 0)
    visible: root.dragging && !!centerOutline.section
    x: root.vertical ? UiStyle.space(3) : r.x - UiStyle.space(2)
    y: root.vertical ? r.y - UiStyle.space(2) : UiStyle.space(3)
    width: root.vertical ? root.width - UiStyle.space(6) : Math.max(1, r.width + UiStyle.space(4))
    height: root.vertical ? Math.max(1, r.height + UiStyle.space(4)) : root.height - UiStyle.space(6)
    radius: 4
    color: "transparent"
    border.width: 1
    border.color: root.target && root.target.section === "center" ? Theme.accent : Util.alpha(Theme.foreground, 0.4)
  }

  // Where the widget will land.
  Rectangle {
    visible: root.dragging && !!root.target
    readonly property real pos: root.target ? root.target.pos : 0
    x: root.vertical ? UiStyle.space(4) : Math.round(pos - width / 2)
    y: root.vertical ? Math.round(pos - height / 2) : UiStyle.space(4)
    width: root.vertical ? root.width - UiStyle.space(8) : 2
    height: root.vertical ? 2 : root.height - UiStyle.space(8)
    radius: 1
    color: Theme.accent
  }

  // The ghost: a live copy of the widget under the pointer.
  Rectangle {
    id: ghost
    visible: root.dragging && !!root.sourceSlot
    x: root.pointer.x - root.pressOffset.x
    y: root.pointer.y - root.pressOffset.y
    width: root.sourceSlot ? root.sourceSlot.width : 0
    height: root.sourceSlot ? root.sourceSlot.height : 0
    radius: 4
    color: root.removeArmed ? Util.alpha(Theme.urgent, 0.35) : Util.alpha(Theme.surface, 0.85)
    border.width: 1
    border.color: root.removeArmed ? Theme.urgent : Theme.accent

    ShaderEffectSource {
      anchors.fill: parent
      sourceItem: ghost.visible ? root.sourceSlot : null
      live: true
      hideSource: false
      opacity: root.removeArmed ? 0.4 : 0.9
    }
  }

  // Bar move: the candidate edge lights up across the screen.
  LazyLoader {
    active: root.moving

    PanelWindow {
      screen: root.ownerBar && root.ownerBar.screen ? root.ownerBar.screen : null
      color: "transparent"
      exclusionMode: ExclusionMode.Ignore
      anchors {
        top: true
        bottom: true
        left: true
        right: true
      }
      // Visual only: an empty input region never steals the drag's pointer grab.
      mask: Region {}
      WlrLayershell.namespace: "mercury-bar-move"
      WlrLayershell.layer: WlrLayer.Overlay
      WlrLayershell.keyboardFocus: WlrKeyboardFocus.None

      Repeater {
        model: ["top", "bottom", "left", "right"]

        Rectangle {
          id: slab
          required property string modelData
          readonly property bool side: slab.modelData === "left" || slab.modelData === "right"
          readonly property int size: root.ownerBar && root.ownerBar.thickness ? root.ownerBar.thickness : Theme.barHeight

          x: slab.modelData === "right" ? parent.width - slab.size : 0
          y: slab.modelData === "bottom" ? parent.height - slab.size : 0
          width: slab.side ? slab.size : parent.width
          height: slab.side ? parent.height : slab.size
          color: Util.alpha(Theme.background, 0.7)
          border.width: 1
          border.color: Theme.accent
          opacity: root.edgeCandidate === slab.modelData ? 1 : 0
          visible: opacity > 0

          Behavior on opacity {
            NumberAnimation { duration: UiStyle.duration(140); easing.type: Easing.OutCubic }
          }

          Text {
            anchors.centerIn: parent
            visible: !!root.ownerBar && root.edgeCandidate !== String(root.ownerBar.position)
            text: "Move the bar here"
            rotation: slab.side ? 90 : 0
            color: Theme.foreground
            font.family: Theme.fontFamily
            font.pixelSize: UiStyle.fontSmall
          }
        }
      }
    }
  }
}
