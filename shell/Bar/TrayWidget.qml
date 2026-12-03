// The system tray with its drawer (port of omarchy/shell/plugins/bar/widgets/Tray.qml).
// Pinned items sit on the bar; the others wait in a drawer behind a chevron that slides
// open while the pointer is over it. Hidden items never show. Bar widgets placed in the
// `tray` layout section live in the drawer too, after the app icons, and keep the
// drawer open while their panel is up (as does a tray menu, or a widget being dragged
// along the bar, so it can be dropped in).
//   Item, left click     activate (open its menu when the item has only a menu; a Wine
//                        item activates again on double click)
//   Item, right click    its menu, drawn in the shell (panels/TrayMenuPanel.qml, with
//                        submenus)
//   Item, middle click   secondary activate; wheel: the item's own scroll
//   Chevron, left/right  the manage list (panels/TrayManagePanel.qml): pin or hide items
// Settings (on the bar entry, written with bar.setWidgetSetting): pinned (item ids),
// hidden (item ids). Items that Mercury already shows another way are left out:
// LocalSend, and Dropbox while the dropbox widget is on the bar.
// The drawer opens toward the middle of the bar: rightwards in the left section,
// leftwards elsewhere. A vertical bar stacks it.

pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Effects
import Quickshell
import Quickshell.Services.SystemTray
import qs.Commons
import qs.Ui
import "panels"
import "Glyphs.js" as Glyphs

