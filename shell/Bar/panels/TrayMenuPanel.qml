// A tray item's context menu, drawn in the shell (port of the tray menu card in
// omarchy/shell/plugins/bar/widgets/Tray.qml), id "trayMenu".
// Quickshell can only show a platform menu (QsMenuEntry.display) when the shell runs
// as a QApplication, which Mercury does not, so the StatusNotifier's D-Bus menu is
// read through QsMenuOpener and drawn as panel rows instead. Submenus drill down: each
// level keeps its own live QsMenuOpener (a child entry belongs to its parent opener's
// model, so collapsing to one opener would destroy the entry being shown), and a back
// row at the top returns a level.
// API: showFor(item, anchor) opens the menu of SystemTrayItem `item` hung off the
//   bar item `anchor`; close(). The anchor is cleared while closed, so this panel never
//   counts among the bar's panels for Tab or Super+Ctrl+<n>.
// Keys: the panel's (j/k, Enter, Esc, Tab); h / Left / Backspace go back a level,
// l / Right open a submenu.

pragma ComponentBehavior: Bound

import QtQuick
import Quickshell
import qs.Commons
import qs.Ui
import "../Glyphs.js" as Glyphs

PanelPopup {
  id: panel

  panelId: "trayMenu"
  implicitWidth: UiStyle.space(260)
  anchorItem: panel.menuAnchor

  property var trayItem: null
  property Item menuAnchor: null
  property var submenuStack: []
  readonly property int depth: panel.submenuStack.length
  readonly property string levelTitle: panel.depth > 0 ? panel.submenuStack[panel.depth - 1].title : ""
  readonly property var entries: panel.depth > 0
    ? panel.submenuStack[panel.depth - 1].opener.children.values
    : rootOpener.children.values
  readonly property string itemTitle: panel.trayItem ? String(panel.trayItem.title || panel.trayItem.tooltipTitle || panel.trayItem.id || "") : ""
  // Rows rebuild synchronously on a level change; a second quick click would land on
  // whatever row took the place of the one clicked. Ignore clicks for a beat.
  property bool settling: false

  title: panel.depth > 0 ? "" : panel.itemTitle

  function showFor(item, anchor) {
    panel.reset()
    panel.trayItem = item
    panel.menuAnchor = anchor
    panel.open()
  }

  function reset() {
    var openers = panel.submenuStack
    panel.submenuStack = []
    for (let i = openers.length - 1; i >= 0; i--) openers[i].opener.destroy()
  }

  function settle() {
    panel.settling = true
    settleTimer.restart()
  }

  function enter(entry, text) {
    var opener = openerComponent.createObject(panel, { menu: entry })
    if (!opener) return
    panel.submenuStack = panel.submenuStack.concat([{ opener: opener, title: text }])
    panel.settle()
    Qt.callLater(function() { if (panel.opened) panel.jumpCursor(false) })
  }

  function back() {
    if (panel.depth === 0) return false
    var stack = panel.submenuStack.slice()
    var top = stack.pop()
    panel.submenuStack = stack
    top.opener.destroy()
    panel.settle()
    Qt.callLater(function() { if (panel.opened) panel.jumpCursor(false) })
    return true
  }

  function trigger(entry, text) {
    if (panel.settling || !entry || entry.isSeparator || entry.enabled === false) return
    if (entry.hasChildren) {
      panel.enter(entry, text)
      return
    }
    entry.triggered()
    panel.close()
  }

  onOpenedChanged: {
    if (panel.opened) return
    // Wait for the fade; then drop the menu and the anchor.
    clearTimer.restart()
  }

  onTextKey: (text, modifiers) => {
    if (text === "\b") panel.back()
  }

  Timer {
    id: settleTimer
    interval: 250
    onTriggered: panel.settling = false
  }

  Timer {
    id: clearTimer
    interval: 200
    onTriggered: {
      if (panel.opened) return
      panel.reset()
      panel.trayItem = null
      panel.menuAnchor = null
    }
  }

  Component {
    id: openerComponent
    QsMenuOpener {}
  }

  QsMenuOpener {
    id: rootOpener
    menu: panel.trayItem && panel.trayItem.hasMenu ? panel.trayItem.menu : null
  }

  // ---- back row (inside a submenu) -----------------------------------------------

  CursorSurface {
    id: backRow
    property bool panelFocusable: true
    property var ownerPanel: null
    function panelActivate(modifiers) {
      panel.back()
    }
    function panelAdjust(step) {
      if (step < 0) panel.back()
    }

    visible: panel.depth > 0
    width: parent.width
    height: UiStyle.popupRowHeight

    Text {
      anchors.left: parent.left
      anchors.leftMargin: UiStyle.gapMd
      anchors.verticalCenter: parent.verticalCenter
      text: Glyphs.BACK
      color: Theme.foreground
      font.family: Theme.fontFamily
      font.pixelSize: UiStyle.fontBody
    }

    Text {
      anchors.left: parent.left
      anchors.leftMargin: UiStyle.space(28)
      anchors.right: parent.right
      anchors.rightMargin: UiStyle.gapMd
      anchors.verticalCenter: parent.verticalCenter
      text: panel.levelTitle
      textFormat: Text.PlainText
      elide: Text.ElideRight
      color: Theme.foreground
      font.family: Theme.fontFamily
      font.pixelSize: UiStyle.fontBody
      font.bold: true
    }

    MouseArea {
      anchors.fill: parent
      hoverEnabled: true
      cursorShape: Qt.PointingHandCursor
      onClicked: if (!panel.settling) panel.back()
      onPositionChanged: (mouse) => panel.hoverRow(backRow, mouse)
    }
  }

  Separator {
    visible: panel.depth > 0
  }

  Text {
    visible: panel.opened && panel.entries.length === 0
    width: parent.width
    text: panel.trayItem && !panel.trayItem.hasMenu ? "This item has no menu." : "Empty menu"
    textFormat: Text.PlainText
    color: Theme.muted
    font.family: Theme.fontFamily
    font.pixelSize: UiStyle.fontSmall
    font.italic: true
  }

  // ---- entries --------------------------------------------------------------------

  Repeater {
    model: panel.entries

    Item {
      id: entryRow
      required property var modelData
      required property int index

      readonly property string rowText: String(entryRow.modelData.text || "").replace(/_(?=[^_])/g, "")
      // Many apps repeat their own name as the first entry, and lead with a separator:
      // both only at the top level.
      readonly property bool titleEntry: panel.depth === 0 && entryRow.index === 0 && entryRow.modelData.hasChildren
        && entryRow.rowText.toLowerCase() === panel.itemTitle.toLowerCase()
      readonly property bool leadingSeparator: panel.depth === 0 && entryRow.modelData.isSeparator && entryRow.index <= 1
      readonly property bool hiddenRow: entryRow.titleEntry || entryRow.leadingSeparator

      visible: !entryRow.hiddenRow
      width: parent.width
      height: entryRow.hiddenRow ? 0 : (entryRow.modelData.isSeparator ? UiStyle.space(9) : UiStyle.popupRowHeight)

      Separator {
        visible: entryRow.modelData.isSeparator
        anchors.verticalCenter: parent.verticalCenter
      }

      CursorSurface {
        id: entrySurface
        property bool panelFocusable: !entryRow.modelData.isSeparator && entryRow.modelData.enabled !== false
        property var ownerPanel: null
        function panelActivate(modifiers) {
          panel.trigger(entryRow.modelData, entryRow.rowText)
        }
        function panelAdjust(step) {
          if (step > 0 && entryRow.modelData.hasChildren) panel.trigger(entryRow.modelData, entryRow.rowText)
          else if (step < 0) panel.back()
        }

        visible: !entryRow.modelData.isSeparator
        anchors.fill: parent
        opacity: entryRow.modelData.enabled !== false ? 1 : 0.45

        Text {
          id: check
          anchors.left: parent.left
          anchors.verticalCenter: parent.verticalCenter
          width: UiStyle.space(22)
          horizontalAlignment: Text.AlignHCenter
          text: entryRow.modelData.checkState === Qt.Checked ? Glyphs.CHECK
            : entryRow.modelData.checkState === Qt.PartiallyChecked ? "–" : ""
          color: Theme.accent
          font.family: Theme.iconFamily
          font.pixelSize: UiStyle.fontSmall
        }

        Image {
          id: entryIcon
          visible: String(entryRow.modelData.icon || "") !== "" && status === Image.Ready
          anchors.left: check.right
          anchors.verticalCenter: parent.verticalCenter
          width: UiStyle.space(16)
          height: UiStyle.space(16)
          fillMode: Image.PreserveAspectFit
          sourceSize.width: width * 2
          sourceSize.height: height * 2
          asynchronous: true
          source: String(entryRow.modelData.icon || "")
        }

        Text {
          anchors.left: entryIcon.visible ? entryIcon.right : check.right
          anchors.leftMargin: entryIcon.visible ? UiStyle.gapMd : 0
          anchors.right: chevron.left
          anchors.rightMargin: UiStyle.gapSm
          anchors.verticalCenter: parent.verticalCenter
          text: entryRow.rowText
          textFormat: Text.PlainText
          elide: Text.ElideRight
          color: Theme.foreground
          font.family: Theme.fontFamily
          font.pixelSize: UiStyle.fontBody
        }

        Text {
          id: chevron
          anchors.right: parent.right
          anchors.rightMargin: UiStyle.gapMd
          anchors.verticalCenter: parent.verticalCenter
          text: entryRow.modelData.hasChildren ? Glyphs.SUBMENU : ""
          color: Theme.foreground
          font.family: Theme.fontFamily
          font.pixelSize: UiStyle.fontBody
        }

        MouseArea {
          anchors.fill: parent
          hoverEnabled: true
          enabled: entryRow.modelData.enabled !== false
          cursorShape: Qt.PointingHandCursor
          onClicked: panel.trigger(entryRow.modelData, entryRow.rowText)
          onPositionChanged: (mouse) => panel.hoverRow(entrySurface, mouse)
        }
      }
    }
  }
}
