pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Effects
import QtQuick.Shapes
import Quickshell
import Quickshell.Io
import qs.Commons
import qs.Ui
import "ImagePickerModel.js" as Model

// Image carousel picker, port of omarchy/shell/plugins/image-picker. The selected image is
// a large card in the middle with slanted slices of its neighbours either side. Moving
// the pointer across the band scrubs through the list; typing filters by name; videos get
// a still from ffmpegthumbnailer (bin/mercury-background-thumbs), or a film mark without
// it. On the focused output.
// Keys: Left/Right or Tab/Shift+Tab move, Home/End, Enter picks, Esc clears the filter then
// closes, Delete removes the selected theme (themes mode, user themes only, after a
// confirmation). A click on a slice selects it; a click on the selected card picks it.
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

  property bool opened: false
  // "file" (write resultFile), "background" or "theme".
  property string mode: "file"
  property string resultFile: ""
  property string title: ""
  property var items: []
  property bool loading: false
  property int selectedIndex: 0
  property string filterText: ""
  property string preselect: ""
  property var scrubAnchor: null
  property bool confirmOpen: false
  property string pendingDelete: ""
  property int serial: 0

  readonly property string binDir: Quickshell.shellDir + "/../bin"
  readonly property string themesDir: Quickshell.shellDir + "/../themes"
  readonly property var matching: Model.matchingIndices(root.items, root.filterText)
  readonly property var selected: root.items[root.selectedIndex] || null

  readonly property real expandedWidth: Math.min(Math.round(panel.width * 0.42), UiStyle.space(760))
  readonly property real expandedHeight: Math.round(root.expandedWidth * 9 / 16)
  readonly property real sliceWidth: Math.round(root.expandedWidth * 0.11)
  readonly property real sliceHeight: Math.round(root.expandedHeight * 0.82)
  readonly property real sliceSpacing: UiStyle.space(8)
  readonly property real skew: Math.round(root.sliceHeight * 0.12)

  ListModel {
    id: visibleItems
  }

  // The decoded previews (about 15 full-card bitmaps) are dropped a minute after closing.
  PreviewHold {
    id: previewHold
    active: root.opened
  }

  function syncVisible() {
    Model.syncWindow(visibleItems, Model.visibleWindow(root.matching, root.selectedIndex, 7))
  }

  onMatchingChanged: {
    if (root.matching.length > 0 && root.matching.indexOf(root.selectedIndex) < 0) root.selectedIndex = root.matching[0]
    root.syncVisible()
  }
  onSelectedIndexChanged: root.syncVisible()

  function show(mode, title, argv, resultFile, preselect) {
    root.serial += 1
    var mine = root.serial
    root.mode = mode
    root.title = title
    root.resultFile = resultFile || ""
    root.preselect = preselect || ""
    root.filterText = ""
    root.items = []
    root.selectedIndex = 0
    root.confirmOpen = false
    root.scrubAnchor = null
    root.loading = true
    root.opened = true
    gate.reset()
    Util.capture(argv, function(out) {
      if (mine !== root.serial) return
      root.loading = false
      root.applyRows(out)
    })
  }

  function applyRows(text) {
    var keep = root.selected ? root.selected.value : root.preselect
    root.items = Model.parseRows(text)
    var at = 0
    for (let i = 0; i < root.items.length; i++) {
      if (root.items[i].value === keep) at = i
    }
    root.selectedIndex = at
    root.syncVisible()
  }

  function expandDir(dir) {
    var d = String(dir || "")
    if (d.indexOf("~/") === 0) d = Quickshell.env("HOME") + d.slice(1)
    return d
  }

  function openDir(dir, resultFile) {
    var d = root.expandDir(dir)
    if (!d || !resultFile) return "invalid"
    root.show("file", "", ["bash", "-c",
      "find -L \"$1\" -maxdepth 1 -type f \\( -iname '*.jpg' -o -iname '*.jpeg' -o -iname '*.png' -o -iname '*.webp' " +
      "-o -iname '*.gif' -o -iname '*.bmp' -o -iname '*.mp4' -o -iname '*.m4v' -o -iname '*.mov' -o -iname '*.webm' " +
      "-o -iname '*.mkv' -o -iname '*.avi' \\) -print | sort | \"$2\" -",
      "_", d, root.binDir + "/mercury-background-thumbs"], resultFile, "")
    return "ok"
  }

  function openList(listFile, resultFile) {
    if (!listFile || !resultFile) return "invalid"
    root.show("file", "", ["bash", "-c", "\"$2\" - < \"$1\"", "_", root.expandDir(listFile),
      root.binDir + "/mercury-background-thumbs"], resultFile, "")
    return "ok"
  }

  function openBackgrounds() {
    Util.capture(["head", "-n", "1", "--", Quickshell.env("HOME") + "/.config/mercury/theme/background"], function(current) {
      root.show("background", "Background", ["bash", "-c", "\"$1/mercury-background-list\" | \"$1/mercury-background-thumbs\" -",
        "_", root.binDir], "", String(current).trim())
    })
    return "ok"
  }

  // One line per theme: name, preview (preview.* in the theme, else its first still), label,
  // and 1 when it is a user theme with no stock twin (only those can be deleted here).
  function openThemes() {
    Util.capture(["head", "-n", "1", "--", Quickshell.env("HOME") + "/.config/mercury/theme/name"], function(current) {
      root.show("theme", "Theme", ["bash", "-c",
        "user=\"$HOME/.config/mercury/themes\"; repo=$2; " +
        "\"$1/mercury-theme-list\" | while IFS= read -r n; do " +
        "  prev=''; for d in \"$user/$n\" \"$repo/$n\"; do for f in \"$d\"/preview.png \"$d\"/preview.jpg \"$d\"/preview.webp; do " +
        "    [[ -f $f ]] && { prev=$f; break 2; }; done; done; " +
        "  [[ -n $prev ]] || prev=$(find -L \"$user/$n/backgrounds\" \"$repo/$n/backgrounds\" -maxdepth 1 -type f " +
        "    \\( -iname '*.jpg' -o -iname '*.jpeg' -o -iname '*.png' -o -iname '*.webp' \\) 2>/dev/null | sort | head -n 1); " +
        "  label=$(sed -E 's/[-_]+/ /g; s/\\b(.)/\\u\\1/g' <<<\"$n\"); " +
        "  del=0; [[ -d $user/$n && ! -d $repo/$n ]] && del=1; " +
        "  printf '%s\\t%s\\t%s\\t%s\\n' \"$n\" \"$prev\" \"$label\" \"$del\"; done",
        "_", root.binDir, root.themesDir], "", String(current).trim())
    })
    return "ok"
  }

  function close() {
    root.opened = false
    root.confirmOpen = false
    root.serial += 1
  }

  function cancel() {
    root.close()
  }

  function pick() {
    var item = root.selected
    if (!item || root.matching.indexOf(root.selectedIndex) < 0) return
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
    if (index >= 0 && index < root.items.length) root.selectedIndex = index
  }

  function step(delta) {
    var list = root.matching
    if (list.length === 0) return
    var pos = list.indexOf(root.selectedIndex)
    if (pos < 0) pos = 0
    root.selectedIndex = list[Math.max(0, Math.min(list.length - 1, pos + delta))]
    root.scrubAnchor = null
    gate.reset()
  }

  function scrub(x) {
    var list = root.matching
    if (list.length === 0) return
    var pos = list.indexOf(root.selectedIndex)
    if (pos < 0) pos = 0
    if (!root.scrubAnchor) {
      root.scrubAnchor = Model.createScrubAnchor(list.length, pos, x, band.width)
      return
    }
    root.selectedIndex = list[Model.scrubPosition(list.length, pos, root.scrubAnchor, x)]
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
      root.items = root.items.filter(function(item) { return item.value !== name })
      root.selectedIndex = Math.min(root.selectedIndex, Math.max(0, root.items.length - 1))
      root.syncVisible()
    })
  }

  function handleKey(event) {
    if (root.confirmOpen) return confirm.handleKey(event)
    var key = event.key
    if (key === Qt.Key_Escape) {
      if (root.filterText !== "") root.filterText = ""
      else root.cancel()
    } else if (key === Qt.Key_Return || key === Qt.Key_Enter) {
      root.pick()
    } else if (key === Qt.Key_Delete) {
      root.requestDelete()
    } else if (key === Qt.Key_Left || key === Qt.Key_Backtab || (key === Qt.Key_Tab && (event.modifiers & Qt.ShiftModifier))) {
      root.step(-1)
    } else if (key === Qt.Key_Right || key === Qt.Key_Tab) {
      root.step(1)
    } else if (key === Qt.Key_Home) {
      root.step(-root.items.length)
    } else if (key === Qt.Key_End) {
      root.step(root.items.length)
    } else if (key === Qt.Key_Backspace) {
      root.filterText = root.filterText.slice(0, -1)
    } else if (event.text && event.text.length === 1 && event.text.charCodeAt(0) >= 32 && event.text.charCodeAt(0) !== 127
        && !(event.modifiers & (Qt.ControlModifier | Qt.AltModifier | Qt.MetaModifier))) {
      root.filterText += event.text
    } else {
      return false
    }
    return true
  }

  PointerMoveGate {
    id: gate
    threshold: 6
  }

  OverlayWindow {
    id: panel
    shown: root.opened
    layerNamespace: "mercury-imagepicker"
    onVisibleChanged: if (panel.visible) Qt.callLater(function() { keys.forceActiveFocus() })

    Rectangle {
      anchors.fill: parent
      color: UiStyle.scrim
    }

    MouseArea {
      anchors.fill: parent
      acceptedButtons: Qt.LeftButton | Qt.RightButton
      onClicked: root.cancel()
    }

    Item {
      id: keys
      anchors.fill: parent
      focus: true
      Keys.onPressed: (event) => { event.accepted = root.handleKey(event) }
    }

    Text {
      anchors.horizontalCenter: parent.horizontalCenter
      anchors.bottom: band.top
      anchors.bottomMargin: UiStyle.space(24)
      visible: root.title !== ""
      textFormat: Text.PlainText
      text: root.title
      color: Theme.muted
      font.family: Theme.fontFamily
      font.pixelSize: UiStyle.fontTitle
    }

    // The carousel band: scrubbing happens anywhere across it.
    Item {
      id: band
      anchors.centerIn: parent
      width: parent.width
      height: root.expandedHeight

      MouseArea {
        anchors.fill: parent
        hoverEnabled: true
        acceptedButtons: Qt.LeftButton | Qt.RightButton
        onPositionChanged: (mouse) => {
          if (gate.moved(band, mouse)) root.scrub(mouse.x)
        }
        onExited: root.scrubAnchor = null
        onClicked: root.cancel()
      }

      Item {
        id: cards
        anchors.fill: parent
        readonly property real previewX: (width - root.expandedWidth) / 2
        readonly property real step: root.sliceWidth + root.sliceSpacing

        Repeater {
          model: visibleItems

          delegate: Item {
            id: card
            required property int imageIndex
            required property int relativeIndex

            readonly property var entry: root.items[card.imageIndex] || null
            readonly property bool isSelected: card.imageIndex === root.selectedIndex
            readonly property real topLeft: root.skew
            readonly property real bottomRight: card.width - root.skew

            x: card.isSelected ? cards.previewX
              : (card.relativeIndex < 0 ? cards.previewX + card.relativeIndex * cards.step - root.skew / 2
              : cards.previewX + root.expandedWidth + root.sliceSpacing + (card.relativeIndex - 1) * cards.step - root.skew / 2)
            y: card.isSelected ? 0 : (root.expandedHeight - root.sliceHeight) / 2
            width: card.isSelected ? root.expandedWidth : root.sliceWidth + root.skew
            height: card.isSelected ? root.expandedHeight : root.sliceHeight
            z: card.isSelected ? 100 : 50 - Math.abs(card.relativeIndex)

            Behavior on x {
              NumberAnimation { duration: UiStyle.duration(160); easing.type: Easing.OutCubic }
            }
            Behavior on width {
              NumberAnimation { duration: UiStyle.duration(160); easing.type: Easing.OutCubic }
            }

            Item {
              id: shapeMask
              anchors.fill: parent
              visible: false
              layer.enabled: true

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
              layer.enabled: true
              layer.smooth: true
              layer.effect: MultiEffect {
                maskEnabled: true
                maskSource: shapeMask
                maskThresholdMin: 0.3
                maskSpreadAtMin: 0.3
              }

              Rectangle {
                anchors.fill: parent
                color: Theme.surface
              }

              Image {
                id: picture
                anchors.fill: parent
                source: previewHold.held && card.entry && card.entry.thumb ? "file://" + card.entry.thumb.split("/").map(encodeURIComponent).join("/") : ""
                sourceSize.width: Math.ceil(root.expandedWidth * (panel.screen ? panel.screen.devicePixelRatio : 1))
                sourceSize.height: Math.ceil(root.expandedHeight * (panel.screen ? panel.screen.devicePixelRatio : 1))
                fillMode: Image.PreserveAspectCrop
                asynchronous: true
                cache: false
                smooth: true
              }

              Text {
                anchors.centerIn: parent
                visible: picture.status !== Image.Ready && card.isSelected
                textFormat: Text.PlainText
                text: card.entry && card.entry.video ? "\u{f0fce}" : "\u{f02e9}"
                color: Theme.muted
                font.family: Theme.iconFamily
                font.pixelSize: UiStyle.fontDisplay * 2
              }

              Rectangle {
                anchors.fill: parent
                color: Util.alpha(Theme.background, card.isSelected ? 0 : 0.42)
              }
            }

            Shape {
              anchors.fill: parent
              antialiasing: true
              preferredRendererType: Shape.CurveRenderer
              ShapePath {
                fillColor: "transparent"
                strokeColor: card.isSelected ? Theme.accent : Util.alpha(Theme.foreground, 0.2)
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
              acceptedButtons: Qt.LeftButton
              cursorShape: Qt.PointingHandCursor
              onClicked: card.isSelected ? root.pick() : root.selectAt(card.imageIndex)
            }

            // Videos carry a film mark in the corner.
            Text {
              anchors.right: parent.right
              anchors.bottom: parent.bottom
              anchors.margins: UiStyle.gapMd + root.skew
              visible: card.isSelected && card.entry !== null && card.entry.video
              textFormat: Text.PlainText
              text: "\u{f0fce}"
              color: Theme.foreground
              style: Text.Outline
              styleColor: Util.alpha(Theme.background, 0.7)
              font.family: Theme.iconFamily
              font.pixelSize: UiStyle.fontTitle + 4
            }
          }
        }
      }
    }

    Column {
      anchors.top: band.bottom
      anchors.topMargin: UiStyle.space(16)
      anchors.horizontalCenter: parent.horizontalCenter
      width: root.expandedWidth
      spacing: UiStyle.gapSm

      Text {
        width: parent.width
        textFormat: Text.PlainText
        text: root.loading ? "Loading..."
          : (root.items.length === 0 ? "Nothing to pick here"
          : (root.matching.length === 0 ? "No match" : (root.selected ? root.selected.label : "")))
        color: Theme.foreground
        style: Text.Outline
        styleColor: Util.alpha(Theme.background, 0.7)
        font.family: Theme.fontFamily
        font.pixelSize: UiStyle.fontDisplay
        font.weight: Font.DemiBold
        horizontalAlignment: Text.AlignHCenter
        elide: Text.ElideRight
      }

      Text {
        width: parent.width
        visible: root.filterText !== ""
        textFormat: Text.PlainText
        text: root.filterText
        color: Theme.accent
        font.family: Theme.fontFamily
        font.pixelSize: UiStyle.fontTitle
        horizontalAlignment: Text.AlignHCenter
      }

      Text {
        width: parent.width
        textFormat: Text.PlainText
        text: "Enter pick   Left/Right move   type to filter   Esc close"
          + (root.mode === "theme" && root.selected && root.selected.deletable ? "   Delete remove theme" : "")
        color: Theme.muted
        font.family: Theme.fontFamily
        font.pixelSize: UiStyle.fontSmall
        horizontalAlignment: Text.AlignHCenter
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
      return root.openBackgrounds()
    }

    function themes(): string {
      return root.openThemes()
    }

    function close(): string {
      root.close()
      return "ok"
    }
  }
}
