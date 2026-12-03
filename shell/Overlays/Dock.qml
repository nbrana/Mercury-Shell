import QtQuick
import Quickshell
import Quickshell.Io
import Quickshell.Wayland
import qs.Commons
import qs.Services
import qs.Ui
import "DockModel.js" as Model

// Dock, one per monitor (shell.qml makes one per screen with Variants; modelData is the screen).
// Shows an apps button (opens DockAppGrid.qml), the pinned apps (Config "dock.pinned", desktop
// ids), the running windows on this monitor grouped by app id, then minimised windows (niri
// workspace "minimized").
// Config: dock.position (top|bottom|left|right), dock.visibility (always|first-app|hidden|off;
// hidden slides the dock off its edge until the pointer reaches it; see "Auto-hide" below), dock.backdrop, dock.pinned.
// Mouse: left click focuses the next window of a running app, restores a minimised one, or
// launches a pinned app that is not running (the icon pulses). Right click opens the item's
// menu. Middle click minimises (or restores). Drag a pinned icon along the dock to reorder the
// pins. Drag the dock itself (any gap or padding) to another edge, which is previewed by
// DockMovePreview.qml; the bar's edge is never a target.
// IPC target `dock` (handled only by the focused monitor's copy): toggle, show, hide, status,
// position(p), visibility(v), pin(id), unpin(id), minimize(), apps(), grid().
Scope {
  id: dock

  required property var modelData

  PanelWindow {
    id: root

    property var modelData: dock.modelData

    readonly property string screenName: root.modelData.name
    readonly property string dockPosition: Model.normalizePosition(Config.get("dock.position", "bottom"))
    readonly property string barPosition: Model.normalizePosition(Config.get("bar.position", "top"))
    readonly property bool vertical: Model.isVertical(root.dockPosition)
    readonly property string dockVisibility: Model.normalizeVisibility(Config.get("dock.visibility", "always"))
    readonly property bool backdrop: Config.get("dock.backdrop", true) !== false
    readonly property var pinnedList: Model.pinnedIds(Config.get("dock.pinned", []))
    readonly property bool minimizedReady: Model.hasNamedWorkspace(Niri.workspaces, Model.MINIMIZED_WORKSPACE)
    readonly property int pad: Theme.radius
    // The gap between the card and the screen edge, inside the window.
    readonly property int edgeMargin: root.pad
    readonly property int gap: Theme.radius / 2
    // Auto-hide, after Omarchy's dock (plugins/dock/DockWindow.qml). The window never resizes
    // or moves: it spans the dock's edge, a little deeper than the card, and an input mask
    // limits it to what is on screen. Hiding slides the card past the edge (`tuck`). A hidden
    // dock leaves a thin hover strip along the edge; revealed, the zone reaches around the card
    // by `reach`, and a short timer keeps the dock out across the gaps between its parts.
    readonly property int reach: Math.round((root.cell + root.gap) / 2)
    readonly property int stripDepth: (root.gap + 2) * 2
    readonly property int cell: Theme.barHeight + Theme.radius
    readonly property int step: root.cell + Math.round(root.pad / 2)
    readonly property int menuWidth: UiStyle.space(190)
    readonly property int menuInset: UiStyle.space(4)

    property bool shown: true
    property bool revealed: false
    // A dock that has just moved to another edge stays out a moment, so it is seen to arrive.
    property bool holdOpen: false
    property string pulseKey: ""
    // Drag state. dragIndex is the pinned icon being reordered (-1 for none).
    property int dragIndex: -1
    property int dropIndex: -1
    property real dragOffset: 0
    property bool movingDock: false
    property string moveEdge: ""
    // The item whose menu is open (by key), and where that menu's icon sits in card coordinates.
    property string menuKey: ""
    property point menuPoint: Qt.point(0, 0)

    readonly property var items: root.buildItems()
    readonly property var menuItem: {
      if (root.menuKey === "") return null
      return root.items.find(function(i) { return i.key === root.menuKey }) || null
    }
    readonly property bool menuOpen: root.menuItem !== null
    readonly property var menuEntry: root.menuItem ? root.entryFor(root.menuItem.key) : null
    readonly property bool menuLive: !!root.menuItem && root.menuItem.windows.some(function(w) { return !w.minimized })
    readonly property bool menuMinimizedOnly: !!root.menuItem && root.menuItem.windows.length > 0 && !root.menuLive
    readonly property bool dragging: root.dragIndex >= 0 || root.movingDock
    readonly property int runningHere: root.countRunning()
    readonly property bool autohide: root.dockVisibility === "hidden"
    readonly property bool collapsed: root.autohide && !root.revealed && !root.menuOpen && !root.dragging && !root.holdOpen
    readonly property bool wantVisible: root.shown && root.dockVisibility !== "off"
        && (root.dockVisibility !== "first-app" || root.runningHere > 0)
    // Room the open menu needs beyond the card, on the side toward the screen's middle.
    readonly property int menuExtent: root.menuOpen
        ? (root.vertical ? root.menuWidth : menuBox.height) + root.gap : 0
    // How deep the window is, across its edge: the margin, the card, then room for the open
    // menu or the hover zone, whichever is more.
    readonly property int thickness: root.edgeMargin + (root.vertical ? card.width : card.height)
        + Math.max(root.menuExtent, root.reach)

    screen: root.modelData
    visible: root.wantVisible
    color: "transparent"
    anchors.top: root.dockPosition !== "bottom"
    anchors.bottom: root.dockPosition !== "top"
    anchors.left: root.dockPosition !== "right"
    anchors.right: root.dockPosition !== "left"
    exclusiveZone: 0
    implicitWidth: root.vertical ? root.thickness : 0
    implicitHeight: root.vertical ? 0 : root.thickness
    // Only what is drawn takes the pointer: the card, an open menu, and the hover zone.
    mask: Region {
      item: root.collapsed ? null : card

      Region { item: root.autohide ? edgeTrigger : null }
      Region { item: menuBox.visible ? menuBox : null }
    }
    onAutohideChanged: root.revealed = false
    WlrLayershell.namespace: "mercury-dock"
    WlrLayershell.layer: WlrLayer.Top
    WlrLayershell.keyboardFocus: WlrKeyboardFocus.None

    Timer {
      id: hideTimer
      // Long enough to cross a gap between the edge and the icons, no longer.
      interval: 150
      onTriggered: {
        if (!bodyHover.hovered && !edgeHover.hovered && !root.menuOpen && !root.dragging && !root.holdOpen) root.revealed = false
      }
    }

    Timer {
      id: holdTimer
      interval: 1000
      onTriggered: {
        root.holdOpen = false
        if (root.autohide) hideTimer.restart()
      }
    }

    function holdOpenBriefly() {
      root.holdOpen = true
      holdTimer.restart()
    }

    // The zone that brings a hidden dock back and keeps it out. Hidden, it is a strip along the
    // screen edge, running past both ends of the card so a pointer aimed at the last icon still
    // lands in it. Out, it reaches around the card, so a pointer straying just off the icons does
    // not send the dock away.
    Item {
      id: edgeTrigger

      readonly property int depth: root.collapsed ? root.stripDepth : root.thickness
      readonly property int length: (root.vertical ? card.height : card.width) + root.reach * 2

      x: root.vertical ? (root.dockPosition === "left" ? 0 : root.width - depth) : (root.width - length) / 2
      y: root.vertical ? (root.height - length) / 2 : (root.dockPosition === "top" ? 0 : root.height - depth)
      width: root.vertical ? depth : length
      height: root.vertical ? length : depth

      HoverHandler {
        id: edgeHover
        onHoveredChanged: {
          if (hovered) root.revealed = true
          else hideTimer.restart()
        }
      }
    }

    IpcHandler {
      target: "dock"
      enabled: root.screenName === (Niri.focusedOutput || Quickshell.screens[0].name)

      function toggle(): string {
        root.shown = !root.shown
        return "ok"
      }

      function show(): string {
        root.shown = true
        return "ok"
      }

      function hide(): string {
        root.shown = false
        return "ok"
      }

      function status(): string {
        return JSON.stringify({
          position: root.dockPosition,
          visibility: root.dockVisibility,
          shown: root.wantVisible,
          pinned: root.pinnedList,
          running: root.runningHere,
          minimizedWorkspace: root.minimizedReady
        })
      }

      function position(p: string): string {
        if (String(p || "") !== "") Config.set("dock.position", Model.normalizePosition(p))
        return root.dockPosition
      }

      function visibility(v: string): string {
        if (String(v || "") !== "") Config.set("dock.visibility", Model.normalizeVisibility(v))
        return root.dockVisibility
      }

      function pin(id: string): string {
        return root.setPinned(Model.normalizeId(id), true)
      }

      function unpin(id: string): string {
        return root.setPinned(Model.normalizeId(id), false)
      }

      function minimize(): string {
        let w = Niri.focusedWindow
        if (!w || w.id === undefined) return "no focused window"
        return root.minimizeWindow(w.id) ? "ok" : "failed"
      }

      function apps(): string {
        return JSON.stringify(root.pinnedList)
      }

      function grid(): string {
        appGrid.toggle()
        return "ok"
      }
    }

    Connections {
      target: Niri
      function onFocusedWindowChanged() {
        root.menuKey = ""
      }
    }

    // Windows for the dock: this monitor's windows, plus every minimised window.
    function windowList() {
      let workspaces = Niri.workspaces
      let byId = {}
      for (let j = 0; j < workspaces.length; j++) byId[String(workspaces[j].id)] = workspaces[j]
      let list = []
      let wins = Niri.windows
      for (let k = 0; k < wins.length; k++) {
        let w = wins[k]
        if (!w.appId) continue
        let ws = byId[String(w.workspaceId)]
        let minimized = !!ws && ws.name === Model.MINIMIZED_WORKSPACE
        if (!minimized && (!ws || ws.output !== root.screenName)) continue
        list.push({
          key: Model.normalizeId(w.appId),
          hasEntry: true,
          workspaceId: minimized ? null : w.workspaceId,
          minimized: minimized,
          focused: w.isFocused,
          id: w.id
        })
      }
      return list
    }

    function buildItems() {
      return Model.buildItems(root.pinnedList, root.windowList())
    }

    function countRunning() {
      let n = 0
      for (let i = 0; i < root.items.length; i++) {
        let ws = root.items[i].windows
        for (let j = 0; j < ws.length; j++) if (!ws[j].minimized) n++
      }
      return n
    }

    function entryFor(key) {
      return DesktopEntries.byId(key) || DesktopEntries.heuristicLookup(key)
    }

    function notify(text) {
      if (Util.has("notify-send")) Util.run(["notify-send", "--app-name=Dock", text])
    }

    function activeWorkspace() {
      let spaces = Niri.workspaces
      for (let i = 0; i < spaces.length; i++) {
        if (spaces[i].output === root.screenName && spaces[i].isActive) return spaces[i]
      }
      return null
    }

    function setPinned(key, pin) {
      if (!key) return "invalid id"
      let list = root.pinnedList.slice()
      let at = list.indexOf(key)
      if (pin && at < 0) list.push(key)
      if (!pin && at >= 0) list.splice(at, 1)
      Config.set("dock.pinned", list)
      return "ok"
    }

    // Moves a window to the minimized workspace (kept out of the focus path).
    function minimizeWindow(id) {
      if (!root.minimizedReady) {
        root.notify("Minimising needs a niri workspace named \"minimized\" (add it to the niri config)")
        return false
      }
      Niri.action(["move-window-to-workspace", "--window-id", String(id), "--focus", "false", Model.MINIMIZED_WORKSPACE])
      return true
    }

    // Brings a minimised window back to this monitor's active workspace. The monitor is
    // focused first, so the workspace index is this monitor's.
    function restoreWindow(id) {
      let ws = root.activeWorkspace()
      if (!ws) return false
      Util.run(["sh", "-c",
        "niri msg action focus-monitor \"$1\" && niri msg action move-window-to-workspace --window-id \"$2\" --focus true \"$3\"",
        "sh", root.screenName, String(id), String(ws.idx)])
      return true
    }

    // The window an action on this item works on: a live one (the focused one first), else
    // its first minimised one.
    function focusTarget(item) {
      let here = item.windows.filter(function(w) { return !w.minimized })
      if (here.length === 0) return item.windows[0]
      let focused = here.filter(function(w) { return w.focused })
      return focused.length > 0 ? focused[0] : here[0]
    }

    function launch(item) {
      let entry = root.entryFor(item.key)
      if (!entry) {
        root.notify(item.key + " is not installed")
        return
      }
      root.pulseKey = item.key
      pulseTimer.restart()
      entry.execute()
    }

    function activate(item) {
      let here = item.windows.filter(function(w) { return !w.minimized })
      if (here.length > 0) {
        let ws = root.activeWorkspace()
        let at = Model.pickWindow(here, ws ? ws.id : null)
        Niri.focusWindow(here[at].id)
      } else if (item.windows.length > 0) {
        root.restoreWindow(item.windows[0].id)
      } else {
        root.launch(item)
      }
    }

    // Middle click: minimise the app's window on this monitor, or restore it when it is minimised.
    function toggleMinimize(item) {
      let here = item.windows.filter(function(w) { return !w.minimized })
      if (here.length > 0) root.minimizeWindow(root.focusTarget(item).id)
      else if (item.windows.length > 0) root.restoreWindow(item.windows[0].id)
    }

    // Right click: the menu for this icon, placed beside it in card coordinates.
    function openMenu(cell) {
      if (root.menuKey === cell.modelData.key) {
        root.menuKey = ""
        return
      }
      let c = cell.mapToItem(card, cell.width / 2, cell.height / 2)
      root.menuPoint = Qt.point(c.x, c.y)
      root.menuKey = cell.modelData.key
    }

    function menuAction(kind) {
      let item = root.menuItem
      root.menuKey = ""
      if (!item) return
      if (kind === "open") root.launch(item)
      else if (kind === "pin") root.setPinned(item.key, !item.pinned)
      else if (kind === "minimize") root.minimizeWindow(root.focusTarget(item).id)
      else if (kind === "restore") root.restoreWindow(item.windows[0].id)
      else if (kind === "close") Niri.closeWindow(root.focusTarget(item).id)
    }

    // Reordering pinned icons.
    function beginReorder(index) {
      root.dragIndex = index
      root.dropIndex = index
      root.dragOffset = 0
    }

    function updateReorder(offset) {
      root.dragOffset = offset
      root.dropIndex = Model.dropIndex(root.dragIndex, offset, root.step, root.pinnedList.length)
    }

    function endReorder() {
      let from = root.dragIndex
      let to = root.dropIndex
      let key = root.items[from] ? root.items[from].key : ""
      root.dragIndex = -1
      root.dropIndex = -1
      root.dragOffset = 0
      if (key && to >= 0 && to !== from) Config.set("dock.pinned", Model.orderWithKeyAt(root.pinnedList, key, to))
    }

    // Moving the dock: window coordinates to screen coordinates. The window spans its edge.
    function screenPoint(p) {
      let sw = root.modelData.width
      let sh = root.modelData.height
      let x = 0
      let y = 0
      if (root.dockPosition === "right") x = sw - root.width
      else if (root.dockPosition === "bottom") y = sh - root.height
      return Qt.point(x + p.x, y + p.y)
    }

    function startMove() {
      root.menuKey = ""
      root.movingDock = true
    }

    function finishMove() {
      if (!root.movingDock) return
      let edge = root.moveEdge
      root.movingDock = false
      root.moveEdge = ""
      if (edge && edge !== root.dockPosition) {
        root.holdOpenBriefly()
        Config.set("dock.position", edge)
      }
    }

    Timer {
      id: pulseTimer
      interval: 1200
      onTriggered: root.pulseKey = ""
    }

    // The card: the apps button, then the icons. Its padding and gaps drag the dock.
    Rectangle {
      id: card
      color: root.backdrop ? Theme.background : "transparent"
      border.color: root.backdrop ? Theme.surface : "transparent"
      border.width: 1
      radius: Theme.radius
      // How far the card is slid past its edge. Hiding is a little quicker than returning.
      property real tuck: root.collapsed ? root.thickness : 0
      Behavior on tuck {
        NumberAnimation {
          duration: UiStyle.duration(root.collapsed ? 156 : 180)
          easing.type: Easing.OutCubic
        }
      }
      visible: card.tuck < root.thickness - root.reach
      opacity: root.movingDock ? 0.5 : 1
      width: grid.width + 2 * root.pad
      height: grid.height + 2 * root.pad
      x: root.vertical
          ? (root.dockPosition === "right" ? root.width - card.width - root.edgeMargin + card.tuck : root.edgeMargin - card.tuck)
          : Math.round((root.width - card.width) / 2)
      y: root.vertical
          ? Math.round((root.height - card.height) / 2)
          : (root.dockPosition === "bottom" ? root.height - card.height - root.edgeMargin + card.tuck : root.edgeMargin - card.tuck)

      HoverHandler {
        id: bodyHover
        onHoveredChanged: if (!hovered && root.autohide) hideTimer.restart()
      }

      MouseArea {
        id: moveArea
        anchors.fill: parent
        acceptedButtons: Qt.LeftButton
        property real pressX: 0
        property real pressY: 0

        onPressed: (mouse) => {
          let p = moveArea.mapToItem(null, mouse.x, mouse.y)
          moveArea.pressX = p.x
          moveArea.pressY = p.y
        }

        onPositionChanged: (mouse) => {
          if (!moveArea.pressed) return
          let p = moveArea.mapToItem(null, mouse.x, mouse.y)
          if (!root.movingDock) {
            if (Math.abs(p.x - moveArea.pressX) + Math.abs(p.y - moveArea.pressY) < 8) return
            root.startMove()
          }
          let s = root.screenPoint(p)
          root.moveEdge = Model.nearestEdge(s.x, s.y, root.modelData.width, root.modelData.height, root.barPosition)
        }

        onReleased: root.finishMove()
      }

      Grid {
        id: grid
        x: root.pad
        y: root.pad
        spacing: Math.round(root.pad / 2)
        rows: root.vertical ? 0 : 1
        columns: root.vertical ? 1 : 0
        flow: root.vertical ? Grid.TopToBottom : Grid.LeftToRight

        // The apps button: opens the app grid on this screen.
        Item {
          id: appsCell
          width: root.cell
          height: root.cell

          Rectangle {
            anchors.fill: parent
            radius: Theme.radius / 2
            color: appsArea.containsMouse ? Theme.surface : "transparent"
          }

          Text {
            anchors.centerIn: parent
            text: ""
            color: Theme.foreground
            font.family: Theme.iconFamily
            font.pixelSize: Theme.barHeight * 0.5
          }

          MouseArea {
            id: appsArea
            anchors.fill: parent
            hoverEnabled: true
            acceptedButtons: Qt.LeftButton
            cursorShape: Qt.PointingHandCursor
            onClicked: appGrid.toggle()
          }
        }

        Repeater {
          model: root.items

          delegate: Item {
            id: cell
            required property var modelData
            required property int index

            readonly property var entry: root.entryFor(cell.modelData.key)
            readonly property bool running: cell.modelData.windows.some(function(w) { return !w.minimized })
            readonly property bool focused: cell.modelData.windows.some(function(w) { return w.focused && !w.minimized })
            readonly property bool minimizedOnly: cell.modelData.windows.length > 0 && !cell.running
            readonly property bool missing: cell.modelData.pinned && cell.modelData.windows.length === 0 && !cell.entry
            readonly property string iconName: cell.entry && cell.entry.icon ? cell.entry.icon : cell.modelData.key
            readonly property real shiftPx: root.dragIndex === cell.index
                ? root.dragOffset
                : Model.slotShift(cell.index, root.dragIndex, root.dropIndex, root.step)

            width: root.cell
            height: root.cell
            z: root.dragIndex === cell.index ? 1 : 0
            transform: Translate {
              x: root.vertical ? 0 : cell.shiftPx
              y: root.vertical ? cell.shiftPx : 0
            }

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
              opacity: cell.missing || cell.minimizedOnly ? 0.5 : 1
              scale: root.pulseKey === cell.modelData.key ? 1.15 : 1
              Behavior on scale { NumberAnimation { duration: 180; easing.type: Easing.OutBack } }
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
              visible: cell.modelData.windows.length > 0
              color: cell.focused ? Theme.accent : Theme.muted
            }

            MouseArea {
              id: area
              property real pressAxis: 0
              property bool reordering: false
              property bool suppressClick: false

              anchors.fill: parent
              hoverEnabled: true
              acceptedButtons: Qt.LeftButton | Qt.MiddleButton | Qt.RightButton
              cursorShape: Qt.PointingHandCursor

              onPressed: (mouse) => {
                area.reordering = false
                area.suppressClick = false
                if (mouse.button === Qt.LeftButton && cell.modelData.pinned) {
                  let p = area.mapToItem(null, mouse.x, mouse.y)
                  area.pressAxis = root.vertical ? p.y : p.x
                }
              }

              onPositionChanged: (mouse) => {
                if (!area.pressed || area.pressedButtons !== Qt.LeftButton || !cell.modelData.pinned) return
                let p = area.mapToItem(null, mouse.x, mouse.y)
                let offset = (root.vertical ? p.y : p.x) - area.pressAxis
                if (!area.reordering) {
                  if (Math.abs(offset) < 8) return
                  area.reordering = true
                  root.menuKey = ""
                  root.beginReorder(cell.index)
                }
                root.updateReorder(offset)
              }

              onReleased: {
                if (area.reordering) {
                  area.suppressClick = true
                  area.reordering = false
                  root.endReorder()
                }
              }

              onClicked: (mouse) => {
                if (area.suppressClick) {
                  area.suppressClick = false
                  return
                }
                if (mouse.button === Qt.RightButton) root.openMenu(cell)
                else if (mouse.button === Qt.MiddleButton) root.toggleMinimize(cell.modelData)
                else root.activate(cell.modelData)
              }
            }
          }
        }
      }

      // The right-click menu for an icon, inside the window (room is made for it in
      // implicitWidth/Height through menuExtent).
      Rectangle {
        id: menuBox
        visible: root.menuOpen
        width: root.menuWidth
        height: menuColumn.implicitHeight + 2 * root.menuInset
        // Card coordinates. The clamps keep the menu inside the window.
        x: root.vertical
            ? (root.dockPosition === "right" ? -root.gap - width : card.width + root.gap)
            : Math.max(-card.x, Math.min(root.width - card.x - width, root.menuPoint.x - width / 2))
        y: root.vertical
            ? Math.max(-card.y, Math.min(root.height - card.y - height, root.menuPoint.y - height / 2))
            : (root.dockPosition === "bottom" ? -root.gap - height : card.height + root.gap)
        z: 2
        color: Theme.background
        border.color: Theme.surface
        border.width: 1
        radius: Theme.radius - 2

        Column {
          id: menuColumn
          x: root.menuInset
          y: root.menuInset
          width: menuBox.width - 2 * root.menuInset

          PopupMenuRow {
            text: "Open"
            visible: !!root.menuEntry
            onTriggered: root.menuAction("open")
          }
          PopupMenuRow {
            text: root.menuItem && root.menuItem.pinned ? "Remove from dock" : "Keep in dock"
            onTriggered: root.menuAction("pin")
          }
          PopupMenuRow {
            text: "Minimise"
            visible: root.menuLive
            onTriggered: root.menuAction("minimize")
          }
          PopupMenuRow {
            text: "Restore"
            visible: root.menuMinimizedOnly
            onTriggered: root.menuAction("restore")
          }
          PopupMenuRow {
            text: "Close window"
            visible: root.menuLive || root.menuMinimizedOnly
            onTriggered: root.menuAction("close")
          }
          PopupMenuRow {
            text: "Not installed"
            enabled: false
            visible: !!root.menuItem && !root.menuEntry
          }
        }
      }
    }

  }

  // The app grid for this screen (apps button, or `dock grid`). A window of its own, so it
  // sits beside the dock window rather than inside it.
  DockAppGrid {
    id: appGrid
    screen: dock.modelData
  }

  // Where the dock would land while it is dragged: an outline on the nearest edge.
  DockMovePreview {
    screen: dock.modelData
    active: root.movingDock
    edge: root.moveEdge
    barEdge: root.barPosition
    thickness: Math.min(card.width, card.height)
    length: Math.max(card.width, card.height)
  }
}
