import QtQuick
import Quickshell
import qs.Commons

// One entry of a bar section. Maps a layout entry from Config `bar.layout` to its widget
// file and loads it. An entry is { id, ...settings } or a bare id string.
// The loaded widget gets, when it declares them:
//   bar          the owning bar window (Bar.qml): position, vertical, thickness, activePanel ...
//   settings     the entry without its id ({} for a bare string)
//   orientation  Qt.Horizontal or Qt.Vertical, following the bar
//   section      the section name (the slot's slotIndex is its place in that section)
//   outputName   (workspaces) the bar's output name
// Unknown ids load nothing, so a layout can list widgets this shell does not have.
// Custom modules: { "id": "x", "type": "command", ... } loads CommandWidget.qml;
// { "id": "x", "type": "qml" } (or with "source") loads ~/.config/mercury/bar/modules/x.qml,
// or the file named by "source" (~/ expanded). An entry with "exec" and no type is a
// command module; one with "source" and no type is a qml module.
// A widget id may map to several files; the first one that loads wins (monitor ->
// DisplayWidget.qml, else MonitorWidget.qml).
Item {
  id: slot

  // The layout entry: an object with an id, or a bare id string.
  property var entry: ""
  property string section: ""
  property int slotIndex: 0
  // The owning bar window. Named ownerBar, not bar: a delegate that writes `bar: bar` would
  // assign itself, because the property name shadows the id of the same name.
  property var ownerBar: null
  // Marks this item for the bar's panel ordering (Bar.qml walks up from a panel's chip).
  readonly property bool isBarSlot: true

  readonly property string widgetName: {
    if (typeof slot.entry === "string") return slot.entry
    if (slot.entry && typeof slot.entry === "object" && slot.entry.id !== undefined && slot.entry.id !== null) return String(slot.entry.id)
    return ""
  }
  readonly property var settings: {
    var out = {}
    if (slot.entry && typeof slot.entry === "object" && !Array.isArray(slot.entry)) {
      for (let key in slot.entry) {
        if (key !== "id") out[key] = slot.entry[key]
      }
    }
    return out
  }
  readonly property bool vertical: !!slot.ownerBar && slot.ownerBar.vertical === true
  readonly property int orientation: slot.vertical ? Qt.Vertical : Qt.Horizontal
  readonly property int thickness: slot.ownerBar && slot.ownerBar.thickness ? slot.ownerBar.thickness : Theme.barHeight

  readonly property var files: ({
    menu: ["MenuButton.qml"],
    workspaces: ["Workspaces.qml"],
    activeWindow: ["ActiveWindow.qml"],
    clock: ["ClockWidget.qml"],
    indicators: ["IndicatorsWidget.qml"],
    tray: ["TrayWidget.qml"],
    audio: ["AudioWidget.qml"],
    microphone: ["MicrophoneWidget.qml"],
    bluetooth: ["BluetoothWidget.qml"],
    network: ["NetworkWidget.qml"],
    power: ["PowerWidget.qml"],
    monitor: ["DisplayWidget.qml", "MonitorWidget.qml"],
    display: ["DisplayWidget.qml"],
    sysmon: ["MonitorWidget.qml"],
    tailscale: ["TailscaleWidget.qml"],
    weather: ["WeatherWidget.qml"],
    agents: ["AgentsWidget.qml"],
    media: ["MediaWidget.qml"],
    systemUpdate: ["SystemUpdateWidget.qml"],
    keyboardLayout: ["KeyboardLayoutWidget.qml"],
    spacer: ["SpacerWidget.qml"],
    elsewhen: ["ElsewhenWidget.qml"],
    camera: ["CameraWidget.qml"],
    mv7plus: ["Mv7plusWidget.qml"],
    dropbox: ["DropboxWidget.qml"]
  })

  readonly property string home: Quickshell.env("HOME")

  function expandPath(path) {
    var p = String(path || "")
    if (p.indexOf("~/") === 0) return slot.home + p.substring(1)
    if (p.indexOf("$HOME/") === 0) return slot.home + p.substring(5)
    return p
  }

  readonly property string customType: {
    var t = String(slot.settings.type || "")
    if (t !== "") return t
    if (slot.settings.exec) return "command"
    if (slot.settings.source) return "qml"
    return ""
  }

  // Candidate URLs for this entry, tried in order.
  readonly property var candidates: {
    var name = slot.widgetName
    if (name === "") return []
    if (slot.customType === "command") return [Qt.resolvedUrl("CommandWidget.qml")]
    if (slot.customType === "qml") {
      let src = slot.settings.source ? slot.expandPath(slot.settings.source) : ""
      if (src === "") {
        if (name.indexOf("..") !== -1 || name.indexOf("/") !== -1) return []
        src = slot.home + "/.config/mercury/bar/modules/" + name + ".qml"
      }
      return ["file://" + src]
    }
    if (!slot.files.hasOwnProperty(name)) return []
    return slot.files[name].map(function(f) { return Qt.resolvedUrl(f) })
  }
  property int candidateIndex: 0
  onCandidatesChanged: slot.candidateIndex = 0

  // A hidden widget takes no room because its own implicit size is 0 (ActiveWindow with an
  // empty title, for one). The slot itself always stays visible: a binding on the widget's
  // visible property does not re-evaluate when that property changes.
  // The size is read from the widget, not the Loader: the Loader is centred in this slot, so
  // a new slot size moves it, and a moved Loader re-sends its implicit size while this binding
  // is still being evaluated ("Binding loop detected for property implicitWidth" at load).
  readonly property Item widget: loader.item as Item
  implicitWidth: slot.vertical ? slot.thickness : (slot.widget ? slot.widget.implicitWidth : 0)
  implicitHeight: slot.vertical ? (slot.widget ? slot.widget.implicitHeight : 0) : slot.thickness
  width: implicitWidth
  height: implicitHeight

  function give(w, name, value) {
    if (name in w) w[name] = value
  }

  // Hands the loaded widget its bar and settings. Untyped on purpose: widgets differ. Runs
  // on load and again when the bar or settings change, since the loader can finish before
  // this slot has its bar (the bar is set after creation).
  function attach() {
    var w = loader.item
    if (!w) return
    slot.give(w, "bar", slot.ownerBar)
    slot.give(w, "settings", slot.settings)
    slot.give(w, "orientation", slot.orientation)
    slot.give(w, "section", slot.section)
    // Workspaces shows one monitor's workspaces, named by output.
    if (slot.ownerBar && slot.ownerBar.modelData) slot.give(w, "outputName", slot.ownerBar.modelData.name)
  }

  onOwnerBarChanged: slot.attach()
  onSettingsChanged: slot.attach()
  onOrientationChanged: slot.attach()
  onSectionChanged: slot.attach()
  Component.onCompleted: slot.attach()

  Loader {
    id: loader
    anchors.centerIn: parent
    source: slot.candidateIndex < slot.candidates.length ? slot.candidates[slot.candidateIndex] : ""

    onLoaded: slot.attach()
    onStatusChanged: {
      // A missing or broken file: try the next candidate (monitor falls back to MonitorWidget).
      if (loader.status === Loader.Error && slot.candidateIndex < slot.candidates.length) slot.candidateIndex++
    }
  }
}
