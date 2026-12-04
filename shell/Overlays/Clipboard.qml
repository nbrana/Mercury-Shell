pragma ComponentBehavior: Bound

import QtQuick
import Quickshell
import Quickshell.Io
import Quickshell.Wayland
import qs.Commons
import qs.Services
import qs.Ui

// Clipboard history overlay (Omarchy's clipboard panel) on top of ClipHistory (cliphist).
// Toggle: `qs -c mercury ipc call clipboard toggle` (niri binds it to Super+Ctrl+V).
// Typing filters the list. Up/Down/PageUp/PageDown/Home/End move. Return copies the
// entry and pastes it into the focused window with Shift+Insert, as Omarchy does.
// Shift+Return only copies. Alt+Return opens the entry in its default app (images in the
// image viewer, text in the editor). Delete removes the entry. Shift+Delete twice clears
// all. Escape clears the filter, then closes. Without cliphist the card says to install it.
// Recording (and skipping password-manager copies) is ClipHistory's job.
Item {
  id: root

  property bool opened: false
  property string filterText: ""
  property int selectedIndex: 0
  property bool clearArmed: false
  property var screenAtOpen: null
  // The open window's list; null while closed.
  property ListView listView: null

  readonly property var rows: root.filterRows(ClipHistory.entries, root.filterText)

  onRowsChanged: root.clampSelection()

  function filterRows(all, query) {
    var needle = String(query || "").trim().toLowerCase()
    if (!needle) return all
    var out = []
    for (let i = 0; i < all.length; i++)
      if (all[i].preview.toLowerCase().indexOf(needle) !== -1) out.push(all[i])
    return out
  }

  function clampSelection() {
    var n = root.rows.length
    root.selectedIndex = n === 0 ? 0 : Math.max(0, Math.min(root.selectedIndex, n - 1))
  }

  function setFilter(text) {
    root.filterText = text
    root.selectedIndex = 0
    root.clearArmed = false
  }

  function open() {
    root.screenAtOpen = Niri.focusedScreen
    root.filterText = ""
    root.selectedIndex = 0
    root.clearArmed = false
    ClipHistory.refresh()
    root.opened = true
  }

  function close() {
    root.opened = false
    root.filterText = ""
    root.clearArmed = false
  }

  function toggle() {
    if (root.opened) root.close()
    else root.open()
  }

  function move(delta) {
    var n = root.rows.length
    if (n === 0) return
    root.selectedIndex = Math.max(0, Math.min(n - 1, root.selectedIndex + delta))
    if (root.listView) root.listView.positionViewAtIndex(root.selectedIndex, ListView.Contain)
  }

  // Copies the selected entry. Unless copyOnly, pastes it once wl-copy has the
  // selection and the overlay has let go of the keyboard.
  function activate(copyOnly) {
    var row = root.rows[root.selectedIndex]
    if (!row) return
    root.close()
    ClipHistory.copy(row.id, function (code) {
      if (code === 0 && !copyOnly) pasteTimer.restart()
    })
  }

  function openSelected() {
    var row = root.rows[root.selectedIndex]
    if (!row) return
    root.close()
    ClipHistory.open(row.id)
  }

  function removeSelected() {
    var row = root.rows[root.selectedIndex]
    if (row) ClipHistory.remove(row.id)
  }

  function handleKey(event) {
    var shift = (event.modifiers & Qt.ShiftModifier) !== 0
    var plain = (event.modifiers & (Qt.ControlModifier | Qt.AltModifier | Qt.MetaModifier)) === 0
    var ch = event.text ? event.text.charCodeAt(0) : 0

    if (!(event.key === Qt.Key_Delete && shift)) root.clearArmed = false

    if (event.key === Qt.Key_Escape) {
      if (root.filterText) root.setFilter("")
      else root.close()
    } else if (event.key === Qt.Key_Up) {
      root.move(-1)
    } else if (event.key === Qt.Key_Down) {
      root.move(1)
    } else if (event.key === Qt.Key_PageUp) {
      root.move(-6)
    } else if (event.key === Qt.Key_PageDown) {
      root.move(6)
    } else if (event.key === Qt.Key_Home) {
      root.move(-root.rows.length)
    } else if (event.key === Qt.Key_End) {
      root.move(root.rows.length)
    } else if ((event.key === Qt.Key_Return || event.key === Qt.Key_Enter) && (event.modifiers & Qt.AltModifier)) {
      root.openSelected()
    } else if (event.key === Qt.Key_Return || event.key === Qt.Key_Enter) {
      root.activate(shift)
    } else if (event.key === Qt.Key_Delete) {
      if (!shift) root.removeSelected()
      else if (root.clearArmed) { ClipHistory.clear(); root.clearArmed = false; root.selectedIndex = 0 }
      else root.clearArmed = true
    } else if (event.key === Qt.Key_Backspace) {
      root.setFilter(root.filterText.slice(0, -1))
    } else if (plain && event.text && event.text.length === 1 && ch >= 32 && ch !== 127) {
      root.setFilter(root.filterText + event.text)
    } else {
      return false
    }
    return true
  }

  // Gives wl-copy time to finish and the previous window time to take focus back.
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
        root.listView = list
        keyCatcher.forceActiveFocus()
      }
      color: "transparent"
      exclusionMode: ExclusionMode.Ignore
      anchors { top: true; bottom: true; left: true; right: true }
      WlrLayershell.namespace: "mercury-clipboard"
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
        width: Math.min(640, panel.width - 32)
        height: Math.min(560, panel.height - 32)

        // Swallows clicks on the card so they do not reach the scrim.
        MouseArea { anchors.fill: parent }

        Item {
          id: titleBar
          anchors.left: parent.left
          anchors.right: parent.right
          anchors.top: parent.top
          anchors.margins: 16
          height: 32

          Icon {
            id: searchIcon
            anchors.left: parent.left
            anchors.verticalCenter: parent.verticalCenter
            glyph: ""
            color: Theme.muted
          }

          Text {
            anchors.left: searchIcon.right
            anchors.right: parent.right
            anchors.leftMargin: 10
            anchors.verticalCenter: parent.verticalCenter
            textFormat: Text.PlainText
            text: root.filterText || "Search clipboard history"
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
          text: root.clearArmed
            ? "Press Shift+Delete again to clear the whole history"
            : "Return paste   Shift+Return copy   Alt+Return open   Delete remove   Shift+Delete x2 clear   Esc close"
          color: root.clearArmed ? Theme.urgent : Theme.muted
          font.family: Theme.fontFamily
          font.pixelSize: Theme.fontSize - 1
          elide: Text.ElideRight
        }

        ListView {
          id: list
          anchors.left: parent.left
          anchors.right: parent.right
          anchors.top: titleBar.bottom
          anchors.bottom: hint.top
          anchors.leftMargin: 16
          anchors.rightMargin: 16
          anchors.topMargin: 8
          anchors.bottomMargin: 8
          clip: true
          model: root.rows
          boundsBehavior: Flickable.StopAtBounds

          delegate: Rectangle {
            id: row
            required property var modelData
            required property int index
            width: list.width
            height: 36
            radius: Theme.radius
            color: row.index === root.selectedIndex ? Theme.surface : "transparent"

            Icon {
              id: kindIcon
              anchors.left: parent.left
              anchors.leftMargin: 10
              anchors.verticalCenter: parent.verticalCenter
              visible: row.modelData.image !== ""
              glyph: "\u{f02e9}"
              color: Theme.muted
            }

            Text {
              anchors.left: kindIcon.visible ? kindIcon.right : parent.left
              anchors.right: parent.right
              anchors.leftMargin: 10
              anchors.rightMargin: 10
              anchors.verticalCenter: parent.verticalCenter
              textFormat: Text.PlainText
              text: row.modelData.image !== "" ? "Image (" + row.modelData.image + ")  " + row.modelData.preview.replace(/^\[\[ binary data /, "").replace(/ \]\]$/, "") : row.modelData.preview
              color: Theme.foreground
              font.family: Theme.fontFamily
              font.pixelSize: Theme.fontSize
              elide: Text.ElideRight
            }

            MouseArea {
              anchors.fill: parent
              hoverEnabled: true
              onEntered: root.selectedIndex = row.index
              onClicked: {
                root.selectedIndex = row.index
                root.activate(false)
              }
            }
          }
        }

        Text {
          anchors.centerIn: list
          visible: root.rows.length === 0
          textFormat: Text.PlainText
          text: !ClipHistory.available ? "Install cliphist to keep a clipboard history"
            : (ClipHistory.entries.length === 0 ? "Clipboard history is empty" : "No entries match")
          color: Theme.muted
          font.family: Theme.fontFamily
          font.pixelSize: Theme.fontSize
        }
      }
    }
  }

  IpcHandler {
    target: "clipboard"

    function toggle(): void {
      root.toggle()
    }
  }
}
