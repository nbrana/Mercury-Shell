pragma ComponentBehavior: Bound

import QtQuick
import Quickshell
import Quickshell.Wayland
import qs.Commons

// Keyboard-focusable panel hung off a bar chip, on a layer-shell surface (not an
// xdg-popup, which only gets keys after a click routes focus through the bar).
//
// API
//   bar          the bar PanelWindow. Reads bar.position ("top" | "bottom" | "left" |
//                "right", default top), bar.activePanel (open state, one panel per bar),
//                bar.margins and optional bar.cyclePanel(panelId, step) for Tab.
//   anchorItem   the chip on the bar the card hangs from.
//   panelId      name stored in bar.activePanel while open.
//   title        header text ("" hides the header); headerControl: Component shown at
//                the header's trailing edge (a ToggleSwitch, a button).
//   panelWidth   card width (UiStyle.panelWidth by default).
//   padding, gap (bar edge to card), margin (screen edge to card), spacing (rows).
//   content      optional Component built lazily on first open (loadedContent is it);
//                plain children go in the default slot, a Column, and are built eagerly.
//   opened (read-only), visible == opened; open(), close(), toggle().
//   keysBlocked  set true while the content owns the keyboard (an open dropdown); the
//                panel then only handles Esc and Tab.
//   signal textKey(string text, int modifiers): printable keys the panel did not use.
//
// Keyboard: Exclusive focus for a moment on open (so focus arrives without a click),
// then OnDemand. j/k/Up/Down move the cursor between rows, h/l/Left/Right adjust the
// row under it (a slider) or move, Home/End jump, Enter/Space activate, Tab/Shift+Tab
// open the next/previous panel on the bar, Esc closes (or leaves a text field first).
//
// Rows: any descendant with `panelFocusable: true` that is visible and enabled is a
// row, in tree order (PanelRow, Slider, Button with panelFocusable set, ...). A row has
// a writable `hasCursor`, and optionally panelActivate(modifiers), panelAdjust(step)
// and an `ownerPanel` property the panel fills in (PanelRegistry.panelFor(item) finds it). registerRow(item) / unregisterRow(item)
// add rows that live outside the content tree. Rows call panel.hoverRow(item, mouse)
// from onPositionChanged so the pointer moves the same single cursor.
//
// Dismissal: a click anywhere on the screen outside the card (the surface covers the
// screen minus the bar's exclusive zone, so bar chips stay clickable) closes it, and a
// transparent catcher surface on every other screen does the same.
PanelWindow {
  id: root

  property var bar: null
  property Item anchorItem: null
  property string panelId: ""
  property string title: ""
  property Component headerControl: null
  property Component content: null
  property real panelWidth: UiStyle.panelWidth
  property int padding: UiStyle.panelPadding
  property int gap: UiStyle.panelGap
  property int margin: UiStyle.panelMargin
  property int spacing: 6
  property bool keysBlocked: false

  default property alias body: contentColumn.data
  readonly property var loadedContent: contentLoader.item
  readonly property alias contentArea: contentColumn

  property bool localOpen: false
  readonly property bool opened: (root.bar && root.bar.activePanel !== undefined)
    ? root.bar.activePanel === root.panelId && root.panelId !== ""
    : root.localOpen
  readonly property string barPosition: {
    var p = root.bar && root.bar.position ? String(root.bar.position) : "top"
    return (p === "bottom" || p === "left" || p === "right") ? p : "top"
  }
  readonly property bool vertical: barPosition === "left" || barPosition === "right"

  property var cursorItem: null
  property var extraRows: []
  property bool contentRequested: false
  property bool focusPrimed: false

  signal textKey(string text, int modifiers)

  function open() {
    if (root.bar && root.bar.activePanel !== undefined) root.bar.activePanel = root.panelId
    else root.localOpen = true
  }

  function close() {
    if (root.bar && root.bar.activePanel !== undefined) {
      if (root.bar.activePanel === root.panelId) root.bar.activePanel = ""
    } else {
      root.localOpen = false
    }
  }

  function toggle() {
    if (root.opened) root.close()
    else root.open()
  }

  function registerRow(item) {
    if (!item || root.extraRows.indexOf(item) >= 0) return
    root.extraRows = root.extraRows.concat([item])
  }

  function unregisterRow(item) {
    var i = root.extraRows.indexOf(item)
    if (i < 0) return
    var next = root.extraRows.slice()
    next.splice(i, 1)
    root.extraRows = next
    if (root.cursorItem === item) root.setCursor(null)
  }

  // --- rows and the cursor ---------------------------------------------------

  // Untyped view of an item, so duck-typed row hooks are looked up at run time.
  function asVar(item): var {
    return item
  }

  function isRow(item) {
    return !!item && item.panelFocusable === true && item.visible && item.enabled !== false
  }

  function collectInto(item, out) {
    var kids = item.children
    for (var i = 0; i < kids.length; i++) {
      var kid = kids[i]
      if (!kid || !kid.visible) continue
      if (kid.panelFocusable === true) {
        if (kid.enabled !== false) {
          if (kid.ownerPanel !== undefined && kid.ownerPanel !== root) kid.ownerPanel = root
          out.push(kid)
        }
        continue
      }
      root.collectInto(kid, out)
    }
  }

  function rows() {
    var out = []
    root.collectInto(contentColumn, out)
    for (var i = 0; i < root.extraRows.length; i++) {
      if (root.isRow(root.extraRows[i]) && out.indexOf(root.extraRows[i]) < 0) out.push(root.extraRows[i])
    }
    return out
  }

  function setCursor(item) {
    if (root.cursorItem === item) return
    var old = root.cursorItem
    if (old && old.hasCursor !== undefined) old.hasCursor = false
    root.cursorItem = item
    if (item && item.hasCursor !== undefined) item.hasCursor = true
    if (item) root.ensureVisible(item)
  }

  function moveCursor(step) {
    var list = root.rows()
    if (list.length === 0) return
    var i = list.indexOf(root.cursorItem)
    if (i < 0) i = step > 0 ? 0 : list.length - 1
    else i = Math.max(0, Math.min(list.length - 1, i + step))
    gate.reset()
    root.setCursor(list[i])
  }

  function jumpCursor(toEnd) {
    var list = root.rows()
    if (list.length === 0) return
    gate.reset()
    root.setCursor(list[toEnd ? list.length - 1 : 0])
  }

  function activateCursor(modifiers) {
    var item = root.asVar(root.cursorItem)
    if (!root.isRow(item)) return
    if (typeof item.panelActivate === "function") item.panelActivate(modifiers)
    else if (typeof item.activated === "function") item.activated()
    else if (typeof item.clicked === "function") item.clicked()
  }

  function adjustCursor(step) {
    var item = root.asVar(root.cursorItem)
    if (root.isRow(item) && typeof item.panelAdjust === "function") {
      item.panelAdjust(step)
      return true
    }
    return false
  }

  // Rows call this from onPositionChanged; only real pointer movement takes the cursor.
  function hoverRow(item, mouse) {
    if (gate.moved(item, mouse)) root.setCursor(item)
  }

  function ensureVisible(item) {
    if (!item || !flick.contentItem) return
    var p = item.mapToItem(flick.contentItem, 0, 0)
    if (p.y < flick.contentY) flick.contentY = Math.max(0, p.y)
    else if (p.y + item.height > flick.contentY + flick.height)
      flick.contentY = Math.min(Math.max(0, flick.contentHeight - flick.height), p.y + item.height - flick.height)
  }

  function cyclePanel(step) {
    if (root.bar && typeof root.bar.cyclePanel === "function") root.bar.cyclePanel(root.panelId, step)
    else PanelRegistry.cycle(root, step)
  }

  // Whether the focused item is a text editor that should keep letters and arrows.
  function editingText(item) {
    return !!item && item !== keyCatcher && item.cursorPosition !== undefined && item.readOnly !== true
  }

  function handleKey(event) {
    var focused = keyCatcher.Window.activeFocusItem
    var editing = root.editingText(focused)
    var k = event.key
    if (k === Qt.Key_Escape) {
      if (editing) keyCatcher.forceActiveFocus()
      else root.close()
      event.accepted = true
      return
    }
    if (k === Qt.Key_Tab || k === Qt.Key_Backtab) {
      root.cyclePanel((k === Qt.Key_Backtab || (event.modifiers & Qt.ShiftModifier)) ? -1 : 1)
      event.accepted = true
      return
    }
    if (editing || root.keysBlocked) return
    if (event.modifiers & (Qt.ControlModifier | Qt.AltModifier | Qt.MetaModifier)) return
    var t = event.text
    if (k === Qt.Key_Down || t === "j") root.moveCursor(1)
    else if (k === Qt.Key_Up || t === "k") root.moveCursor(-1)
    else if (k === Qt.Key_Right || t === "l") {
      if (!root.adjustCursor(1)) root.moveCursor(1)
    } else if (k === Qt.Key_Left || t === "h") {
      if (!root.adjustCursor(-1)) root.moveCursor(-1)
    } else if (k === Qt.Key_Home) root.jumpCursor(false)
    else if (k === Qt.Key_End) root.jumpCursor(true)
    else if (k === Qt.Key_Return || k === Qt.Key_Enter || k === Qt.Key_Space) root.activateCursor(event.modifiers)
    else if (t && t.length === 1) {
      root.textKey(t, event.modifiers)
      return
    } else return
    event.accepted = true
  }

  onOpenedChanged: {
    if (root.opened) {
      if (root.content) root.contentRequested = true
      root.focusPrimed = false
      primeTimer.restart()
      gate.reset()
      flick.contentY = 0
      Qt.callLater(function() {
        if (root.opened) keyCatcher.forceActiveFocus()
      })
    } else {
      primeTimer.stop()
      root.focusPrimed = false
      root.setCursor(null)
    }
  }

  Component.onCompleted: PanelRegistry.add(root)
  Component.onDestruction: PanelRegistry.remove(root)

  Timer {
    id: primeTimer
    interval: 75
    onTriggered: if (root.opened) root.focusPrimed = true
  }

  PointerMoveGate {
    id: gate
    referenceItem: card
  }

  // --- surface ---------------------------------------------------------------

  screen: root.bar && root.bar.screen ? root.bar.screen : null
  readonly property string screenName: root.bar && root.bar.screen ? String(root.bar.screen.name) : ""
  visible: root.opened
  color: "transparent"
  // Normal: placed inside the usable area, so it never covers the bar.
  exclusionMode: ExclusionMode.Normal
  exclusiveZone: 0
  anchors {
    top: true
    bottom: true
    left: true
    right: true
  }
  WlrLayershell.namespace: "mercury-panel"
  WlrLayershell.layer: WlrLayer.Overlay
  WlrLayershell.keyboardFocus: root.opened
    ? (root.focusPrimed ? WlrKeyboardFocus.OnDemand : WlrKeyboardFocus.Exclusive)
    : WlrKeyboardFocus.None

  // Keeps anchorPos reactive: mapToItem alone is evaluated once.
  TransformWatcher {
    id: anchorWatcher
    a: root.bar && root.bar.contentItem ? root.bar.contentItem : null
    b: root.anchorItem
  }

  readonly property point anchorPos: {
    var unused = anchorWatcher.transform
    if (!root.anchorItem || !root.bar || !root.bar.contentItem) return Qt.point(0, 0)
    var p = root.anchorItem.mapToItem(root.bar.contentItem, 0, 0)
    var m = root.bar.margins
    return Qt.point(p.x + (m ? m.left : 0), p.y + (m ? m.top : 0))
  }
  readonly property real anchorW: root.anchorItem ? root.anchorItem.width : 0
  readonly property real anchorH: root.anchorItem ? root.anchorItem.height : 0

  readonly property real headerHeight: header.visible ? header.implicitHeight + root.spacing : 0
  readonly property real wantedHeight: root.padding * 2 + root.headerHeight + contentColumn.implicitHeight
  readonly property real availableHeight: root.vertical
    ? root.height - root.margin * 2
    : root.height - root.gap - root.margin
  readonly property real cardHeight: Math.max(root.padding * 2, Math.min(root.wantedHeight, root.availableHeight))
  readonly property real cardWidth: Math.min(root.panelWidth, Math.max(120, root.width - root.margin * 2 - (root.vertical ? root.gap : 0)))

  readonly property point cardPos: {
    var x = 0
    var y = 0
    if (root.barPosition === "left") {
      x = root.gap
      y = root.anchorPos.y + root.anchorH / 2 - root.cardHeight / 2
    } else if (root.barPosition === "right") {
      x = root.width - root.cardWidth - root.gap
      y = root.anchorPos.y + root.anchorH / 2 - root.cardHeight / 2
    } else if (root.barPosition === "bottom") {
      x = root.anchorPos.x + root.anchorW / 2 - root.cardWidth / 2
      y = root.height - root.cardHeight - root.gap
    } else {
      x = root.anchorPos.x + root.anchorW / 2 - root.cardWidth / 2
      y = root.gap
    }
    if (!root.vertical) x = Math.max(root.margin, Math.min(x, root.width - root.cardWidth - root.margin))
    else y = Math.max(root.margin, Math.min(y, root.height - root.cardHeight - root.margin))
    return Qt.point(Math.round(x), Math.round(y))
  }

  // Outside the card: close. Pressed, not clicked, so a drag that starts outside closes too.
  MouseArea {
    anchors.fill: parent
    enabled: root.opened
    acceptedButtons: Qt.AllButtons
    onPressed: root.close()
  }

  Rectangle {
    id: card
    x: root.cardPos.x
    y: root.cardPos.y
    width: root.cardWidth
    height: root.cardHeight
    color: Theme.background
    border.color: Theme.surface
    border.width: 1
    radius: Theme.radius
    clip: true

    opacity: root.opened ? 1 : 0
    scale: root.opened ? 1 : 0.97
    Behavior on opacity {
      NumberAnimation { duration: UiStyle.duration(140); easing.type: Easing.OutCubic }
    }
    Behavior on scale {
      NumberAnimation { duration: UiStyle.duration(140); easing.type: Easing.OutCubic }
    }

    // Swallows clicks so they do not reach the dismissal area behind the card.
    MouseArea {
      anchors.fill: parent
      acceptedButtons: Qt.AllButtons
    }

    Item {
      id: keyCatcher
      anchors.fill: parent
      anchors.margins: root.padding
      focus: true
      Keys.priority: Keys.BeforeItem
      Keys.onPressed: (event) => root.handleKey(event)

      Item {
        id: header
        visible: root.title !== "" || root.headerControl !== null
        width: parent.width
        implicitHeight: Math.max(titleText.implicitHeight, headerLoader.implicitHeight)
        height: implicitHeight

        Text {
          id: titleText
          anchors.left: parent.left
          anchors.right: headerLoader.left
          anchors.rightMargin: UiStyle.gapMd
          anchors.verticalCenter: parent.verticalCenter
          text: root.title
          textFormat: Text.PlainText
          elide: Text.ElideRight
          color: Theme.foreground
          font.family: Theme.fontFamily
          font.pixelSize: UiStyle.fontTitle
          font.bold: true
        }

        Loader {
          id: headerLoader
          anchors.right: parent.right
          anchors.verticalCenter: parent.verticalCenter
          sourceComponent: root.headerControl
        }
      }

      Flickable {
        id: flick
        anchors.top: header.visible ? header.bottom : parent.top
        anchors.topMargin: header.visible ? root.spacing : 0
        anchors.left: parent.left
        anchors.right: parent.right
        anchors.bottom: parent.bottom
        contentWidth: width
        contentHeight: contentColumn.implicitHeight
        boundsBehavior: Flickable.StopAtBounds
        clip: true
        interactive: contentHeight > height
        onContentHeightChanged: gate.reset()

        Column {
          id: contentColumn
          // Marker rows use to find their panel when they are not discovered yet.
          property var mercuryPanel: root
          width: flick.width
          spacing: root.spacing

          Loader {
            id: contentLoader
            width: parent.width
            active: !!root.content && (root.opened || root.contentRequested)
            visible: active
            sourceComponent: root.content
          }
        }
      }

      // Thin scroll indicator when the content overflows.
      Rectangle {
        visible: flick.interactive
        anchors.right: flick.right
        anchors.rightMargin: -Math.round(root.padding / 2)
        y: flick.y + flick.visibleArea.yPosition * flick.height
        width: 3
        height: Math.max(12, flick.visibleArea.heightRatio * flick.height)
        radius: 1.5
        color: UiStyle.hoverBorder
      }
    }
  }

  // Clicks on other screens close the panel too: input is hit-tested per output, so
  // this surface cannot see them. Keyboard focus None so crossing them keeps focus here.
  property Variants otherScreenCatchers: Variants {
    model: root.opened ? Quickshell.screens : []

    delegate: Component {
      PanelWindow {
        required property var modelData

        screen: modelData
        visible: root.opened && root.screenName !== "" && String(modelData.name) !== root.screenName
        color: "transparent"
        exclusionMode: ExclusionMode.Ignore
        anchors {
          top: true
          bottom: true
          left: true
          right: true
        }
        WlrLayershell.namespace: "mercury-panel-dismiss"
        WlrLayershell.layer: WlrLayer.Top
        WlrLayershell.keyboardFocus: WlrKeyboardFocus.None

        MouseArea {
          anchors.fill: parent
          acceptedButtons: Qt.AllButtons
          onPressed: root.close()
        }
      }
    }
  }
}
