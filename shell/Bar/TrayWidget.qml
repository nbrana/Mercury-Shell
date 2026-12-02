pragma ComponentBehavior: Bound

import QtQuick
import Quickshell
import Quickshell.Services.SystemTray
import Quickshell.Widgets

// System tray: one icon per StatusNotifier item. Left click activates the item, or
// opens its menu when it has only a menu. Right click opens the menu when the item
// has one, otherwise sends its secondary action. Middle click is the secondary action.
// Port of omarchy/shell/plugins/bar/widgets/Tray.qml, minus Omarchy's drawer.
Row {
  id: root

  // The owning PanelWindow (Bar.qml). Set by WidgetSlot.
  property var bar: null

  spacing: 6

  Repeater {
    model: SystemTray.items.values

    delegate: Item {
      id: trayItem

      required property var modelData

      implicitWidth: 16
      implicitHeight: 16

      // StatusNotifier menus open at the icon's bottom edge, in the bar window.
      function openMenu() {
        if (!root.bar || !trayItem.modelData.display) return
        var p = trayItem.mapToItem(null, 0, trayItem.height)
        trayItem.modelData.display(root.bar, p.x, p.y)
      }

      IconImage {
        anchors.fill: parent
        implicitSize: 16
        source: Quickshell.iconPath(String(trayItem.modelData.icon || ""), true)
      }

      MouseArea {
        anchors.fill: parent
        cursorShape: Qt.PointingHandCursor
        acceptedButtons: Qt.LeftButton | Qt.RightButton | Qt.MiddleButton

        onClicked: (mouse) => {
          var item = trayItem.modelData
          if (mouse.button === Qt.LeftButton) {
            if (item.onlyMenu) trayItem.openMenu()
            else item.activate()
          } else if (mouse.button === Qt.RightButton) {
            if (item.hasMenu) trayItem.openMenu()
            else item.secondaryActivate()
          } else {
            item.secondaryActivate()
          }
        }
      }
    }
  }
}
