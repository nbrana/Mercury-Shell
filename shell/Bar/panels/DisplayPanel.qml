pragma ComponentBehavior: Bound

import QtQuick
import Quickshell
import qs.Commons
import qs.Services
import qs.Ui as Ui
import "."
import "DisplayPanelModel.js" as Model

// Display panel (id "display"), for the display chip. Port of omarchy/shell/plugins/panels/
// monitor on niri. Each open starts on the focused display; with several, a picker in the
// hero shows another. Rows, top to bottom:
//   BRIGHTNESS   the shown display's level: brightnessctl for the built-in backlight, ddcutil
//                (DDC/CI) for external monitors (bin/mercury-display-brightness). Shows an
//                "install" note when the tool is missing.
//   TEXT SIZE    one size for the whole desktop: the shell, GTK and the terminals
//                (bin/mercury-display-text-size; saved as display.textSize).
//   SCALE, RESOLUTION, REFRESH RATE, ROTATION   pills for the shown display.
//   LAYOUT       Mirror / Extend (wl-mirror shows the built-in display on every external one,
//                bin/mercury-display-mirror) and the arrangement map: drag a display to move
//                it, it snaps to the others' edges.
// Every change applies at once through `niri msg output` and is saved through
// bin/mercury-monitor-set (bin/mercury-display-apply), one command at a time.
// Keys (besides the panel's): h/l on the map move the shown display left/right of the rest,
// Shift+J/K below/above; r jumps to the rotation row; [ and ] show the previous/next display.
PanelPopup {
  id: panel

  panelId: "display"
  implicitWidth: Ui.UiStyle.space(390)

  readonly property string binDir: Quickshell.shellDir + "/../bin"

  property var displays: []
  property string displaysShape: ""
  property var brightnessLevels: ({})
  property var brightnessTools: ({ brightnessctl: true, ddcutil: true })
  property string selectedName: ""
  property var mirror: ({ available: false, on: false, source: "", targets: [], missing: "" })
  property string pendingMirror: ""
  property string notice: ""

  // ---- the shown display ----

  readonly property var enabledDisplays: panel.displays.filter(function(d) { return d.enabled })

  readonly property var current: {
    var list = panel.enabledDisplays
    var fallback = null
    for (let i = 0; i < list.length; i++) {
      if (list[i].name === panel.selectedName) return list[i]
      if (list[i].name === Niri.focusedOutput && !fallback) fallback = list[i]
    }
    return fallback || (list.length > 0 ? list[0] : null)
  }
  readonly property int currentBrightness: {
    if (!panel.current) return -1
    var level = panel.brightnessLevels[panel.current.name]
    return level === undefined || level === null ? -1 : level
  }
  readonly property var scales: panel.current ? Model.scaleOptions(panel.current.width, panel.current.height) : []
  readonly property var resolutions: {
    if (!panel.current) return []
    var list = Model.resolutionOptions(panel.current.availableModes, panel.current.width, panel.current.height)
    return list.length > 1 ? list : []
  }
  readonly property var refreshes: panel.current ? Model.refreshOptions(panel.current.availableModes, panel.current.width, panel.current.height) : []

  // ---- layout ----

  readonly property var layoutRects: panel.enabledDisplays.map(Model.logicalRect)
  // A moved display stays where it was put until the read after the move catches up.
  property var pendingRects: null
  readonly property var shownRects: panel.pendingRects || panel.layoutRects
  readonly property bool layoutMovable: panel.layoutRects.length > 1
  readonly property bool hasExternal: {
    for (let i = 0; i < panel.enabledDisplays.length; i++) if (!panel.enabledDisplays[i].builtIn) return true
    return false
  }
  readonly property bool mirrorEnabled: panel.pendingMirror !== "" ? panel.pendingMirror === "on" : panel.mirror.on === true
  readonly property var mirrorTargets: {
    var map = {}
    var targets = panel.mirror.targets || []
    for (let i = 0; i < targets.length; i++) map[targets[i]] = panel.mirror.source
    return map
  }

  // ---- text size ----

  readonly property var textSizeStops: [10, 11, 12, 13, 14, 16, 18, 20]
  readonly property int textSize: Number(Config.get("display.textSize", 13)) || 13
  property int textPreviewIndex: -1
  property int pendingTextSize: -1
  property bool textBusy: false

  function nearestTextStop(px) {
    var best = 0
    for (let i = 0; i < panel.textSizeStops.length; i++)
      if (Math.abs(panel.textSizeStops[i] - px) < Math.abs(panel.textSizeStops[best] - px)) best = i
    return best
  }

  function textIndex() {
    return panel.textPreviewIndex >= 0 ? panel.textPreviewIndex : panel.nearestTextStop(panel.textSize)
  }

  function applyTextStop(index) {
    index = Math.max(0, Math.min(panel.textSizeStops.length - 1, Math.round(index)))
    panel.textPreviewIndex = index
    panel.setTextSize(panel.textSizeStops[index])
  }

  function setTextSize(px) {
    if (panel.textBusy) {
      panel.pendingTextSize = px
      return
    }
    panel.textBusy = true
    Util.capture([panel.binDir + "/mercury-display-text-size", String(px)], function(out, code) {
      panel.textBusy = false
      if (panel.pendingTextSize >= 0) {
        let next = panel.pendingTextSize
        panel.pendingTextSize = -1
        panel.setTextSize(next)
        return
      }
      if (code !== 0) {
        panel.textPreviewIndex = -1
        panel.notice = "Could not change the text size."
      }
    })
  }

  onTextSizeChanged: {
    if (panel.textPreviewIndex >= 0 && panel.textSizeStops[panel.textPreviewIndex] === panel.textSize)
      panel.textPreviewIndex = -1
  }

  // ---- reading state ----

  function refresh() {
    Niri.request(["outputs"], function(data) {
      if (!data) return
      var list = Model.parseOutputs(data)
      var shape = JSON.stringify(list)
      if (!panel.actionBusy) panel.pendingRects = null
      if (shape === panel.displaysShape) return
      panel.displaysShape = shape
      panel.displays = list
    })
    panel.refreshBrightness()
    Util.capture([panel.binDir + "/mercury-display-mirror", "status"], function(out, code) {
      if (code !== 0) return
      try {
        panel.mirror = JSON.parse(out)
      } catch (e) {
        return
      }
      if (panel.pendingMirror !== "" && (panel.mirror.on === true) === (panel.pendingMirror === "on")) panel.pendingMirror = ""
    })
  }

  function refreshBrightness() {
    if (panel.brightnessBusy || brightnessDebounce.running) return
    Util.capture([panel.binDir + "/mercury-display-brightness", "list"], function(out, code) {
      if (code !== 0 || panel.brightnessBusy || brightnessDebounce.running) return
      try {
        panel.brightnessLevels = JSON.parse(out)
      } catch (e) {
        // keep the last levels
      }
    })
  }

  onOpenedChanged: {
    if (panel.opened) {
      panel.selectedName = ""
      panel.notice = ""
      Util.capture([panel.binDir + "/mercury-display-brightness", "tools"], function(out, code) {
        try {
          panel.brightnessTools = JSON.parse(out)
        } catch (e) {
          // keep the default
        }
      })
      panel.refresh()
    } else if (!panel.textBusy) {
      panel.textPreviewIndex = -1
    }
  }

  Timer {
    interval: 5000
    repeat: true
    running: panel.opened
    onTriggered: panel.refresh()
  }

  Connections {
    target: Niri
    function onOutputsChanged() {
      if (panel.opened) refreshDebounce.restart()
    }
  }

  Timer {
    id: refreshDebounce
    interval: 300
    onTriggered: panel.refresh()
  }

  // ---- brightness ----

  property bool brightnessBusy: false
  property string brightnessTarget: ""
  property int brightnessValue: 0
  property bool brightnessQueued: false

  function showBrightness(name, percent) {
    var levels = {}
    for (let key in panel.brightnessLevels) levels[key] = panel.brightnessLevels[key]
    levels[name] = percent
    panel.brightnessLevels = levels
  }

  function setBrightness(name, value) {
    var percent = Model.clampBrightness(value)
    panel.showBrightness(name, percent)
    panel.brightnessTarget = name
    panel.brightnessValue = percent
    if (panel.brightnessBusy) {
      panel.brightnessQueued = true
      return
    }
    panel.brightnessBusy = true
    panel.brightnessQueued = false
    Util.capture([panel.binDir + "/mercury-display-brightness", "set", name, String(percent)], function() {
      panel.brightnessBusy = false
      if (panel.brightnessQueued) panel.setBrightness(panel.brightnessTarget, panel.brightnessValue)
    })
  }

  function previewBrightness(name, value) {
    panel.showBrightness(name, Model.clampBrightness(value))
    panel.brightnessTarget = name
    panel.brightnessValue = Model.clampBrightness(value)
    brightnessDebounce.restart()
  }

  Timer {
    id: brightnessDebounce
    interval: 180
    onTriggered: panel.setBrightness(panel.brightnessTarget, panel.brightnessValue)
  }

  // ---- display changes, one at a time ----

  property var queue: []
  property bool running: false
  readonly property bool actionBusy: panel.running || panel.queue.length > 0

  function runAction(args) {
    panel.queue = panel.queue.concat([args])
    if (!panel.running) panel.runNext()
  }

  function runNext() {
    if (panel.queue.length === 0) {
      panel.running = false
      refreshDebounce.restart()
      return
    }
    var next = panel.queue[0]
    panel.queue = panel.queue.slice(1)
    panel.running = true
    Util.capture(next, function(out, code) {
      if (code === 3) panel.notice = "Applied for this session; mercury-monitor-set could not save it."
      else if (code !== 0) panel.notice = "niri refused that change."
      Qt.callLater(panel.runNext)
    })
  }

  function apply(name, flag, value) {
    panel.notice = ""
    panel.runAction([panel.binDir + "/mercury-display-apply", "set", name, flag, String(value)])
  }

  function setScale(name, scale) { panel.apply(name, "--scale", scale) }
  function setMode(name, mode) { panel.apply(name, "--mode", mode) }
  function setRotation(name, degrees) { panel.apply(name, "--transform", Number(degrees) === 0 ? "normal" : String(degrees)) }

  function applyLayout(rects, movedName) {
    if (!rects) return
    var anchored = Model.anchorLayout(rects, panel.layoutRects, movedName)
    if (Model.sameLayout(anchored, panel.layoutRects)) return
    var args = Model.layoutArgs(anchored, panel.layoutRects)
    if (args.length === 0) return
    panel.pendingRects = anchored
    panel.notice = ""
    panel.runAction([panel.binDir + "/mercury-display-apply", "layout"].concat(args))
  }

  function placeShown(side) {
    if (!panel.current || !panel.layoutMovable || panel.actionBusy) return
    panel.applyLayout(Model.placeDisplay(panel.layoutRects, panel.current.name, side), panel.current.name)
  }

  function setMirror(on) {
    if (on === panel.mirrorEnabled) return
    panel.pendingMirror = on ? "on" : "off"
    mirrorSettle.restart()
    Util.capture([panel.binDir + "/mercury-display-mirror", on ? "on" : "off"], function(out, code) {
      if (code !== 0) {
        panel.pendingMirror = ""
        panel.notice = on ? "Could not start mirroring." : "Could not stop mirroring."
      }
      refreshDebounce.restart()
    })
  }

  Timer {
    id: mirrorSettle
    interval: 6000
    onTriggered: panel.pendingMirror = ""
  }

  function showDisplay(step) {
    var list = panel.enabledDisplays
    if (list.length < 2 || !panel.current) return
    var i = list.indexOf(panel.current)
    panel.selectedName = list[(i + step + list.length) % list.length].name
  }

  onTextKey: (text, modifiers) => {
    if (text === "r" || text === "R") {
      if (rotationRow.visible) panel.setCursor(rotationRow)
    } else if (text === "J") {
      panel.placeShown("below")
    } else if (text === "K") {
      panel.placeShown("above")
    } else if (text === "H") {
      panel.placeShown("left")
    } else if (text === "L") {
      panel.placeShown("right")
    } else if (text === "]") {
      panel.showDisplay(1)
    } else if (text === "[") {
      panel.showDisplay(-1)
    }
  }

  // ---------- hero ----------
  Ui.PanelHero {
    width: parent.width
    glyph: panel.current && panel.current.builtIn ? "󰌢" : "󰍹"
    title: panel.current ? Model.displayTitle(panel.current) : "Display"
    meta: panel.current ? Model.displaySpecs(panel.current) : "No display"
  }

  DisplayPanelPills {
    id: picker
    visible: panel.enabledDisplays.length > 1
    width: parent.width
    options: panel.enabledDisplays.map(function(d) {
      return { value: d.name, label: d.name, icon: d.builtIn ? "󰌢" : "󰍹", tooltip: Model.displayTitle(d) }
    })
    value: panel.current ? panel.current.name : ""
    onChanged: (v) => panel.selectedName = v
  }

  // ---------- brightness ----------
  Ui.Separator { width: parent.width }

  AudioPanelSectionTitle {
    text: "BRIGHTNESS"
    value: panel.currentBrightness >= 0 ? Math.round(brightnessSlider.dragging ? brightnessSlider.liveValue : panel.currentBrightness) + "%" : ""
  }

  Slider {
    id: brightnessSlider
    visible: panel.currentBrightness >= 0
    width: parent.width
    showValue: false
    minimum: 1
    maximum: 100
    step: 5
    integer: true
    value: Math.max(1, panel.currentBrightness)
    onMoved: (v) => { if (panel.current) panel.previewBrightness(panel.current.name, v) }
    onReleased: (v) => {
      brightnessDebounce.stop()
      if (panel.current) panel.setBrightness(panel.current.name, v)
    }
  }

  Text {
    visible: !!panel.current && panel.currentBrightness < 0
    width: parent.width
    wrapMode: Text.WordWrap
    textFormat: Text.PlainText
    text: !panel.current ? ""
      : panel.current.builtIn
        ? (panel.brightnessTools.brightnessctl === false ? "Install brightnessctl to change the brightness." : "This display has no backlight control.")
        : (panel.brightnessTools.ddcutil === false
          ? "Install ddcutil to change an external monitor's brightness over DDC/CI."
          : "This monitor does not answer DDC/CI (load i2c-dev and join the i2c group).")
    color: Theme.muted
    font.family: Theme.fontFamily
    font.pixelSize: Ui.UiStyle.fontSmall
  }

  // ---------- text size ----------
  Ui.Separator { width: parent.width }

  AudioPanelSectionTitle {
    text: "TEXT SIZE"
    value: (textSlider.dragging ? panel.textSizeStops[Math.round(textSlider.liveValue)] : (panel.textPreviewIndex >= 0 ? panel.textSizeStops[panel.textPreviewIndex] : panel.textSize)) + "px"
  }

  Slider {
    id: textSlider
    width: parent.width
    showValue: false
    minimum: 0
    maximum: panel.textSizeStops.length - 1
    step: 1
    integer: true
    tickCount: panel.textSizeStops.length
    snapToTicks: true
    value: panel.textIndex()
    onReleased: (v) => panel.applyTextStop(v)
  }

  // ---------- scale ----------
  Ui.Separator {
    visible: panel.scales.length > 0
    width: parent.width
  }

  AudioPanelSectionTitle {
    visible: panel.scales.length > 0
    text: "SCALE"
    value: panel.current ? Model.scaleText(panel.current.scale) + "x" : ""
  }

  DisplayPanelPills {
    visible: panel.scales.length > 0
    width: parent.width
    options: panel.scales.map(function(s) { return { value: s, label: s + "x" } })
    value: {
      if (!panel.current) return ""
      var i = Model.scaleIndex(panel.scales, panel.current.scale)
      return i >= 0 ? panel.scales[i] : ""
    }
    onChanged: (v) => { if (panel.current) panel.setScale(panel.current.name, v) }
  }

  // ---------- resolution ----------
  Ui.Separator {
    visible: panel.resolutions.length > 0
    width: parent.width
  }

  AudioPanelSectionTitle {
    visible: panel.resolutions.length > 0
    text: "RESOLUTION"
    value: panel.current ? panel.current.width + "×" + panel.current.height : ""
  }

  DisplayPanelPills {
    visible: panel.resolutions.length > 0
    width: parent.width
    options: panel.resolutions.map(function(r) { return { value: r, label: Model.resolutionLabel(r), tooltip: r.replace("x", "×") } })
    value: panel.current ? panel.current.width + "x" + panel.current.height : ""
    onChanged: (v) => { if (panel.current) panel.setMode(panel.current.name, Model.bestModeFor(panel.current.availableModes, v)) }
  }

  // ---------- refresh rate ----------
  Ui.Separator {
    visible: panel.refreshes.length > 0
    width: parent.width
  }

  AudioPanelSectionTitle {
    visible: panel.refreshes.length > 0
    text: "REFRESH RATE"
    value: panel.current ? Math.round(panel.current.refreshRate) + " Hz" : ""
  }

  DisplayPanelPills {
    visible: panel.refreshes.length > 0
    width: parent.width
    options: panel.refreshes.map(function(r) { return { value: r.mode, label: r.label } })
    value: {
      if (!panel.current) return ""
      for (let i = 0; i < panel.refreshes.length; i++)
        if (Number(panel.refreshes[i].label) === Math.round(panel.current.refreshRate)) return panel.refreshes[i].mode
      return ""
    }
    onChanged: (v) => { if (panel.current) panel.setMode(panel.current.name, v) }
  }

  // ---------- rotation ----------
  Ui.Separator {
    visible: rotationRow.visible
    width: parent.width
  }

  AudioPanelSectionTitle {
    visible: rotationRow.visible
    text: "ROTATION"
  }

  DisplayPanelPills {
    id: rotationRow
    visible: !!panel.current
    width: parent.width
    options: Model.ROTATIONS
    value: panel.current ? String(panel.current.transform * 90) : "0"
    onChanged: (v) => { if (panel.current) panel.setRotation(panel.current.name, v) }
  }

  // ---------- layout ----------
  Ui.Separator {
    visible: panel.layoutMovable || panel.hasExternal
    width: parent.width
  }

  AudioPanelSectionTitle {
    visible: panel.layoutMovable || panel.hasExternal
    text: "LAYOUT"
  }

  DisplayPanelPills {
    visible: panel.mirror.available === true || panel.mirrorEnabled
    width: parent.width
    options: [
      { value: "mirror", label: "Mirror", icon: "󰍺", tooltip: "Show the built-in display on every external one" },
      { value: "extend", label: "Extend", icon: "󰍹", tooltip: "Each display shows its own workspaces" }
    ]
    value: panel.mirrorEnabled ? "mirror" : "extend"
    onChanged: (v) => panel.setMirror(v === "mirror")
  }

  Text {
    visible: panel.hasExternal && panel.mirror.missing === "wl-mirror"
    width: parent.width
    wrapMode: Text.WordWrap
    textFormat: Text.PlainText
    text: "Install wl-mirror to mirror the built-in display."
    color: Theme.muted
    font.family: Theme.fontFamily
    font.pixelSize: Ui.UiStyle.fontSmall
  }

  DisplayPanelLayoutMap {
    id: layoutMap
    visible: panel.layoutMovable
    width: parent.width
    rects: panel.shownRects
    currentName: panel.current ? panel.current.name : ""
    movable: panel.layoutMovable
    busy: panel.actionBusy
    mirrorTargets: panel.mirrorTargets
    onPicked: (name) => panel.selectedName = name
    onDropped: (name, x, y, snap) => panel.applyLayout(Model.dropDisplay(panel.layoutRects, name, x, y, snap), name)
    onPlaceRequested: (side) => panel.placeShown(side)
    onRotateRequested: (name) => {
      panel.selectedName = name
      panel.setCursor(rotationRow)
    }
  }

  // Room reserved, shown without a fade, so nothing shifts as the pointer crosses the map.
  Text {
    visible: layoutMap.visible
    opacity: layoutMap.hasCursor || layoutMap.hovered ? 1 : 0
    width: parent.width
    horizontalAlignment: Text.AlignHCenter
    wrapMode: Text.WordWrap
    textFormat: Text.PlainText
    text: "Drag to arrange · h/l or Shift+J/K to move · right click or r to rotate"
    color: Theme.muted
    font.family: Theme.fontFamily
    font.pixelSize: Ui.UiStyle.fontSmall
  }

  Text {
    visible: panel.notice !== ""
    width: parent.width
    wrapMode: Text.WordWrap
    textFormat: Text.PlainText
    text: panel.notice
    color: Theme.warning
    font.family: Theme.fontFamily
    font.pixelSize: Ui.UiStyle.fontSmall
  }
}
