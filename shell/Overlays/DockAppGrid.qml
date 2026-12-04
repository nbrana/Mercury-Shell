import QtQuick
import Quickshell
import Quickshell.Wayland
import qs.Commons
import qs.Services
import qs.Ui
import "DockModel.js" as Model

// The dock's app grid on one screen (Overlays/Dock.qml's apps button, or `dock grid`): every
// desktop app (Services/Apps.qml) under a search line. Click launches an app. Right click
// opens its menu: open, keep in or remove from the dock, uninstall.
// Uninstall runs mercury-dock-uninstall (--print first, to see what it would remove), after a
// confirm here; the script then runs in a terminal, where it asks again before it changes
// anything. Keys: type to search, arrows move, Enter launches, Esc closes.
// API: shown, toggle(), open(), close(). The window is on the screen given to it.
PanelWindow {
  id: root

  property bool shown: false
  // The app waiting on the uninstall confirm, its kind ("flatpak", "pacman", "local"), or null.
  property var uninstallEntry: null
  property string uninstallKind: ""
  // The right-click menu: the entry it is for, and the point it opened at (card coordinates).
  property var menuEntry: null
  property point menuPoint: Qt.point(0, 0)
  readonly property string uninstallTool: Quickshell.shellDir + "/../bin/mercury-dock-uninstall"
  readonly property var hits: Apps.search(search.text)

  function toggle() {
    if (root.shown) root.close()
    else root.open()
  }

  function open() {
    root.menuEntry = null
    root.uninstallEntry = null
    search.text = ""
    root.shown = true
    search.forceActiveFocus()
  }

  function close() {
    root.shown = false
    root.menuEntry = null
    root.uninstallEntry = null
  }

  function isPinned(entry) {
    return Model.pinnedIds(Config.get("dock.pinned", [])).indexOf(Model.normalizeId(entry.id)) >= 0
  }

  function togglePin(entry) {
    let id = Model.normalizeId(entry.id)
    let list = Model.pinnedIds(Config.get("dock.pinned", []))
    let at = list.indexOf(id)
    if (at >= 0) list.splice(at, 1)
    else list.push(id)
    Config.set("dock.pinned", list)
  }

  function launch(entry) {
    root.close()
    entry.execute()
  }

  function notify(text) {
    if (Util.has("notify-send")) Util.run(["notify-send", "--app-name=Dock", text])
  }

  // Asks mercury-dock-uninstall what it would remove, then asks the user to confirm.
  function askUninstall(entry) {
    root.menuEntry = null
    Util.capture([root.uninstallTool, "--print", entry.id], function(out, code) {
      let kind = String(out || "").trim().split("\t")[0]
      if (code !== 0 || kind === "" || kind === "none") {
        root.notify(entry.name + " cannot be uninstalled from here")
        return
      }
      root.uninstallKind = kind
      root.uninstallEntry = entry
    })
  }

  // Runs the uninstall in a terminal. The script asks before it changes anything, and
  // sudo prompts there, never from the shell.
  function runUninstall() {
    let entry = root.uninstallEntry
    root.uninstallEntry = null
    if (!entry) return
    Util.run(["xdg-terminal-exec", "--title=Uninstall " + entry.name, "-e", "bash", "-c",
      "\"$0\" \"$1\"; read -r -p 'Press Enter to close ' _", root.uninstallTool, entry.id])
    root.close()
  }

  function openMenu(entry, point) {
    root.menuPoint = point
    root.menuEntry = entry
  }

  visible: root.shown
  color: "transparent"
  anchors {
    top: true
    bottom: true
    left: true
    right: true
  }
  exclusionMode: ExclusionMode.Ignore
  WlrLayershell.namespace: "mercury-dock-apps"
  WlrLayershell.layer: WlrLayer.Overlay
  WlrLayershell.keyboardFocus: root.shown ? WlrKeyboardFocus.Exclusive : WlrKeyboardFocus.None

  // The scrim: a click outside the card closes the grid.
  Rectangle {
    anchors.fill: parent
    color: UiStyle.scrim
    MouseArea {
      anchors.fill: parent
      onClicked: root.close()
    }
  }

  Rectangle {
    id: card
    anchors.centerIn: parent
    width: Math.min(root.width - UiStyle.space(32), UiStyle.space(680))
    height: Math.min(root.height - UiStyle.space(32), UiStyle.space(560))
    color: Theme.background
    border.color: Theme.surface
    border.width: 1
    radius: Theme.radius

    // Swallows clicks on the card, so they do not reach the scrim.
    MouseArea {
      anchors.fill: parent
      onClicked: (mouse) => {
        if (root.menuEntry) root.menuEntry = null
      }
    }

    // Keys the search line does not take: forwarded here by FilterInput's keyHandler.
    Item {
      id: keys
      Keys.onPressed: (event) => {
        let n = root.hits.length
        let cols = Math.max(1, Math.floor(view.width / view.cellWidth))
        let i = view.currentIndex
        let handled = true
        if (event.key === Qt.Key_Escape) root.close()
        else if (event.key === Qt.Key_Return || event.key === Qt.Key_Enter) {
          if (n > 0 && root.hits[i]) root.launch(root.hits[i])
        }
        else if (event.key === Qt.Key_Left) i = Math.max(0, i - 1)
        else if (event.key === Qt.Key_Right) i = Math.min(n - 1, i + 1)
        else if (event.key === Qt.Key_Up) i = Math.max(0, i - cols)
        else if (event.key === Qt.Key_Down) i = Math.min(n - 1, i + cols)
        else handled = false
        if (handled) {
          event.accepted = true
          view.currentIndex = Math.max(0, Math.min(n - 1, i))
        }
      }
    }

    FilterInput {
      id: search
      keyHandler: keys
      anchors.top: parent.top
      anchors.left: parent.left
      anchors.right: parent.right
      anchors.margins: UiStyle.space(12)
      height: UiStyle.controlHeight
      onTextChanged: view.currentIndex = 0

      Text {
        anchors.verticalCenter: parent.verticalCenter
        visible: search.text === ""
        text: "Search apps"
        color: Theme.muted
        font.family: Theme.fontFamily
        font.pixelSize: UiStyle.fontBody
      }
    }

    GridView {
      id: view
      anchors.top: search.bottom
      anchors.topMargin: UiStyle.space(12)
      anchors.left: parent.left
      anchors.right: parent.right
      anchors.bottom: parent.bottom
      anchors.margins: UiStyle.space(12)
      anchors.bottomMargin: UiStyle.space(12)
      clip: true
      cellWidth: UiStyle.space(110)
      cellHeight: UiStyle.space(112)
      currentIndex: 0
      model: root.hits
      boundsBehavior: Flickable.StopAtBounds

      delegate: Item {
        id: cell
        required property var modelData
        required property int index

        width: view.cellWidth
        height: view.cellHeight

        Rectangle {
          anchors.fill: parent
          anchors.margins: 4
          radius: Theme.radius
          color: view.currentIndex === cell.index || area.containsMouse ? UiStyle.hoverFill : "transparent"
        }

        Image {
          id: picture
          anchors.top: parent.top
          anchors.topMargin: UiStyle.space(12)
          anchors.horizontalCenter: parent.horizontalCenter
          width: UiStyle.space(40)
          height: UiStyle.space(40)
          source: Apps.iconSource(cell.modelData)
          fillMode: Image.PreserveAspectFit
          asynchronous: true
          // Decode at twice the drawn size (HiDPI), not at the file's size: app icons can be 1024 px.
          sourceSize.width: width * 2
          sourceSize.height: height * 2
          smooth: true
        }

        Text {
          anchors.top: picture.bottom
          anchors.topMargin: UiStyle.space(6)
          anchors.left: parent.left
          anchors.right: parent.right
          anchors.margins: 4
          horizontalAlignment: Text.AlignHCenter
          text: cell.modelData.name
          textFormat: Text.PlainText
          wrapMode: Text.Wrap
          maximumLineCount: 2
          elide: Text.ElideRight
          color: Theme.foreground
          font.family: Theme.fontFamily
          font.pixelSize: UiStyle.fontBody
        }

        MouseArea {
          id: area
          anchors.fill: parent
          hoverEnabled: true
          acceptedButtons: Qt.LeftButton | Qt.RightButton
          onClicked: (mouse) => {
            view.currentIndex = cell.index
            if (mouse.button === Qt.RightButton) {
              let p = area.mapToItem(card, mouse.x, mouse.y)
              root.openMenu(cell.modelData, Qt.point(p.x, p.y))
            } else {
              root.launch(cell.modelData)
            }
          }
        }
      }
    }

    // The right-click menu for an app.
    Rectangle {
      id: menuBox
      visible: root.menuEntry !== null
      width: UiStyle.space(190)
      height: menuColumn.implicitHeight + UiStyle.space(8)
      x: Math.max(0, Math.min(card.width - width, root.menuPoint.x - width / 2))
      y: Math.max(0, Math.min(card.height - height, root.menuPoint.y))
      z: 2
      color: Theme.background
      border.color: Theme.surface
      border.width: 1
      radius: Theme.radius - 2

      Column {
        id: menuColumn
        x: UiStyle.space(4)
        y: UiStyle.space(4)
        width: menuBox.width - UiStyle.space(8)

        PopupMenuRow {
          text: "Open"
          onTriggered: root.launch(root.menuEntry)
        }
        PopupMenuRow {
          text: root.menuEntry && root.isPinned(root.menuEntry) ? "Remove from dock" : "Keep in dock"
          onTriggered: {
            root.togglePin(root.menuEntry)
            root.menuEntry = null
          }
        }
        PopupMenuRow {
          text: "Uninstall"
          onTriggered: root.askUninstall(root.menuEntry)
        }
      }
    }

    ConfirmDialog {
      anchors.fill: parent
      opened: root.uninstallEntry !== null
      message: root.uninstallEntry
          ? "Uninstall " + root.uninstallEntry.name + "? (" + root.uninstallKind + ")"
          : ""
      confirmText: "Uninstall"
      cancelText: "Cancel"
      onCanceled: root.uninstallEntry = null
      onConfirmed: root.runUninstall()
    }
  }
}
