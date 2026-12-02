import QtQuick
import Quickshell
import Quickshell.Io
import Quickshell.Wayland
import qs.Commons

// Wallpaper, one window per monitor on the background layer (shell.qml makes it with
// Variants; modelData is the screen). The image is the absolute path held in
// ~/.config/mercury/theme/background, which the theme owner writes. Every copy watches that
// file, so a change reaches all monitors. Port of omarchy/shell/plugins/background, cut down:
// still images, fill mode, a short fade-in on first show, no video or transitions.
// IPC target `background`:
//   background set <path>   writes the pointer file
//   background next         runs mercury-background-next (theme owner's script)
// Only the first monitor's copy registers the handler, since the state is shared.
Item {
  id: root

  required property var modelData

  readonly property string pointerFile: Quickshell.env("HOME") + "/.config/mercury/theme/background"
  readonly property string pointerDir: pointerFile.slice(0, pointerFile.lastIndexOf("/"))
  property string imageUrl: ""
  property bool faded: false

  // "/abs/path" -> "file:///abs/path", each segment percent-encoded.
  function urlFor(path) {
    if (!path || path.charAt(0) !== "/") return ""
    return "file://" + path.split("/").map(encodeURIComponent).join("/")
  }

  // Writes the pointer file. The directory is made first, then the file is written.
  function setPointer(path) {
    var text = String(path || "")
    if (text.charAt(0) !== "/" || /[\r\n]/.test(text)) return "invalid"
    Util.capture(["mkdir", "-p", root.pointerDir], function() {
      pointer.setText(text + "\n")
    })
    return "ok"
  }

  function nextBackground() {
    Util.run(["mercury-background-next"])
    return "ok"
  }

  IpcHandler {
    target: "background"
    enabled: root.modelData.name === Quickshell.screens[0].name

    function set(path: string): string {
      return root.setPointer(path)
    }

    function next(): string {
      return root.nextBackground()
    }
  }

  FileView {
    id: pointer
    path: root.pointerFile
    watchChanges: true
    printErrors: false
    onFileChanged: reload()
    onLoaded: root.imageUrl = root.urlFor(text().trim())
    onLoadFailed: root.imageUrl = ""
  }

  PanelWindow {
    screen: root.modelData
    color: Theme.background
    anchors.top: true
    anchors.bottom: true
    anchors.left: true
    anchors.right: true
    exclusionMode: ExclusionMode.Ignore
    WlrLayershell.namespace: "mercury-background"
    WlrLayershell.layer: WlrLayer.Background
    WlrLayershell.keyboardFocus: WlrKeyboardFocus.None

    Image {
      id: image
      anchors.fill: parent
      source: root.imageUrl
      fillMode: Image.PreserveAspectCrop
      asynchronous: true
      // Hidden until the first picture is ready, then faded in once. Later changes swap at once.
      opacity: 0

      onStatusChanged: {
        if (status === Image.Ready && !root.faded) {
          root.faded = true
          intro.start()
        }
      }

      NumberAnimation {
        id: intro
        target: image
        property: "opacity"
        from: 0
        to: 1
        duration: 600
        easing.type: Easing.OutCubic
      }
    }
  }
}
