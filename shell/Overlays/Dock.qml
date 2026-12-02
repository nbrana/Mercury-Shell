import QtQuick
import Quickshell
import Quickshell.Io
import Quickshell.Wayland
import qs.Commons
import qs.Services
import qs.Ui

// Bottom dock, one per monitor (shell.qml makes it with Variants; modelData is the screen).
// Shows the pinned apps from Config "dock.pinned" (desktop ids), then the running windows on
// this monitor, grouped by app id. A click focuses the next window of a running app, or
// launches a pinned app that is not running. Minimise is not offered: niri has none.
// IPC target `dock`: `dock toggle` shows or hides the dock on the focused monitor. Only that
// monitor's copy registers the handler, so the call reaches exactly one dock.
PanelWindow {
  id: root

  required property var modelData

  property bool shown: true
  readonly property var items: buildItems()
  readonly property int pad: Theme.radius

  screen: modelData
  visible: shown && items.length > 0
  color: "transparent"
  anchors.bottom: true
  margins.bottom: Theme.radius
  exclusiveZone: 0
  implicitWidth: card.width
  implicitHeight: card.height
  WlrLayershell.namespace: "mercury-dock"
  WlrLayershell.layer: WlrLayer.Top
  WlrLayershell.keyboardFocus: WlrKeyboardFocus.None

  IpcHandler {
    target: "dock"
    enabled: root.modelData.name === (Niri.focusedOutput || Quickshell.screens[0].name)

    function toggle(): string {
      root.shown = !root.shown
      return "ok"
    }
  }

  function normalizeId(value) {
    var id = String(value || "").trim()
    if (id.slice(-8) === ".desktop") id = id.slice(0, -8)
    return id
  }

  // [{ key, pinned, windows: [niri window] }] in dock order: pinned first, then the
  // running apps in the order niri lists their windows.
  function buildItems() {
    var list = []
    var byKey = {}
    function group(key, pinned) {
      if (!byKey[key]) {
        byKey[key] = { key: key, pinned: pinned, windows: [] }
        list.push(byKey[key])
      }
      return byKey[key]
    }

    var pins = Config.get("dock.pinned", [])
    if (Array.isArray(pins)) {
      for (var i = 0; i < pins.length; i++) {
        var id = root.normalizeId(pins[i])
        if (id) group(id, true)
      }
    }

    // Workspace id -> output name, so a window can be placed on this monitor.
    var outputs = {}
    var spaces = Niri.workspaces
    for (var j = 0; j < spaces.length; j++) outputs[String(spaces[j].id)] = spaces[j].output

    var wins = Niri.windows
    for (var k = 0; k < wins.length; k++) {
      var w = wins[k]
      if (!w.appId || outputs[String(w.workspaceId)] !== root.modelData.name) continue
      group(w.appId, false).windows.push(w)
    }
    return list
  }

  function activate(item, entry) {
    if (item.windows.length > 0) {
      var at = -1
      for (var i = 0; i < item.windows.length; i++) {
        if (item.windows[i].isFocused) at = i
      }
      Niri.focusWindow(item.windows[(at + 1) % item.windows.length].id)
    } else if (entry) {
      entry.execute()
    }
  }

  Card {
    id: card
    width: row.width + 2 * root.pad
    height: row.height + 2 * root.pad

    Row {
      id: row
      x: root.pad
      y: root.pad
      spacing: root.pad / 2

      Repeater {
        model: root.items

        delegate: Item {
          id: cell
          required property var modelData

          readonly property var entry: DesktopEntries.byId(cell.modelData.key) || DesktopEntries.heuristicLookup(cell.modelData.key)
          readonly property bool running: cell.modelData.windows.length > 0
          readonly property bool focused: cell.modelData.windows.some(function(w) { return w.isFocused })
          readonly property string iconName: cell.entry && cell.entry.icon ? cell.entry.icon : cell.modelData.key

          width: Theme.barHeight + Theme.radius
          height: Theme.barHeight + Theme.radius

          Rectangle {
            anchors.fill: parent
            radius: Theme.radius / 2
            color: area.containsMouse ? Theme.surface : "transparent"
          }

          Image {
            id: picture
            anchors.horizontalCenter: parent.horizontalCenter
            anchors.top: parent.top
            anchors.topMargin: Theme.radius / 2
            width: Theme.barHeight
            height: Theme.barHeight
            source: Quickshell.iconPath(cell.iconName, true)
            fillMode: Image.PreserveAspectFit
            asynchronous: true
            smooth: true
          }

          // Letter stand-in while there is no icon.
          Text {
            anchors.centerIn: picture
            visible: picture.status !== Image.Ready
            text: cell.modelData.key.charAt(0).toUpperCase()
            color: Theme.foreground
            font.family: Theme.fontFamily
            font.pixelSize: Theme.fontSize
            font.bold: true
          }

          // Running indicator: accent when one of its windows has focus.
          Rectangle {
            anchors.horizontalCenter: parent.horizontalCenter
            anchors.bottom: parent.bottom
            anchors.bottomMargin: Theme.radius / 4
            width: Theme.radius / 2
            height: width
            radius: width / 2
            visible: cell.running
            color: cell.focused ? Theme.accent : Theme.muted
          }

          MouseArea {
            id: area
            anchors.fill: parent
            hoverEnabled: true
            cursorShape: Qt.PointingHandCursor
            onClicked: root.activate(cell.modelData, cell.entry)
          }
        }
      }
    }
  }
}