Item {
  id: root

  property var bar: null
  property var settings: ({})
  property int orientation: Qt.Horizontal
  property string section: ""

  readonly property bool vertical: root.orientation === Qt.Vertical || (!!root.bar && root.bar.vertical === true)
  readonly property int thickness: root.bar && root.bar.thickness ? root.bar.thickness : Theme.barHeight
  readonly property bool isTrayWidget: true

  readonly property var pinnedIds: Array.isArray(root.settings.pinned) ? root.settings.pinned.map(String) : []
  readonly property var hiddenIds: Array.isArray(root.settings.hidden) ? root.settings.hidden.map(String) : []
  readonly property var trayItems: SystemTray.items ? SystemTray.items.values : []
  readonly property var allItems: root.bucket("all")
  readonly property var pinnedItems: root.bucket("pinned")
  readonly property var drawerItems: root.bucket("drawer")
  // The tray itself never nests in its own drawer.
  readonly property var sectionEntries: root.bar && typeof root.bar.entries === "function"
    ? root.bar.entries("tray").filter(function(e) { return e && e.id !== "tray" })
    : []

  readonly property int itemExtent: Math.max(UiStyle.space(20), Math.min(UiStyle.space(26), root.thickness - UiStyle.space(4)))
  readonly property int iconSize: UiStyle.space(16)
  readonly property bool fixedAtStart: root.section === "left"

  readonly property bool barDragging: !!root.bar && !!root.bar.dragLayer && root.bar.dragLayer.dragging === true
  readonly property bool hasDrawer: root.drawerItems.length > 0 || root.sectionEntries.length > 0 || root.barDragging
  property bool hovered: false
  readonly property bool holdOpen: menuPanel.opened || managePanel.opened || root.barDragging || root.sectionPanelOpen
  readonly property bool drawerOpen: root.hovered || root.holdOpen
  property real revealProgress: 0

  readonly property real pinnedLength: root.vertical ? pinnedGrid.implicitHeight : pinnedGrid.implicitWidth
  readonly property real iconsLength: root.vertical ? iconsGrid.implicitHeight : iconsGrid.implicitWidth
  readonly property real slotsLength: root.vertical ? slotsGrid.implicitHeight : slotsGrid.implicitWidth
  readonly property real drawerLength: root.iconsLength + root.slotsLength
  readonly property real chevronLength: root.hasDrawer ? root.itemExtent : 0
  readonly property real revealLength: root.drawerLength * root.revealProgress
  readonly property real totalLength: root.pinnedLength + root.chevronLength + root.revealLength

  // A widget in the tray section with its panel open keeps the drawer out.
  readonly property bool sectionPanelOpen: {
    if (!root.bar || !root.bar.activePanel || root.sectionEntries.length === 0) return false
    var p = PanelRegistry.find(root.bar.activePanel, root.bar)
    for (let it = p ? p.anchorItem : null; it; it = it.parent) {
      if (it === slotsGrid) return true
    }
    return false
  }

  function itemNamed(item, name) {
    if (!item) return false
    return String(item.id || "").toLowerCase().indexOf(name) !== -1
      || String(item.title || "").toLowerCase().indexOf(name) !== -1
      || String(item.tooltipTitle || "").toLowerCase().indexOf(name) !== -1
  }

  function layoutHas(id) {
    var layout = root.bar && root.bar.layout ? root.bar.layout : {}
    for (let s in layout) {
      let list = layout[s]
      if (!Array.isArray(list)) continue
      for (let i = 0; i < list.length; i++) {
        if (list[i] && list[i].id === id) return true
      }
    }
    return false
  }

  // LocalSend's item shows no state and only offers Open / Quit; Dropbox has its own widget.
  function ownedElsewhere(item) {
    if (root.itemNamed(item, "localsend")) return true
    if (root.itemNamed(item, "dropbox") && root.layoutHas("dropbox")) return true
    return false
  }

  function classify(item) {
    var id = String(item.id || "")
    if (root.hiddenIds.indexOf(id) !== -1) return "hidden"
    if (root.pinnedIds.indexOf(id) !== -1) return "pinned"
    return "drawer"
  }

  function bucket(kind) {
    var out = []
    var list = root.trayItems
    for (let i = 0; i < list.length; i++) {
      let item = list[i]
      if (!item || item.status === Status.Passive || root.ownedElsewhere(item)) continue
      if (kind === "all" || root.classify(item) === kind) out.push(item)
    }
    return out
  }

  function displayName(item) {
    var t = String(item.title || "").trim()
    if (t !== "") return t
    t = String(item.tooltipTitle || "").trim()
    if (t !== "") return t
    var id = String(item.id || "")
    var slash = id.lastIndexOf("/")
    return slash !== -1 ? id.substring(slash + 1) : (id || "Unknown")
  }

  function save(pinned, hidden) {
    if (!root.bar || typeof root.bar.setWidgetSetting !== "function") return
    root.bar.setWidgetSetting("tray", "pinned", pinned)
    root.bar.setWidgetSetting("tray", "hidden", hidden)
  }

  function togglePin(id) {
    var p = root.pinnedIds.slice()
    var h = root.hiddenIds.filter(function(x) { return x !== id })
    var i = p.indexOf(id)
    if (i !== -1) p.splice(i, 1)
    else p.push(id)
    root.save(p, h)
  }

  function toggleHide(id) {
    var h = root.hiddenIds.slice()
    var p = root.pinnedIds.filter(function(x) { return x !== id })
    var i = h.indexOf(id)
    if (i !== -1) h.splice(i, 1)
    else h.push(id)
    root.save(p, h)
  }

  // Symbolic icons carry a fixed fill the host is meant to recolour.
  function isSymbolic(icon) {
    return String(icon || "").split("?")[0].slice(-9) === "-symbolic"
  }

  function tooltipFor(item) {
    var t = String(item.tooltipTitle || item.title || item.id || "")
    var d = String(item.tooltipDescription || "").replace(/<[^>]*>/g, "").trim()
    return d !== "" && d !== t ? t + "\n" + d : t
  }

  function openMenu(item, anchor) {
    if (!item) return
    if (!item.hasMenu) {
      item.secondaryActivate()
      return
    }
    menuPanel.showFor(item, anchor)
  }

  onDrawerOpenChanged: {
    revealAnimation.stop()
    var target = root.drawerOpen ? 1 : 0
    var duration = UiStyle.duration(root.drawerOpen ? 200 : 135)
    if (duration <= 0) {
      root.revealProgress = target
      return
    }
    revealAnimation.to = target
    revealAnimation.duration = duration
    revealAnimation.start()
  }

  NumberAnimation {
    id: revealAnimation
    target: root
    property: "revealProgress"
    easing.type: Easing.OutCubic
  }

  // Crossing between the chevron and an icon, or the drawer resizing under a still
  // pointer, would flicker it shut without a short hold.
  Timer {
    id: collapseTimer
    interval: 180
    onTriggered: root.hovered = false
  }

  visible: root.pinnedItems.length > 0 || root.hasDrawer
  implicitWidth: !root.visible ? 0 : (root.vertical ? root.thickness : root.totalLength)
  implicitHeight: !root.visible ? 0 : (root.vertical ? root.totalLength : root.thickness)

  // ---- layout along the bar ---------------------------------------------------
  //   fixedAtStart:  [pinned][drawer ->][chevron]
  //   otherwise:     [chevron][<- drawer][pinned]
  readonly property real pinnedAt: root.fixedAtStart ? 0 : root.chevronLength + root.revealLength
  readonly property real drawerAt: root.fixedAtStart ? root.pinnedLength : 0

  Grid {
    id: pinnedGrid
    x: root.vertical ? Math.round((root.width - width) / 2) : root.pinnedAt
    y: root.vertical ? root.pinnedAt : Math.round((root.height - height) / 2)
    columns: root.vertical ? 1 : Math.max(1, root.pinnedItems.length)

    Repeater {
      model: root.pinnedItems
      TrayIcon {}
    }
  }

  Item {
    id: drawerArea
    visible: root.hasDrawer
    x: root.vertical ? 0 : root.drawerAt
    y: root.vertical ? root.drawerAt : 0
    width: root.vertical ? root.thickness : root.chevronLength + root.revealLength
    height: root.vertical ? root.chevronLength + root.revealLength : root.thickness

    HoverHandler {
      onHoveredChanged: {
        if (hovered) {
          collapseTimer.stop()
          root.hovered = true
        } else {
          collapseTimer.restart()
        }
      }
    }

    // Clip window over the drawer contents, between the pinned icons and the chevron.
    Item {
      id: clipBox
      x: root.vertical ? 0 : (root.fixedAtStart ? 0 : root.chevronLength)
      y: root.vertical ? (root.fixedAtStart ? 0 : root.chevronLength) : 0
      width: root.vertical ? root.thickness : root.revealLength
      height: root.vertical ? root.revealLength : root.thickness
      clip: true

      Item {
        id: drawerContent
        // Slides out from the pinned side.
        readonly property real offset: root.fixedAtStart ? root.revealLength - root.drawerLength : 0
        x: root.vertical ? 0 : offset
        y: root.vertical ? offset : 0
        width: root.vertical ? root.thickness : root.drawerLength
        height: root.vertical ? root.drawerLength : root.thickness
        opacity: root.revealProgress

        // The tray section sits next to the pinned icons.
        Grid {
          id: iconsGrid
          readonly property real at: root.fixedAtStart ? root.slotsLength : 0
          x: root.vertical ? Math.round((parent.width - width) / 2) : at
          y: root.vertical ? at : Math.round((parent.height - height) / 2)
          columns: root.vertical ? 1 : Math.max(1, root.drawerItems.length)

          Repeater {
            model: root.drawerItems
            TrayIcon {}
          }
        }

        Grid {
          id: slotsGrid
          readonly property real at: root.fixedAtStart ? 0 : root.iconsLength
          x: root.vertical ? Math.round((parent.width - width) / 2) : at
          y: root.vertical ? at : Math.round((parent.height - height) / 2)
          columns: root.vertical ? 1 : Math.max(1, root.sectionEntries.length)
          columnSpacing: root.bar && root.bar.spacing ? root.bar.spacing : 0
          rowSpacing: columnSpacing

          Repeater {
            model: root.sectionEntries

            delegate: WidgetSlot {
              required property var modelData
              required property int index
              entry: modelData
              slotIndex: index
              section: "tray"
              ownerBar: root.bar
            }
          }
        }
      }
    }

    // The chevron: points the way the drawer opens.
    Rectangle {
      id: chevron
      readonly property real at: root.fixedAtStart ? root.revealLength : 0
      x: root.vertical ? Math.round((root.thickness - width) / 2) : at
      y: root.vertical ? at : Math.round((root.thickness - height) / 2)
      width: root.itemExtent
      height: root.itemExtent
      radius: 4
      color: managePanel.opened || chevronMouse.containsMouse ? Theme.surface : "transparent"

      Text {
        anchors.centerIn: parent
        text: root.fixedAtStart ? Glyphs.CHEVRON_RIGHT : Glyphs.CHEVRON_LEFT
        rotation: root.vertical ? 90 : 0
        color: Theme.foreground
        opacity: root.drawerOpen ? 1 : 0.7
        font.family: Theme.iconFamily
        font.pixelSize: UiStyle.fontSmall
      }

      MouseArea {
        id: chevronMouse
        anchors.fill: parent
        hoverEnabled: true
        cursorShape: Qt.PointingHandCursor
        acceptedButtons: Qt.LeftButton | Qt.RightButton
        property bool wasOpen: false
        onPressed: chevronMouse.wasOpen = managePanel.opened
        onClicked: {
          if (chevronMouse.wasOpen) managePanel.close()
          else managePanel.showAt(chevron)
        }
      }

      BarTooltip {
        target: chevron
        bar: root.bar
        text: "Tray: click to pin or hide items"
        shown: chevronMouse.containsMouse && !managePanel.opened
        delay: 900
      }
    }
  }

  TrayMenuPanel {
    id: menuPanel
    bar: root.bar
  }

  TrayManagePanel {
    id: managePanel
    bar: root.bar
    tray: root
  }

  // One tray icon: the item's image (symbolic icons tinted to the foreground).
  component TrayIcon: Item {
    id: icon

    required property var modelData
    readonly property bool symbolic: root.isSymbolic(icon.modelData.icon)

    implicitWidth: root.vertical ? root.thickness : root.itemExtent
    implicitHeight: root.vertical ? root.itemExtent : root.thickness

    Rectangle {
      anchors.centerIn: parent
      width: root.itemExtent
      height: root.itemExtent
      radius: 4
      color: iconMouse.containsMouse || (menuPanel.opened && menuPanel.trayItem === icon.modelData) ? Theme.surface : "transparent"
    }

    Image {
      id: image
      anchors.centerIn: parent
      width: root.iconSize
      height: root.iconSize
      fillMode: Image.PreserveAspectFit
      sourceSize.width: Math.round(root.iconSize * 2)
      sourceSize.height: Math.round(root.iconSize * 2)
      source: String(icon.modelData.icon || "")
      asynchronous: true
      visible: !icon.symbolic
      layer.enabled: icon.symbolic
    }

    // Paint the foreground through the symbolic icon's alpha.
    Rectangle {
      anchors.fill: image
      visible: icon.symbolic
      color: Theme.foreground
      layer.enabled: icon.symbolic
      layer.effect: MultiEffect {
        maskEnabled: true
        maskSource: image
        maskThresholdMin: 0.5
        maskSpreadAtMin: 1.0
      }
    }

    MouseArea {
      id: iconMouse
      anchors.fill: parent
      hoverEnabled: true
      cursorShape: Qt.PointingHandCursor
      acceptedButtons: Qt.LeftButton | Qt.RightButton | Qt.MiddleButton

      onClicked: (mouse) => {
        var item = icon.modelData
        if (mouse.button === Qt.RightButton) root.openMenu(item, icon)
        else if (mouse.button === Qt.MiddleButton) item.secondaryActivate()
        else if (item.onlyMenu) root.openMenu(item, icon)
        else item.activate()
      }
      // Wine turns two quick activates into the double click Windows apps expect.
      onDoubleClicked: (mouse) => {
        var item = icon.modelData
        if (mouse.button === Qt.LeftButton && !item.onlyMenu && String(item.id || "").indexOf("wine-") === 0) item.activate()
      }
      onWheel: (wheel) => {
        var horizontal = wheel.angleDelta.y === 0
        icon.modelData.scroll(horizontal ? wheel.angleDelta.x : wheel.angleDelta.y, horizontal)
        wheel.accepted = true
      }
    }

    BarTooltip {
      target: icon
      bar: root.bar
      text: root.tooltipFor(icon.modelData)
      shown: iconMouse.containsMouse && !menuPanel.opened
    }
  }
}
