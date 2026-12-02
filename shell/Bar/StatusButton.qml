import QtQuick
import qs.Commons

// A bar chip: one glyph and optional text. With panelId set, a left click toggles
// that popup on the owning bar (bar.activePanel). Popups declared as children load
// into `data`, so they anchor to this chip. Right click and wheel are signals for
// the widget to act on.
Rectangle {
  id: chip

  // The owning PanelWindow (Bar.qml). Set by WidgetSlot.
  property var bar: null
  // Popup name, as in bar.activePanel. "" for a plain button.
  property string panelId: ""
  property string glyph: ""
  property string text: ""
  property color glyphColor: Theme.foreground
  property color textColor: Theme.foreground

  signal primaryClicked()
  signal secondaryClicked()
  signal scrolled(int delta)

  readonly property bool panelOpen: !!chip.bar && chip.panelId !== "" && chip.bar.activePanel === chip.panelId
  // Whether the popup was open when the press began. Pressing outside a popup
  // closes it before the click arrives, so the click must not reopen it.
  property bool wasOpen: false

  implicitWidth: row.implicitWidth + 16
  implicitHeight: 24
  width: implicitWidth
  height: implicitHeight
  radius: 4
  color: (chip.panelOpen || area.containsMouse) ? Theme.surface : "transparent"

  Row {
    id: row
    anchors.centerIn: parent
    spacing: 6

    Text {
      visible: chip.glyph !== ""
      text: chip.glyph
      color: chip.glyphColor
      font.family: Theme.iconFamily
      font.pixelSize: Theme.fontSize
      anchors.verticalCenter: parent.verticalCenter
    }

    Text {
      visible: chip.text !== ""
      text: chip.text
      color: chip.textColor
      font.family: Theme.fontFamily
      font.pixelSize: Theme.fontSize
      anchors.verticalCenter: parent.verticalCenter
    }
  }

  MouseArea {
    id: area
    anchors.fill: parent
    hoverEnabled: true
    acceptedButtons: Qt.LeftButton | Qt.RightButton | Qt.MiddleButton

    onPressed: (mouse) => {
      chip.wasOpen = chip.panelOpen
    }

    onClicked: (mouse) => {
      if (mouse.button === Qt.LeftButton) {
        if (chip.panelId !== "" && chip.bar) chip.bar.activePanel = chip.wasOpen ? "" : chip.panelId
        chip.primaryClicked()
      } else {
        chip.secondaryClicked()
      }
    }

    onWheel: (wheel) => {
      chip.scrolled(wheel.angleDelta.y > 0 ? 1 : -1)
      wheel.accepted = true
    }
  }
}
