import QtQuick
import Quickshell
import Quickshell.Io
import Quickshell.Wayland
import Qt.labs.folderlistmodel
import qs.Commons
import qs.Services
import qs.Ui

// Image grid selector (port of Omarchy's image-picker overlay, grid only: no carousel,
// no video thumbnails, no theme delete). Used by the background and theme pickers:
//   qs -c mercury ipc call imagepicker open <dir> <resultFile>
// Enter (or a click) writes the chosen absolute path, plus a newline, to resultFile and
// closes. The file is written to <resultFile>.tmp and renamed, so a poller never sees a
// half-written path. Escape, or a click outside the card, closes and writes nothing.
// Thumbnails decode asynchronously at grid size.
Item {
  id: root

  property bool opened: false
  property string dirUrl: ""
  property string resultFile: ""
  property int selectedIndex: 0
  property var screenAtOpen: null

  readonly property int cellWidth: 220
  readonly property int cellHeight: 170
  readonly property int columns: Math.max(1, Math.floor(grid.width / root.cellWidth))

  FolderListModel {
    id: images
    folder: root.dirUrl
    nameFilters: ["*.png", "*.PNG", "*.jpg", "*.JPG", "*.jpeg", "*.JPEG", "*.webp", "*.WEBP", "*.gif", "*.GIF", "*.bmp", "*.BMP"]
    showDirs: false
    showHidden: false
    caseSensitive: false
    sortField: FolderListModel.Name
    onCountChanged: root.selectedIndex = Math.min(root.selectedIndex, Math.max(0, images.count - 1))
  }

  function openPicker(dir, resultFile) {
    var d = String(dir || "")
    if (d.indexOf("~/") === 0) d = Quickshell.env("HOME") + d.slice(1)
    if (!d || !resultFile) return
    // Encode each segment so spaces and '#' survive the URL.
    root.dirUrl = "file://" + d.split("/").map(function (part) { return encodeURIComponent(part) }).join("/")
    root.resultFile = String(resultFile)
    root.selectedIndex = 0
    root.screenAtOpen = Niri.focusedScreen
    root.opened = true
    Qt.callLater(function () { keyCatcher.forceActiveFocus() })
  }

  function close() {
    root.opened = false
    root.resultFile = ""
  }

  function cancel() {
    root.close()
  }

  function choose(index) {
    if (index < 0 || index >= images.count) return
    var path = images.get(index, "filePath")
    var target = root.resultFile
    root.close()
    if (!path || !target) return
    Util.run(["bash", "-c", "printf '%s\\n' \"$1\" > \"$2.tmp\" && mv -f \"$2.tmp\" \"$2\"", "_", path, target])
  }

  function move(delta) {
    var n = images.count
    if (n === 0) return
    root.selectedIndex = Math.max(0, Math.min(n - 1, root.selectedIndex + delta))
    grid.positionViewAtIndex(root.selectedIndex, GridView.Contain)
  }

  function handleKey(event) {
    var page = Math.max(1, Math.floor(grid.height / root.cellHeight)) * root.columns

    if (event.key === Qt.Key_Escape) root.cancel()
    else if (event.key === Qt.Key_Return || event.key === Qt.Key_Enter) root.choose(root.selectedIndex)
    else if (event.key === Qt.Key_Left) root.move(-1)
    else if (event.key === Qt.Key_Right) root.move(1)
    else if (event.key === Qt.Key_Up) root.move(-root.columns)
    else if (event.key === Qt.Key_Down) root.move(root.columns)
    else if (event.key === Qt.Key_PageUp) root.move(-page)
    else if (event.key === Qt.Key_PageDown) root.move(page)
    else if (event.key === Qt.Key_Home) root.move(-images.count)
    else if (event.key === Qt.Key_End) root.move(images.count)
    else return false
    return true
  }

  PanelWindow {
    id: panel
    visible: root.opened
    screen: root.screenAtOpen
    color: "transparent"
    exclusionMode: ExclusionMode.Ignore
    anchors { top: true; bottom: true; left: true; right: true }
    WlrLayershell.namespace: "mercury-imagepicker"
    WlrLayershell.layer: WlrLayer.Overlay
    WlrLayershell.keyboardFocus: WlrKeyboardFocus.Exclusive

    Rectangle {
      anchors.fill: parent
      color: Qt.alpha(Theme.background, 0.7)
    }

    MouseArea {
      anchors.fill: parent
      onClicked: root.cancel()
    }

    Item {
      id: keyCatcher
      anchors.fill: parent
      focus: true
      Keys.onPressed: (event) => { event.accepted = root.handleKey(event) }
    }

    Card {
      anchors.centerIn: parent
      width: panel.width - 64
      height: panel.height - 64

      // Swallows clicks on the card so they do not reach the scrim.
      MouseArea { anchors.fill: parent }

      GridView {
        id: grid
        anchors.fill: parent
        anchors.margins: 16
        clip: true
        cellWidth: root.cellWidth
        cellHeight: root.cellHeight
        model: images
        boundsBehavior: Flickable.StopAtBounds

        delegate: Item {
          id: cell
          required property int index
          required property string fileName
          required property string fileUrl
          width: grid.cellWidth
          height: grid.cellHeight

          Rectangle {
            anchors.fill: parent
            anchors.margins: 6
            radius: Theme.radius
            color: cell.index === root.selectedIndex ? Theme.surface : "transparent"
            border.width: cell.index === root.selectedIndex ? 2 : 0
            border.color: Theme.accent

            Image {
              id: thumb
              anchors.left: parent.left
              anchors.right: parent.right
              anchors.top: parent.top
              anchors.bottom: label.top
              anchors.margins: 6
              source: cell.fileUrl
              asynchronous: true
              fillMode: Image.PreserveAspectFit
              sourceSize.width: 320
              smooth: true
            }

            Text {
              id: label
              anchors.left: parent.left
              anchors.right: parent.right
              anchors.bottom: parent.bottom
              anchors.margins: 6
              height: 20
              textFormat: Text.PlainText
              text: cell.fileName
              color: Theme.foreground
              font.family: Theme.fontFamily
              font.pixelSize: Theme.fontSize - 1
              horizontalAlignment: Text.AlignHCenter
              elide: Text.ElideMiddle
            }
          }

          MouseArea {
            anchors.fill: parent
            hoverEnabled: true
            onEntered: root.selectedIndex = cell.index
            onClicked: root.choose(cell.index)
          }
        }
      }

      Text {
        anchors.centerIn: parent
        visible: root.opened && images.count === 0
        textFormat: Text.PlainText
        text: "No images in this folder"
        color: Theme.muted
        font.family: Theme.fontFamily
        font.pixelSize: Theme.fontSize
      }
    }
  }

  IpcHandler {
    target: "imagepicker"

    function open(dir: string, resultFile: string): void {
      root.openPicker(dir, resultFile)
    }
  }
}
