pragma ComponentBehavior: Bound

import QtQuick
import Quickshell
import Quickshell.Io
import qs.Commons
import qs.Ui

// Wallpaper on every screen (one BackgroundScreen each), port of
// omarchy/shell/plugins/background. The background is the absolute path in
// ~/.config/mercury/theme/background (written by bin/mercury-background-set and the theme
// scripts); this watches it, so a change from anywhere reaches every screen.
//   - A new still reveals over the old one through a slanted band that opens from the
//     middle (840 ms; instant with ui.reduceMotion, or when a video is involved).
//   - Videos (mp4, m4v, mov, webm, mkv, avi) play muted and looping through Qt
//     Multimedia (qt6-multimedia). Without it a video shows its still frame
//     (ffmpegthumbnailer) and a notification says what to install.
//   - A double-click on bare desktop opens the background switcher (left button: the image
//     picker over this theme's backgrounds) or the theme switcher (right button).
// IPC target `background`:
//   set <path>                 change with the reveal (writes the pointer file)
//   setInstant <path>          change at once
//   transition <from> <path>   show <from> at once, then reveal <path> (theme switches)
//   next                       mercury-background-next (the theme's next background)
//   switcher | themes          open the background or theme switcher
//   current                    the displayed path
//   refresh                    re-read the pointer file
// shell.qml instantiates this once (`Background {}`). Made per screen by an older
// shell.qml (a Variants handing it modelData), only the first screen's copy runs.
Scope {
  id: root

  property var modelData: null
  readonly property bool primary: root.modelData === null || root.modelData === Quickshell.screens[0]

  readonly property string pointerFile: Quickshell.env("HOME") + "/.config/mercury/theme/background"
  readonly property string pointerDir: root.pointerFile.slice(0, root.pointerFile.lastIndexOf("/"))
  readonly property string binDir: Quickshell.shellDir + "/../bin"

  // The path every screen shows, the one being revealed over it, and how far along.
  property string displayed: ""
  property string incoming: ""
  property real revealProgress: 1
  property string poster: ""
  // The path the pointer file named last, and a path whose next arrival is instant.
  property string wanted: ""
  property string instantPath: ""
  property bool warnedVideo: false
  property var readyScreens: []

  function isVideo(path) {
    return /\.(mp4|m4v|mov|webm|mkv|avi)$/i.test(String(path || ""))
  }

  // "/abs/path" -> "file:///abs/path", each segment percent-encoded.
  function urlFor(path) {
    if (!path || String(path).charAt(0) !== "/") return ""
    return "file://" + String(path).split("/").map(encodeURIComponent).join("/")
  }

  function validPath(path) {
    var text = String(path || "")
    return text.charAt(0) === "/" && !/[\r\n]/.test(text)
  }

  // Writes the pointer file; the FileView picks the change up.
  function setPointer(path, instant) {
    if (!root.validPath(path)) return "invalid"
    if (instant) root.instantPath = String(path)
    Util.capture(["mkdir", "-p", "--", root.pointerDir], function() {
      pointer.setText(String(path) + "\n")
      // setText does not always fire fileChanged for our own write.
      Qt.callLater(function() { root.show(String(path)) })
    })
    return "ok"
  }

  function show(path) {
    var next = String(path || "").trim()
    if (next === root.wanted) return
    root.wanted = next
    var instant = next === root.instantPath || UiStyle.reduceMotion
    if (next === root.instantPath) root.instantPath = ""
    root.changeTo(next, instant)
  }

  function changeTo(path, instant) {
    revealAnimation.stop()
    revealFallback.stop()
    root.readyScreens = []
    root.refreshPoster(path)
    if (path === root.displayed && root.incoming === "") return
    // Video frames do not go through the reveal, and the first background just appears.
    if (instant || root.displayed === "" || root.isVideo(path) || root.isVideo(root.displayed)) {
      root.incoming = ""
      root.revealProgress = 1
      root.displayed = path
      return
    }
    // A reveal already running finishes at once before the next one starts.
    if (root.incoming !== "") root.displayed = root.incoming
    root.revealProgress = 0
    root.incoming = path
    revealFallback.restart()
  }

  function transition(fromPath, path) {
    if (!root.validPath(fromPath) || !root.validPath(path)) return "invalid"
    root.changeTo(String(fromPath), true)
    root.wanted = String(fromPath)
    return root.setPointer(path, false)
  }

  // A screen has the incoming frame decoded. The reveal starts when every screen has it,
  // or after a short wait so one slow screen does not hold the others.
  function screenReady(screen) {
    if (root.incoming === "" || revealAnimation.running) return
    var list = root.readyScreens.slice()
    if (list.indexOf(screen) < 0) list.push(screen)
    root.readyScreens = list
    if (list.length >= screens.instances.length) root.startReveal()
  }

  function startReveal() {
    if (root.incoming === "" || revealAnimation.running) return
    revealFallback.stop()
    revealAnimation.restart()
  }

  // After the reveal the base takes the new path; the incoming layer stays until the base
  // has it decoded, so nothing flashes.
  function finishReveal() {
    if (root.incoming === "") return
    root.displayed = root.incoming
    settleTimer.restart()
  }

  function baseSettled(screen) {
    if (root.incoming !== "" && root.displayed === root.incoming && !revealAnimation.running) {
      root.incoming = ""
      settleTimer.stop()
    }
  }

  function loadFailed(path) {
    if (path === root.displayed) console.warn("mercury background: cannot load " + path)
  }

  function refreshPoster(path) {
    root.poster = ""
    if (!root.isVideo(path)) return
    Util.capture([root.binDir + "/mercury-background-thumbs", "--size", "1920", path], function(out) {
      var cols = String(out || "").split("\n")[0].split("\t")
      if (cols[0] === path) root.poster = cols[1] || ""
    })
  }

  function videoUnavailable() {
    if (root.warnedVideo) return
    root.warnedVideo = true
    Util.run(["notify-send", "-a", "Mercury", "Video wallpaper",
      "Install qt6-multimedia to play video wallpapers. Showing a still frame for now."])
  }

  function openSwitcher() {
    Util.run(["qs", "-c", "mercury", "ipc", "call", "imagepicker", "backgrounds"])
    return "ok"
  }

  function openThemeSwitcher() {
    Util.run(["qs", "-c", "mercury", "ipc", "call", "imagepicker", "themes"])
    return "ok"
  }

  NumberAnimation {
    id: revealAnimation
    target: root
    property: "revealProgress"
    from: 0
    to: 1
    duration: UiStyle.duration(840)
    easing.type: Easing.OutCubic
    onFinished: root.finishReveal()
  }

  Timer {
    id: revealFallback
    interval: 1500
    onTriggered: {
      if (root.readyScreens.length > 0) root.startReveal()
      else {
        // Nothing decoded the new still (a missing file): show it plainly.
        root.displayed = root.incoming
        root.incoming = ""
        root.revealProgress = 1
      }
    }
  }

  // The base can be ready before the reveal ends (same cached frame); clear anyway.
  Timer {
    id: settleTimer
    interval: 1000
    onTriggered: {
      if (root.incoming !== "" && root.displayed === root.incoming) root.incoming = ""
    }
  }

  FileView {
    id: pointer
    path: root.pointerFile
    watchChanges: true
    printErrors: false
    onFileChanged: reload()
    onLoaded: root.show(text().split("\n")[0])
    onLoadFailed: root.show("")
  }

  Variants {
    id: screens
    model: root.primary ? Quickshell.screens : []

    BackgroundScreen {
      service: root
    }
  }

  IpcHandler {
    target: "background"
    enabled: root.primary

    function set(path: string): string {
      return root.setPointer(path, false)
    }

    function setInstant(path: string): string {
      return root.setPointer(path, true)
    }

    function transition(fromPath: string, path: string): string {
      return root.transition(fromPath, path)
    }

    function next(): string {
      Util.run([root.binDir + "/mercury-background-next"])
      return "ok"
    }

    function switcher(): string {
      return root.openSwitcher()
    }

    function themes(): string {
      return root.openThemeSwitcher()
    }

    function current(): string {
      return root.displayed
    }

    function refresh(): string {
      pointer.reload()
      return "ok"
    }
  }
}
