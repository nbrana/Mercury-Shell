import QtQuick
import Quickshell
import qs.Commons

// One bar per monitor. Three slots (left, centre, right) come from Config
// `bar.layout`, each a list of widget names that WidgetSlot.qml maps to files.
// Status widgets open popups below themselves; `activePanel` holds the open one's
// name, so at most one popup is open per bar. Ownership: docs/ARCHITECTURE.md.
PanelWindow {
  id: bar

  required property var modelData
  // The Menu instance from shell.qml; its toggle() opens the launcher.
  property var launcherWindow
  // Name of the open popup ("audio", "network", ...), or "" for none.
  property string activePanel: ""

  readonly property var layout: Config.get("bar.layout", ({ left: [], center: [], right: [] }))

  screen: bar.modelData
  anchors {
    top: true
    left: true
    right: true
  }
  implicitHeight: Config.get("bar.height", Theme.barHeight)
  exclusiveZone: implicitHeight
  color: Theme.background

  Row {
    anchors.left: parent.left
    anchors.leftMargin: 8
    anchors.verticalCenter: parent.verticalCenter
    spacing: 8

    Repeater {
      model: bar.layout.left || []
      delegate: WidgetSlot {
        required property var modelData
        widgetName: String(modelData)
        ownerBar: bar
      }
    }
  }

  Row {
    anchors.centerIn: parent
    spacing: 8

    Repeater {
      model: bar.layout.center || []
      delegate: WidgetSlot {
        required property var modelData
        widgetName: String(modelData)
        ownerBar: bar
      }
    }
  }

  Row {
    anchors.right: parent.right
    anchors.rightMargin: 8
    anchors.verticalCenter: parent.verticalCenter
    spacing: 8

    Repeater {
      model: bar.layout.right || []
      delegate: WidgetSlot {
        required property var modelData
        widgetName: String(modelData)
        ownerBar: bar
      }
    }
  }
}
