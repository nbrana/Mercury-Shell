pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Effects
import QtQuick.Shapes
import Quickshell
import Quickshell.Io
import Quickshell.Wayland
import qs.Commons
import qs.Ui
import "ImagePickerModel.js" as Model

// Image carousel picker, port of omarchy/shell/plugins/image-picker (look and behaviour).
// Straight over the desktop, with no backdrop: the selected image is a large slanted card
// (768x475) in the middle, and its neighbours are overlapping slanted slices either side,
// dimmed. Only the slices that fit the screen (plus one each side) are built.
//   - Opening: backgrounds and themes open from rows kept from the last open, so the
//     picker shows without waiting on a scan; each open refreshes those rows behind it and
//     takes in any change without moving the user's place. A first open waits for the scan
//     and, when there is nothing to show, says so in a notification instead.
//   - The card stays invisible (keyboard held: Esc backs out) until every built preview has
//     decoded and drawn twice, so it lands in one complete frame; 400 ms at most.
//   - The selected preview decodes first, its neighbours after it. Decoded previews are kept
//     a minute after closing (Ui/PreviewHold.qml), then released.
//   - Background previews are 1536x864 thumbnails cached by mercury-background-thumbs
//     --still-cache (the original stands in until its thumbnail exists); videos show a frame
//     from ffmpegthumbnailer, or a film mark without it.
//   - Moving the pointer across the carousel band scrubs through the list; a click while
//     scrubbing picks. A click on a slice selects it, on the selected card picks it, and
//     anywhere else closes.
//   - Backgrounds: no label, no filter. While the selection is still the background the
//     picker opened on, a background change from elsewhere (mercury-background-next) moves
//     the selection with it. A theme change drops the kept rows.
//   - Themes and file picks: the name under the card; typing filters by name.
// Keys: Left/Right or Shift+Tab/Tab move (wrapping), Home/End, Enter picks, Esc clears the
// filter then closes, Delete removes the selected theme (themes mode, user themes with no
// stock twin, after a confirmation).
// IPC target `imagepicker`:
//   open <dir> <resultFile>        every image and video in <dir>; the pick is written to
//                                  resultFile (to resultFile.tmp, then renamed) with a newline
//   openList <listFile> <resultFile>  the same over the paths listed in listFile
//   backgrounds                    this theme's backgrounds; the pick becomes the background
//   themes                         every theme with its preview; the pick is applied with
//                                  mercury-theme-set
//   close
Item {
  id: root

  // "file" (write resultFile), "background" or "theme".
  property string mode: "file"
  property bool opened: false
  property string resultFile: ""
  property var items: []
  property string loadedRows: ""
  property int selectedIndex: 0
  property string filterText: ""
  property var scrubAnchor: null
  property bool confirmOpen: false
  property string pendingDelete: ""
  // A mode whose first open is waiting on its rows ("" when none).
  property string pendingOpen: ""
  property int serial: 0
  // Rows kept per mode ("background", "theme"), and a counter that a theme change bumps so
  // a scan started before it is not kept.
  property var rowCache: ({})
  property int themeGeneration: 0
  // The background the picker opened on, while the user has not moved off it.
  property string initialSelection: ""
  property bool layoutSettled: false
  property int renderedFrames: 0
  property bool neighborImagesEnabled: false

  readonly property string home: Quickshell.env("HOME")
  readonly property string binDir: Quickshell.shellDir + "/../bin"
  readonly property string themesDir: Quickshell.shellDir + "/../themes"
  readonly property string currentBackground: String(backgroundFile.text() || "").split("\n")[0].trim()
  readonly property string currentTheme: String(themeNameFile.text() || "").split("\n")[0].trim()
  readonly property bool showLabels: root.mode !== "background"
  readonly property bool filterable: root.mode !== "background"
  readonly property var matching: Model.matchingIndices(root.items, root.filterText)
  readonly property var selected: root.items[root.selectedIndex] || null

  // Omarchy's sizes, in logical pixels.
  readonly property int expandedWidth: 768
  readonly property int expandedHeight: 475
  readonly property int sliceWidth: 108
  readonly property int sliceHeight: 432
  readonly property int sliceSpacing: -30
  readonly property int skewOffset: 28
  readonly property int bottomChromeHeight: root.showLabels ? (root.filterable ? 104 : 74) : (root.filterable ? 60 : 30)
  // Slices that fit this screen, plus one each side to prefetch.
  readonly property int previewRadius: Math.max(1, Math.min(16, Math.ceil((panel.width - root.expandedWidth) / (2 * (root.sliceWidth + root.sliceSpacing))) + 1))

  readonly property color dimColor: Theme.background
  readonly property color foreground: Theme.foreground
  readonly property color selectedBorder: Theme.accent
  readonly property color unselectedBorder: Util.alpha(Theme.foreground, 0.28)

  ListModel {
    id: visibleItems
  }

  PreviewHold {
    id: previewHold
    active: root.opened
    onHeldChanged: {
      if (!previewHold.held) root.neighborImagesEnabled = false
      root.syncVisible()
      if (previewHold.held) Qt.callLater(root.enableNeighborsWhenReady)
    }
  }

  PointerMoveGate {
    id: gate
  }

  // The pointer file Overlays/Background.qml shows, and the theme name.
  FileView {
    id: backgroundFile
    path: root.home + "/.config/mercury/theme/background"
    watchChanges: true
    printErrors: false
    onFileChanged: reload()
  }

  FileView {
    id: themeNameFile
    path: root.home + "/.config/mercury/theme/name"
    watchChanges: true
    printErrors: false
    onFileChanged: reload()
  }

  onCurrentThemeChanged: {
    root.themeGeneration += 1
    var cache = Object.assign({}, root.rowCache)
    delete cache.background
    root.rowCache = cache
    root.initialSelection = ""
    if (root.pendingOpen === "background" || (root.opened && root.mode === "background")) root.refreshRows("background")
  }

  // Follows a background change made elsewhere while the user has not moved off the one the
  // picker opened on.
  onCurrentBackgroundChanged: {
    if (!root.opened || root.mode !== "background" || !root.selected || !root.currentBackground) return
    if (root.selected.value !== root.initialSelection || root.currentBackground === root.selected.value) return
    var at = root.indexOf(root.currentBackground)
    if (at < 0) return
    root.selectedIndex = at
    root.initialSelection = root.currentBackground
  }

  onOpenedChanged: {
    root.disarmPointer()
    if (!root.opened) {
      root.layoutSettled = false
      root.renderedFrames = 0
      root.confirmOpen = false
      root.pendingDelete = ""
    }
  }
  onMatchingChanged: root.syncVisible()
  onSelectedIndexChanged: root.syncVisible()
  onPreviewRadiusChanged: root.syncVisible()
  onItemsChanged: root.disarmPointer()

  function syncVisible() {
    var window = previewHold.held ? Model.visibleWindow(root.matching, root.selectedIndex, root.previewRadius) : []
    Model.syncWindow(visibleItems, window)
  }

  function enableNeighborsWhenReady() {
    for (let i = 0; i < cardRepeater.count; i++) {
      const card = cardRepeater.itemAt(i)
      if (card && card.isSelected && card.previewReady) root.neighborImagesEnabled = true
    }
  }

  function disarmPointer() {
    gate.reset()
    root.scrubAnchor = null
  }

  function indexOf(value) {
    for (let i = 0; i < root.items.length; i++) {
      if (root.items[i].value === value) return i
    }
    return -1
  }

  // The command that lists a mode's rows: "value\tthumb[\tlabel\tdeletable]" lines.
  function rowsCommand(mode) {
    if (mode === "background") {
      return ["bash", "-c", "\"$1/mercury-background-list\" | \"$1/mercury-background-thumbs\" --still-cache -", "_", root.binDir]
    }
    // One line per theme: name, preview (preview.* in the theme, else its first still),
    // label, and 1 when it is a user theme with no stock twin (only those can be deleted).
    return ["bash", "-c",
      "user=\"$HOME/.config/mercury/themes\"; repo=$2; " +
      "\"$1/mercury-theme-list\" | while IFS= read -r n; do " +
      "  prev=''; for d in \"$user/$n\" \"$repo/$n\"; do for f in \"$d\"/preview.png \"$d\"/preview.jpg \"$d\"/preview.webp; do " +
      "    [[ -f $f ]] && { prev=$f; break 2; }; done; done; " +
      "  [[ -n $prev ]] || prev=$(find -L \"$user/$n/backgrounds\" \"$repo/$n/backgrounds\" -maxdepth 1 -type f " +
      "    \\( -iname '*.jpg' -o -iname '*.jpeg' -o -iname '*.png' -o -iname '*.webp' \\) 2>/dev/null | sort | head -n 1); " +
      "  label=$(sed -E 's/[-_]+/ /g; s/\\b(.)/\\u\\1/g' <<<\"$n\"); " +
      "  del=0; [[ -d $user/$n && ! -d $repo/$n ]] && del=1; " +
      "  printf '%s\\t%s\\t%s\\t%s\\n' \"$n\" \"$prev\" \"$label\" \"$del\"; done",
      "_", root.binDir, root.themesDir]
  }

  function preselectFor(mode) {
    if (mode === "background") return root.currentBackground
    if (mode === "theme") return root.currentTheme
    return ""
  }

  function nothingToShow(mode) {
    if (mode === "background") {
      Util.run(["notify-send", "-a", "Mercury", "-t", "2000", "No background", "This theme has no backgrounds."])
    } else if (mode === "file") {
      Util.run(["notify-send", "-a", "Mercury", "-t", "2000", "Nothing to pick", "No images or videos here."])
    }
  }

  // Opens a mode from its kept rows at once, or waits for its first scan; refreshes either way.
  function openMode(mode) {
    root.serial += 1
    root.pendingOpen = ""
    root.resultFile = ""
    var cached = root.rowCache[mode]
    if (cached) {
      root.present(mode, cached, root.preselectFor(mode))
    } else {
      root.opened = false
      root.pendingOpen = mode
    }
    root.refreshRows(mode)
    return "ok"
  }

  function refreshRows(mode) {
    var generation = root.themeGeneration
    Util.capture(root.rowsCommand(mode), function(out) {
      if (generation !== root.themeGeneration && mode === "background") return
      root.rowsArrived(mode, String(out || "").trim())
    })
  }

  function rowsArrived(mode, rows) {
    var changed = rows !== root.rowCache[mode]
    var cache = Object.assign({}, root.rowCache)
    if (rows) cache[mode] = rows
    else delete cache[mode]
    root.rowCache = cache

    if (root.pendingOpen === mode) {
      root.pendingOpen = ""
      if (rows) root.present(mode, rows, root.preselectFor(mode))
      else root.nothingToShow(mode)
    } else if (changed && root.opened && root.mode === mode) {
      // Rows changed since they were kept: keep the user's place.
      if (rows) {
        root.load(rows, root.selected ? root.selected.value : root.preselectFor(mode))
      } else {
        root.close()
        root.nothingToShow(mode)
      }
    }
  }

  // File picks are not kept: each open scans.
  function openFile(argv, resultFile) {
    root.serial += 1
    var mine = root.serial
    root.opened = false
    root.pendingOpen = "file"
    Util.capture(argv, function(out) {
      if (mine !== root.serial || root.pendingOpen !== "file") return
      root.pendingOpen = ""
      var rows = String(out || "").trim()
      if (!rows) {
        root.nothingToShow("file")
        return
      }
      root.present("file", rows, "")
      root.resultFile = resultFile
    })
  }

  function load(rows, keep) {
    if (rows !== root.loadedRows) {
      root.neighborImagesEnabled = false
      root.items = Model.parseRows(rows)
      root.loadedRows = rows
    }
    var at = root.indexOf(keep)
    root.selectedIndex = at >= 0 ? at : 0
    if (root.matching.length > 0 && root.matching.indexOf(root.selectedIndex) < 0) root.selectedIndex = root.matching[0]
    root.syncVisible()
    Qt.callLater(root.enableNeighborsWhenReady)
  }

  function present(mode, rows, keep) {
    root.mode = mode
    root.filterText = ""
    root.confirmOpen = false
    root.layoutSettled = false
    root.renderedFrames = 0
    root.disarmPointer()
    root.load(rows, keep)
    root.initialSelection = mode === "background" && root.selected ? root.selected.value : ""
    root.opened = true
    var mine = root.serial
    Qt.callLater(function() {
      if (mine === root.serial) root.maybeReveal()
    })
  }

  function openDir(dir, resultFile) {
    var d = root.expandDir(dir)
    if (!d || !resultFile) return "invalid"
    root.openFile(["bash", "-c",
      "find -L \"$1\" -maxdepth 1 -type f \\( -iname '*.jpg' -o -iname '*.jpeg' -o -iname '*.png' -o -iname '*.webp' " +
      "-o -iname '*.gif' -o -iname '*.bmp' -o -iname '*.mp4' -o -iname '*.m4v' -o -iname '*.mov' -o -iname '*.webm' " +
      "-o -iname '*.mkv' -o -iname '*.avi' \\) -print | sort | \"$2\" -",
      "_", d, root.binDir + "/mercury-background-thumbs"], resultFile)
    return "ok"
  }

  function openList(listFile, resultFile) {
    if (!listFile || !resultFile) return "invalid"
    root.openFile(["bash", "-c", "\"$2\" - < \"$1\"", "_", root.expandDir(listFile),
      root.binDir + "/mercury-background-thumbs"], resultFile)
    return "ok"
  }

  function expandDir(dir) {
    var d = String(dir || "")
    if (d.indexOf("~/") === 0) d = root.home + d.slice(1)
    return d
  }

  // Reveal ------------------------------------------------------------------

  function allPreviewsSettled() {
    if (!root.opened || root.layoutSettled || root.items.length === 0 || cardRepeater.count === 0) return false
    for (let i = 0; i < cardRepeater.count; i++) {
      const card = cardRepeater.itemAt(i)
      if (!card || !card.previewSettled) return false
    }
    return true
  }

  function settleReveal() {
    if (!root.opened || root.layoutSettled || root.items.length === 0) return
    root.layoutSettled = true
    keys.forceActiveFocus()
  }

  // Confirmed on the next tick: a delegate added later in the same sync must not pop in.
  function maybeReveal() {
    if (!root.allPreviewsSettled() || root.renderedFrames < 2) return
    Qt.callLater(function() {
      if (root.allPreviewsSettled() && root.renderedFrames >= 2) root.settleReveal()
    })
  }

  // Actions -----------------------------------------------------------------

  function close() {
    root.serial += 1
    root.pendingOpen = ""
    root.opened = false
    root.confirmOpen = false
    root.filterText = ""
  }

  function cancel() {
    root.close()
  }

  function pick() {
    var item = root.selected
    if (!item || root.matching.indexOf(root.selectedIndex) < 0) {
      root.cancel()
      return
    }
    var mode = root.mode
    var target = root.resultFile
    root.close()
    if (mode === "background") {
      Util.run([root.binDir + "/mercury-background-set", item.value])
    } else if (mode === "theme") {
      Util.run([root.binDir + "/mercury-theme-set", item.value])
    } else if (target) {
      Util.run(["bash", "-c", "printf '%s\\n' \"$1\" > \"$2.tmp\" && mv -f \"$2.tmp\" \"$2\"", "_", item.value, target])
    }
  }

  function selectAt(index) {
    if (index >= 0 && index < root.items.length && Model.matches(root.items[index], root.filterText)) root.selectedIndex = index
  }

  // Wraps at either end, as Omarchy's does.
  function stepWrap(delta) {
    var list = root.matching
    if (list.length === 0) return
    root.disarmPointer()
    var pos = list.indexOf(root.selectedIndex)
    if (pos < 0) pos = 0
    root.selectedIndex = list[(pos + delta + list.length) % list.length]
  }

  function jump(toEnd) {
    var list = root.matching
    if (list.length === 0) return
    root.disarmPointer()
    root.selectedIndex = toEnd ? list[list.length - 1] : list[0]
  }

  function setFilter(text) {
    root.disarmPointer()
    root.filterText = text
    if (root.matching.length > 0 && root.matching.indexOf(root.selectedIndex) < 0) root.selectedIndex = root.matching[0]
  }

  function handlePointerMove(pos) {
    var list = root.matching
    if (list.length === 0 || !gate.moved(band, pos)) return
    var current = list.indexOf(root.selectedIndex)
    if (!root.scrubAnchor) root.scrubAnchor = Model.createScrubAnchor(list.length, current, pos.x, band.width)
    root.selectedIndex = list[Model.scrubPosition(list.length, current, root.scrubAnchor, pos.x)]
  }

  function requestDelete() {
    var item = root.selected
    if (root.mode !== "theme" || !item || !item.deletable) return
    root.pendingDelete = item.value
    root.confirmOpen = true
  }

  // Deletes ~/.config/mercury/themes/<name>, never the current theme or a stock one.
  function confirmDelete() {
    var name = root.pendingDelete
    root.confirmOpen = false
    root.pendingDelete = ""
    if (!/^[A-Za-z0-9][A-Za-z0-9._-]*$/.test(name)) return
    Util.capture(["bash", "-c",
      "cur=$(head -n1 -- \"$HOME/.config/mercury/theme/name\" 2>/dev/null); [[ $cur == \"$1\" ]] && { echo current; exit 1; }; " +
      "[[ -d $2/$1 ]] && { echo stock; exit 1; }; rm -rf -- \"$HOME/.config/mercury/themes/$1\"",
      "_", name, root.themesDir], function(out, code) {
      if (code !== 0) {
        Util.run(["notify-send", "-a", "Mercury", "Theme not deleted",
          String(out).trim() === "current" ? "Switch to another theme before deleting this one." : "Stock themes cannot be deleted."])
        return
      }
      // The theme before it takes the selection (the one after, for the first).
      var list = root.matching
      var pos = list.indexOf(root.indexOf(name))
      var next = pos > 0 ? root.items[list[pos - 1]] : (pos + 1 < list.length ? root.items[list[pos + 1]] : null)
      var keep = next ? next.value : ""
      root.items = root.items.filter(function(item) { return item.value !== name })
      root.loadedRows = ""
      var at = root.indexOf(keep)
      root.selectedIndex = at >= 0 ? at : 0
      root.syncVisible()
      root.refreshRows("theme")
    })
  }

  function handleKey(event) {
    if (root.confirmOpen) return confirm.handleKey(event)
    var key = event.key
    // Nothing shows before the reveal: only backing out.
    if (!root.layoutSettled) {
      if (key !== Qt.Key_Escape) return false
      root.cancel()
      return true
    }
    if (key === Qt.Key_Escape) {
      if (root.filterText !== "") root.setFilter("")
      else root.cancel()
    } else if (key === Qt.Key_Return || key === Qt.Key_Enter) {
      root.pick()
    } else if (key === Qt.Key_Delete && !(event.modifiers & (Qt.ControlModifier | Qt.AltModifier | Qt.MetaModifier))) {
      root.requestDelete()
    } else if (key === Qt.Key_Left || key === Qt.Key_Backtab || (key === Qt.Key_Tab && (event.modifiers & Qt.ShiftModifier))) {
      root.stepWrap(-1)
    } else if (key === Qt.Key_Right || key === Qt.Key_Tab) {
      root.stepWrap(1)
    } else if (key === Qt.Key_Home) {
      root.jump(false)
    } else if (key === Qt.Key_End) {
      root.jump(true)
    } else if (root.filterable && key === Qt.Key_Backspace) {
      root.setFilter(root.filterText.slice(0, -1))
    } else if (root.filterable && event.text && event.text.length === 1 && event.text.charCodeAt(0) >= 32 && event.text.charCodeAt(0) !== 127
        && !(event.modifiers & (Qt.ControlModifier | Qt.AltModifier | Qt.MetaModifier))) {
      root.setFilter(root.filterText + event.text)
    } else {
      return false
    }
    return true
  }

  OverlayWindow {
    id: panel
    shown: root.opened
    layerNamespace: "mercury-imagepicker"
    onVisibleChanged: if (panel.visible) Qt.callLater(function() { keys.forceActiveFocus() })

    MouseArea {
      anchors.fill: parent
      enabled: root.opened
      acceptedButtons: Qt.LeftButton | Qt.RightButton
      onClicked: root.cancel()
    }

    Item {
      id: keys
      anchors.fill: parent
      focus: true
      Keys.onPressed: (event) => { event.accepted = root.handleKey(event) }
    }

    // Counts presented frames while the card pre-renders: two prove its masked layers are
    // on this fresh surface.
    FrameAnimation {
      running: root.opened && !root.layoutSettled && root.renderedFrames < 2
      onTriggered: {
        root.renderedFrames += 1
        root.maybeReveal()
      }
    }

    // A preview stuck decoding must not hold an invisible picker with the keyboard.
    Timer {
      interval: 400
      running: root.opened && !root.layoutSettled && root.items.length > 0
      onTriggered: root.settleReveal()
    }

    Item {
      id: frame
      visible: root.opened && root.items.length > 0
      opacity: root.layoutSettled ? 1 : 0
      width: Math.min(parent.width - 80, root.expandedWidth + 13 * (root.sliceWidth + root.sliceSpacing) + 40)
      height: root.expandedHeight + 30 + root.bottomChromeHeight
      anchors.centerIn: parent

      // Clicks on the card's own area do not close.
      MouseArea {
        anchors.fill: parent
        enabled: root.layoutSettled
        onClicked: {}
      }

      Item {
        id: carousel
        anchors.top: parent.top
        anchors.topMargin: 30
        anchors.bottom: parent.bottom
        anchors.bottomMargin: root.bottomChromeHeight
        anchors.horizontalCenter: parent.horizontalCenter
        width: root.expandedWidth + 13 * (root.sliceWidth + root.sliceSpacing)

        readonly property real itemStep: root.sliceWidth + root.sliceSpacing
        readonly property real previewX: (width - root.expandedWidth) / 2

        Repeater {
          id: cardRepeater
          model: visibleItems
          onCountChanged: root.maybeReveal()

          delegate: Item {
            id: card
            required property int imageIndex
            required property int relativeIndex

            readonly property var entry: root.items[card.imageIndex] || null
            readonly property string thumb: card.entry ? card.entry.thumb : ""
            readonly property bool isSelected: card.imageIndex === root.selectedIndex
            readonly property bool previewReady: picture.status === Image.Ready || picture.status === Image.Error
            readonly property bool previewSettled: !card.thumb || card.previewReady
            readonly property real topLeft: root.skewOffset
            readonly property real bottomRight: card.width - root.skewOffset

            onPreviewSettledChanged: if (card.previewSettled) root.maybeReveal()
            onIsSelectedChanged: if (card.isSelected && card.previewReady) root.neighborImagesEnabled = true

            x: card.isSelected ? carousel.previewX
              : (card.relativeIndex < 0 ? carousel.previewX + card.relativeIndex * carousel.itemStep
              : carousel.previewX + root.expandedWidth + root.sliceSpacing + (card.relativeIndex - 1) * carousel.itemStep)
            y: card.isSelected ? 0 : (root.expandedHeight - root.sliceHeight) / 2
            width: card.isSelected ? root.expandedWidth : root.sliceWidth
            height: card.isSelected ? root.expandedHeight : root.sliceHeight
            z: card.isSelected ? 100 : 50 - Math.min(Math.abs(card.relativeIndex), 40)

            Item {
              id: shapeMask
              anchors.fill: parent
              visible: false
              layer.enabled: root.opened

              Shape {
                anchors.fill: parent
                antialiasing: true
                preferredRendererType: Shape.CurveRenderer
                ShapePath {
                  fillColor: "white"
                  strokeColor: "transparent"
                  startX: card.topLeft
                  startY: 0
                  PathLine { x: card.width; y: 0 }
                  PathLine { x: card.bottomRight; y: card.height }
                  PathLine { x: 0; y: card.height }
                  PathLine { x: card.topLeft; y: 0 }
                }
              }
            }

            Item {
              anchors.fill: parent
              layer.enabled: shapeMask.layer.enabled
              layer.smooth: true
              layer.effect: MultiEffect {
                maskEnabled: true
                maskSource: shapeMask
                maskThresholdMin: 0.3
                maskSpreadAtMin: 0.3
              }

              Rectangle {
                anchors.fill: parent
                color: root.dimColor
              }

              // Decoded at the expanded card's physical size off the GUI thread, and kept at
              // that size while moving so nothing reloads. The selected one is queued first.
              Image {
                id: picture
                anchors.fill: parent
                source: previewHold.held && (card.isSelected || root.neighborImagesEnabled) && card.thumb
                  ? "file://" + card.thumb.split("/").map(encodeURIComponent).join("/") : ""
                sourceSize.width: Math.ceil(root.expandedWidth * (panel.screen ? panel.screen.devicePixelRatio : 1))
                sourceSize.height: Math.ceil(root.expandedHeight * (panel.screen ? panel.screen.devicePixelRatio : 1))
                fillMode: Image.PreserveAspectCrop
                asynchronous: true
                cache: false
                smooth: true
                opacity: picture.status === Image.Ready ? 1 : 0
                onStatusChanged: {
                  if (card.isSelected && (picture.status === Image.Ready || picture.status === Image.Error)) root.neighborImagesEnabled = true
                }
              }

              // A video with no frame (no ffmpegthumbnailer).
              Text {
                anchors.centerIn: parent
                visible: !card.thumb && card.isSelected
                textFormat: Text.PlainText
                text: card.entry && card.entry.video ? "\u{f0fce}" : "\u{f02e9}"
                color: Util.alpha(root.foreground, 0.5)
                font.family: Theme.iconFamily
                font.pixelSize: UiStyle.fontDisplay * 2
              }

              Rectangle {
                anchors.fill: parent
                color: Util.alpha(root.dimColor, card.isSelected ? 0 : 0.42)
              }
            }

            Shape {
              anchors.fill: parent
              antialiasing: true
              preferredRendererType: Shape.CurveRenderer
              ShapePath {
                fillColor: "transparent"
                strokeColor: card.isSelected ? root.selectedBorder : root.unselectedBorder
                strokeWidth: card.isSelected ? 3 : 1
                startX: card.topLeft
                startY: 0
                PathLine { x: card.width; y: 0 }
                PathLine { x: card.bottomRight; y: card.height }
                PathLine { x: 0; y: card.height }
                PathLine { x: card.topLeft; y: 0 }
              }
            }

            MouseArea {
              anchors.fill: parent
              enabled: root.layoutSettled
              acceptedButtons: Qt.LeftButton
              cursorShape: Qt.PointingHandCursor
              onClicked: card.isSelected ? root.pick() : root.selectAt(card.imageIndex)
            }
          }
        }
      }

      Text {
        id: selectedLabel
        visible: root.showLabels
        anchors.top: carousel.bottom
        anchors.topMargin: 16
        anchors.horizontalCenter: carousel.horizontalCenter
        width: root.expandedWidth
        textFormat: Text.PlainText
        text: root.selected && root.matching.indexOf(root.selectedIndex) >= 0 ? root.selected.label : (root.filterText ? "No matches" : "")
        color: root.foreground
        style: Text.Outline
        styleColor: Util.alpha(root.dimColor, 0.7)
        font.family: Theme.fontFamily
        font.pixelSize: UiStyle.fontDisplay
        font.weight: Font.DemiBold
        horizontalAlignment: Text.AlignHCenter
        elide: Text.ElideRight
      }

      Text {
        visible: root.filterable && root.filterText !== ""
        anchors.top: selectedLabel.bottom
        anchors.topMargin: 8
        anchors.horizontalCenter: carousel.horizontalCenter
        width: root.expandedWidth
        textFormat: Text.PlainText
        text: root.filterText
        color: root.foreground
        opacity: 0.85
        style: Text.Outline
        styleColor: Util.alpha(root.dimColor, 0.7)
        font.family: Theme.fontFamily
        font.pixelSize: UiStyle.fontTitle
        horizontalAlignment: Text.AlignHCenter
        elide: Text.ElideRight
      }
    }

    // The scrub band: the carousel's height across the whole screen. While scrubbing a click
    // anywhere on it picks what the pointer has selected.
    Item {
      id: band
      anchors.left: parent.left
      anchors.right: parent.right
      y: frame.y + carousel.y
      height: carousel.height

      MouseArea {
        anchors.fill: parent
        enabled: root.scrubAnchor !== null
        cursorShape: Qt.PointingHandCursor
        onClicked: root.pick()
      }

      HoverHandler {
        enabled: root.opened && root.layoutSettled && !root.confirmOpen && root.items.length > 0
        onPointChanged: if (hovered) root.handlePointerMove(point.position)
        onHoveredChanged: if (!hovered) root.scrubAnchor = null
      }
    }

    ConfirmDialog {
      id: confirm
      anchors.fill: parent
      opened: root.confirmOpen
      message: "Delete the theme " + root.pendingDelete + "? Its folder in ~/.config/mercury/themes is removed."
      confirmText: "Delete"
      selectedIndex: 0
      onCanceled: {
        root.confirmOpen = false
        keys.forceActiveFocus()
      }
      onConfirmed: {
        root.confirmDelete()
        keys.forceActiveFocus()
      }
    }
  }

  IpcHandler {
    target: "imagepicker"

    function open(dir: string, resultFile: string): string {
      return root.openDir(dir, resultFile)
    }

    function openList(listFile: string, resultFile: string): string {
      return root.openList(listFile, resultFile)
    }

    function backgrounds(): string {
      return root.openMode("background")
    }

    function themes(): string {
      return root.openMode("theme")
    }

    function close(): string {
      root.close()
      return "ok"
    }
  }
}
