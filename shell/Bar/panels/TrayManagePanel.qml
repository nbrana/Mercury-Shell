// The tray's manage list (port of the manage popup in Omarchy's Tray.qml), id
// "trayManage", opened by a left or right click on the tray chevron. One row per tray
// item: Pin keeps it on the bar beside the chevron, Hide keeps it off the bar and out
// of the drawer. Everything else waits in the drawer, shown on hover.
// API: tray (the TrayWidget: allItems, pinnedIds, hiddenIds, displayName(item),
//   togglePin(id), toggleHide(id)), showAt(anchor), close(). The anchor is cleared
//   while closed, so this panel is never counted among the bar's panels.
// Keys: Enter pins / unpins the row, Shift+Enter (or right click) hides / shows it.

pragma ComponentBehavior: Bound

import QtQuick
import qs.Commons
import qs.Ui
import "../Glyphs.js" as Glyphs

PanelPopup {
  id: panel

  property var tray: null
  property Item manageAnchor: null
  readonly property var items: panel.tray ? panel.tray.allItems : []

  panelId: "trayManage"
  title: "System tray"
  implicitWidth: UiStyle.space(320)
  anchorItem: panel.manageAnchor

  function showAt(anchor) {
    panel.manageAnchor = anchor
    panel.open()
  }

  onOpenedChanged: if (!panel.opened) clearTimer.restart()

  Timer {
    id: clearTimer
    interval: 200
    onTriggered: if (!panel.opened) panel.manageAnchor = null
  }

  Text {
    width: parent.width
    text: "Pinned icons stay on the bar. The rest wait in the drawer: hover the chevron to show them. Hidden icons never show."
    textFormat: Text.PlainText
    wrapMode: Text.Wrap
    color: Theme.muted
    font.family: Theme.fontFamily
    font.pixelSize: UiStyle.fontSmall
  }

  Text {
    visible: panel.items.length === 0
    width: parent.width
    text: "No apps are in the tray."
    textFormat: Text.PlainText
    color: Theme.muted
    font.family: Theme.fontFamily
    font.pixelSize: UiStyle.fontSmall
    font.italic: true
  }

  Repeater {
    model: panel.items

    PanelRow {
      id: itemRow
      required property var modelData

      readonly property string itemId: String(itemRow.modelData.id || "")
      readonly property bool pinned: !!panel.tray && panel.tray.pinnedIds.indexOf(itemRow.itemId) !== -1
      readonly property bool hidden: !!panel.tray && panel.tray.hiddenIds.indexOf(itemRow.itemId) !== -1

      width: parent.width
      iconSource: String(itemRow.modelData.icon || "")
      text: panel.tray ? panel.tray.displayName(itemRow.modelData) : itemRow.itemId
      detail: itemRow.pinned ? "Pinned" : itemRow.hidden ? "Hidden" : "In the drawer"
      selected: itemRow.pinned
      opacity: itemRow.hidden ? 0.6 : 1
      onActivated: if (panel.tray) panel.tray.togglePin(itemRow.itemId)
      onSecondaryActivated: if (panel.tray) panel.tray.toggleHide(itemRow.itemId)

      trailingControl: Component {
        Row {
          spacing: UiStyle.gapSm

          Button {
            iconText: Glyphs.EYE
            text: itemRow.hidden ? "Show" : "Hide"
            fontSize: UiStyle.fontSmall
            iconSize: UiStyle.fontSmall
            horizontalPadding: UiStyle.gapMd
            verticalPadding: UiStyle.space(3)
            onClicked: if (panel.tray) panel.tray.toggleHide(itemRow.itemId)
          }

          Button {
            iconText: Glyphs.PIN
            text: itemRow.pinned ? "Unpin" : "Pin"
            selected: itemRow.pinned
            fontSize: UiStyle.fontSmall
            iconSize: UiStyle.fontSmall
            horizontalPadding: UiStyle.gapMd
            verticalPadding: UiStyle.space(3)
            onClicked: if (panel.tray) panel.tray.togglePin(itemRow.itemId)
          }
        }
      }
    }
  }
}
