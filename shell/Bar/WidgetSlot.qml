import QtQuick

// One entry of a bar slot. Maps a widget name from Config `bar.layout` to its file
// here and loads it, giving it the owning bar. Unknown names load nothing, so a
// layout can list widgets this shell does not have. Keyboard, camera, system update
// and the Elsewhen clock are out of scope and have no entry.
Item {
  id: slot

  property string widgetName: ""
  // The owning PanelWindow (Bar.qml). Named ownerBar, not bar: a delegate that writes `bar: bar` would
  // assign itself, because the property name shadows the id of the same name.
  property var ownerBar: null

  readonly property var files: ({
    menu: "MenuButton.qml",
    workspaces: "Workspaces.qml",
    activeWindow: "ActiveWindow.qml",
    clock: "ClockWidget.qml",
    indicators: "IndicatorsWidget.qml",
    tray: "TrayWidget.qml",
    audio: "AudioWidget.qml",
    microphone: "MicrophoneWidget.qml",
    bluetooth: "BluetoothWidget.qml",
    network: "NetworkWidget.qml",
    power: "PowerWidget.qml",
    monitor: "MonitorWidget.qml",
    tailscale: "TailscaleWidget.qml",
    weather: "WeatherWidget.qml",
    agents: "AgentsWidget.qml"
  })

  // A hidden widget takes no room because its own implicitWidth is 0 (ActiveWindow with an
  // empty title, for one). The slot itself always stays visible: a binding on the widget's
  // visible property does not re-evaluate when that property changes.
  implicitWidth: loader.item ? loader.implicitWidth : 0
  implicitHeight: ownerBar ? ownerBar.height : 32
  width: implicitWidth
  height: implicitHeight

  // Gives the loaded widget its bar and, for workspaces, its output. Untyped on purpose:
  // widgets differ. Runs when the widget loads and again when the bar arrives, since the
  // loader can load before this slot has its bar (the bar is set after creation).
  function attach(w) {
    if (!w) return
    w.bar = slot.ownerBar
    // Workspaces shows one monitor's workspaces, named by output.
    if (slot.widgetName === "workspaces" && slot.ownerBar) w.outputName = slot.ownerBar.modelData.name
  }

  onOwnerBarChanged: slot.attach(loader.item)
  Component.onCompleted: slot.attach(loader.item)

  Loader {
    id: loader
    anchors.verticalCenter: parent.verticalCenter
    source: slot.files.hasOwnProperty(slot.widgetName) ? Qt.resolvedUrl(slot.files[slot.widgetName]) : ""

    onLoaded: slot.attach(loader.item)
  }
}
