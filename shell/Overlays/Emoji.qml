pragma ComponentBehavior: Bound

import QtQuick
import Quickshell
import Quickshell.Io
import Quickshell.Wayland
import qs.Commons
import qs.Services
import qs.Ui

// Emoji picker overlay (port of Omarchy's emojis plugin). Data: EmojiData.json beside this
// file, a list of { e: glyph, k: keywords }. Toggle: `qs -c mercury ipc call emoji toggle`.
// Typing filters on keywords. Arrows move. Return puts the emoji on the clipboard with
// wl-copy and pastes it with Shift+Insert, as Omarchy does (wtype types text key by key,
// which Omarchy avoids for emoji). Shift+Return only copies. Escape closes.
Item {
  id: root

  property bool opened: false
  property string filterText: ""
  property int selectedIndex: 0
  property var screenAtOpen: null
  property var all: []
  property bool pasteAfterCopy: false
  // EmojiData.json is read on the first open, not at start.
  property bool dataWanted: false

  readonly property var shown: root.filterEmojis(root.all, root.filterText)
  readonly property int cellSize: 44
  // The open window's grid; null while closed.
  property GridView gridView: null
  readonly property int columns: root.gridView ? Math.max(1, Math.floor(root.gridView.width / root.cellSize)) : 1

  onShownChanged: root.clampSelection()

  FileView {
    path: root.dataWanted ? Quickshell.shellDir + "/Overlays/EmojiData.json" : ""
    printErrors: false
    // Read in step with the open, so the grid is never empty on its first frame.
    blockLoading: true
    onLoaded: {
      var data
      try { data = JSON.parse(text()) } catch (e) { data = [] }
      root.all = Array.isArray(data) ? data : []
    }
  }

  function filterEmojis(list, query) {
    var needle = String(query || "").trim().toLowerCase()
    if (!needle) return list
    var out = []
    for (let i = 0; i < list.length; i++)
      if (list[i].k.toLowerCase().indexOf(needle) !== -1) out.push(list[i])
    return out
  }

  function clampSelection() {
    var n = root.shown.length
    root.selectedIndex = n === 0 ? 0 : Math.max(0, Math.min(root.selectedIndex, n - 1))
  }

  function setFilter(text) {
    root.filterText = text
    root.selectedIndex = 0
  }

  function open() {
    root.screenAtOpen = Niri.focusedScreen
    root.filterText = ""
    root.selectedIndex = 0
    root.dataWanted = true
    root.opened = true
  }

  function close() {
    root.opened = false
    root.filterText = ""
  }

  function toggle() {
    if (root.opened) root.close()
    else root.open()
  }

  function move(delta) {
    var n = root.shown.length
    if (n === 0) return
    root.selectedIndex = Math.max(0, Math.min(n - 1, root.selectedIndex + delta))
    if (root.gridView) root.gridView.positionViewAtIndex(root.selectedIndex, GridView.Contain)
  }

  function activate(copyOnly) {
    var item = root.shown[root.selectedIndex]
    if (!item) return
    root.close()
    root.pasteAfterCopy = !copyOnly
    copyProc.command = ["bash", "-c", "printf '%s' \"$1\" | wl-copy", "_", item.e]
    copyProc.running = true
  }

  function handleKey(event) {
    var shift = (event.modifiers & Qt.ShiftModifier) !== 0
    var plain = (event.modifiers & (Qt.ControlModifier | Qt.AltModifier | Qt.MetaModifier)) === 0
    var ch = event.text ? event.text.charCodeAt(0) : 0
    var page = (root.gridView ? Math.max(1, Math.floor(root.gridView.height / root.cellSize)) : 1) * root.columns

    if (event.key === Qt.Key_Escape) {
      if (root.filterText) root.setFilter("")
      else root.close()
    } else if (event.key === Qt.Key_Left) {
      root.move(-1)
    } else if (event.key === Qt.Key_Right) {
      root.move(1)
    } else if (event.key === Qt.Key_Up) {
      root.move(-root.columns)
    } else if (event.key === Qt.Key_Down) {
      root.move(root.columns)
    } else if (event.key === Qt.Key_PageUp) {
      root.move(-page)
    } else if (event.key === Qt.Key_PageDown) {
      root.move(page)
    } else if (event.key === Qt.Key_Home) {
      root.move(-root.shown.length)
    } else if (event.key === Qt.Key_End) {
      root.move(root.shown.length)
    } else if (event.key === Qt.Key_Return || event.key === Qt.Key_Enter) {
      root.activate(shift)
    } else if (event.key === Qt.Key_Backspace) {
      root.setFilter(root.filterText.slice(0, -1))
    } else if (plain && event.text && event.text.length === 1 && ch >= 32 && ch !== 127) {
      root.setFilter(root.filterText + event.text)
    } else {
      return false
    }
    return true
  }

  // Copies while the overlay is closing. The paste waits until wl-copy has exited, which
  // means the selection is set, then gives the previous window time to take focus.
  Process {
    id: copyProc
    onExited: (exitCode) => {
      if (root.pasteAfterCopy && exitCode === 0) pasteTimer.restart()
      root.pasteAfterCopy = false
    }
  }

  Timer {
    id: pasteTimer
    interval: 150
    onTriggered: Util.run(["wtype", "-M", "shift", "-k", "Insert", "-m", "shift"])
  }

  // Built on open and destroyed on close (docs/ARCHITECTURE.md, Overlays).
  LazyLoader {
    active: root.opened

    PanelWindow {
      id: panel
      visible: true
      screen: root.screenAtOpen
      Component.onCompleted: {
        root.gridView = grid
        keyCatcher.forceActiveFocus()
      }
      color: "transparent"
      exclusionMode: ExclusionMode.Ignore
      anchors { top: true; bottom: true; left: true; right: true }
      WlrLayershell.namespace: "mercury-emoji"
      WlrLayershell.layer: WlrLayer.Overlay
      WlrLayershell.keyboardFocus: WlrKeyboardFocus.Exclusive

      Rectangle {
        anchors.fill: parent
        color: Qt.alpha(Theme.background, 0.6)
      }

      MouseArea {
        anchors.fill: parent
        onClicked: root.close()
      }

      Item {
        id: keyCatcher
        anchors.fill: parent
        focus: true
        Keys.onPressed: (event) => { event.accepted = root.handleKey(event) }
      }

      Card {
        anchors.centerIn: parent
        width: Math.min(root.cellSize * 9 + 32, panel.width - 32)
        height: Math.min(480, panel.height - 32)

        // Swallows clicks on the card so they do not reach the scrim.
        MouseArea { anchors.fill: parent }

        Item {
          id: titleBar
          anchors.left: parent.left
          anchors.right: parent.right
          anchors.top: parent.top
          anchors.margins: 16
          height: 32

          Text {
            anchors.left: parent.left
            anchors.right: parent.right
            anchors.verticalCenter: parent.verticalCenter
            textFormat: Text.PlainText
            text: root.filterText || "Search emoji"
            color: root.filterText ? Theme.foreground : Theme.muted
            font.family: Theme.fontFamily
            font.pixelSize: Theme.fontSize + 2
            elide: Text.ElideRight
          }
        }

        Text {
          id: hint
          anchors.left: parent.left
          anchors.right: parent.right
          anchors.bottom: parent.bottom
          anchors.margins: 16
          textFormat: Text.PlainText
          text: "Return insert   Shift+Return copy   Esc close"
          color: Theme.muted
          font.family: Theme.fontFamily
          font.pixelSize: Theme.fontSize - 1
        }

        GridView {
          id: grid
          anchors.left: parent.left
          anchors.right: parent.right
          anchors.top: titleBar.bottom
          anchors.bottom: hint.top
          anchors.leftMargin: 16
          anchors.rightMargin: 16
          anchors.topMargin: 8
          anchors.bottomMargin: 8
          clip: true
          cellWidth: root.cellSize
          cellHeight: root.cellSize
          model: root.shown
          boundsBehavior: Flickable.StopAtBounds

          delegate: Rectangle {
            id: cell
            required property var modelData
            required property int index
            width: grid.cellWidth - 4
            height: grid.cellHeight - 4
            radius: Theme.radius
            color: cell.index === root.selectedIndex ? Theme.surface : "transparent"

            Text {
              anchors.centerIn: parent
              text: cell.modelData.e
              font.family: Theme.fontFamily
              font.pixelSize: Math.round(Theme.fontSize * 1.7)
            }

            MouseArea {
              anchors.fill: parent
              hoverEnabled: true
              onEntered: root.selectedIndex = cell.index
              onClicked: {
                root.selectedIndex = cell.index
                root.activate(false)
              }
            }
          }
        }

        Text {
          anchors.centerIn: grid
          visible: root.shown.length === 0
          textFormat: Text.PlainText
          text: "No emoji match \"" + root.filterText + "\""
          color: Theme.muted
          font.family: Theme.fontFamily
          font.pixelSize: Theme.fontSize
        }
      }
    }
  }

  IpcHandler {
    target: "emoji"

    function toggle(): void {
      root.toggle()
    }
  }
}
