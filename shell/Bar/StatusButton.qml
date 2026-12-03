// A bar chip: one glyph and optional text, the base of most bar widgets.
//
// Panels: with panelId set, a left click (and a middle click when middleOpensPanel)
// toggles that panel on the owning bar (bar.activePanel). A panel can be declared as a
// child (it loads into `data` and gets bar/anchorItem from the widget), or named by
// `panelSource` ("panels/AudioPanel.qml", relative to Bar/): it is then loaded here and
// given bar and anchorItem, plus `panelProperties`, so a panel file another area owns
// can be missing or renamed without breaking the widget. A loaded panel's own panelId
// wins over this one. `panel` is the loaded panel item (or null).
//
// API
//   bar, settings, orientation, section   filled by WidgetSlot
//   panelId, panelSource, panelProperties, leftOpensPanel (true), middleOpensPanel
//   glyph, text, glyphColor, textColor, verticalText (shown under the glyph on a
//     vertical bar, where `text` is hidden: vertical bars are compact, icon-only)
//   tooltipText (hover tooltip beside the bar), highlighted (accent tint: "in use")
//   shown (false hides the chip and takes no room)
//   panelOpen (read-only), vertical (read-only), panel (read-only)
//   togglePanel(), openPanel(), closePanel()
// Signals: primaryClicked() (left), secondaryClicked() (right), middleClicked(),
//   scrolled(int steps): +1 per wheel notch up, -1 down; touchpad deltas accumulate.

import QtQuick
import qs.Commons
import qs.Ui

Rectangle {
  id: chip

  property var bar: null
  property var settings: ({})
  property int orientation: Qt.Horizontal
  property string section: ""

  property string panelId: ""
  property string panelSource: ""
  property var panelProperties: ({})
  property bool leftOpensPanel: true
  property bool middleOpensPanel: false

  property string glyph: ""
  property string text: ""
  property string verticalText: ""
  property color glyphColor: Theme.foreground
  property color textColor: Theme.foreground
  property string glyphFamily: Theme.iconFamily
  property string tooltipText: ""
  property bool highlighted: false
  property bool shown: true

  signal primaryClicked()
  signal secondaryClicked()
  signal middleClicked()
  signal scrolled(int delta)

  readonly property bool vertical: chip.orientation === Qt.Vertical || (!!chip.bar && chip.bar.vertical === true)
  readonly property int thickness: chip.bar && chip.bar.thickness ? chip.bar.thickness : Theme.barHeight
  readonly property var panel: panelLoader.item ? chip.loadedPanel() : null
  readonly property string effectivePanelId: chip.panel && chip.panel.panelId ? String(chip.panel.panelId) : chip.panelId
  readonly property bool panelOpen: !!chip.bar && chip.effectivePanelId !== "" && chip.bar.activePanel === chip.effectivePanelId
  readonly property alias hovered: area.containsMouse
  // Whether the panel was open when the press began.
  property bool wasOpen: false
  property real wheelAccumulator: 0

  function openPanel() {
    if (chip.panel && typeof chip.panel.open === "function") chip.panel.open()
    else if (chip.bar && chip.effectivePanelId !== "") chip.bar.activePanel = chip.effectivePanelId
  }

  function closePanel() {
    if (chip.panel && typeof chip.panel.close === "function") chip.panel.close()
    else if (chip.bar && chip.panelOpen) chip.bar.activePanel = ""
  }

  function togglePanel() {
    if (chip.wasOpen || chip.panelOpen) chip.closePanel()
    else chip.openPanel()
    chip.wasOpen = false
  }

  // One step per wheel notch; touchpads add up their small deltas (Omarchy's wheelSteps).
  function wheelSteps(delta) {
    delta = Math.max(-120, Math.min(120, delta))
    if (chip.wheelAccumulator * delta < 0) chip.wheelAccumulator = 0
    var total = chip.wheelAccumulator + delta
    var steps = total < 0 ? Math.ceil(total / 120) : Math.floor(total / 120)
    chip.wheelAccumulator = total - steps * 120
    return steps
  }

  // Untyped view of the loaded panel, so its properties are looked up at run time.
  function loadedPanel(): var {
    return panelLoader.item
  }

  function givePanel() {
    var p = chip.loadedPanel()
    if (!p) return
    if ("bar" in p) p.bar = chip.bar
    if ("anchorItem" in p) p.anchorItem = chip
    for (let key in chip.panelProperties) {
      if (key in p) p[key] = chip.panelProperties[key]
    }
  }

  onBarChanged: chip.givePanel()
  onPanelPropertiesChanged: chip.givePanel()

  visible: chip.shown
  implicitWidth: !chip.shown ? 0 : (chip.vertical ? Math.max(UiStyle.space(22), chip.thickness - UiStyle.space(6)) : row.implicitWidth + UiStyle.space(16))
  implicitHeight: !chip.shown ? 0 : (chip.vertical ? column.implicitHeight + UiStyle.space(8) : Math.max(UiStyle.space(20), Math.min(UiStyle.space(24), chip.thickness - UiStyle.space(6))))
  width: implicitWidth
  height: implicitHeight
  radius: 4
  color: chip.panelOpen || area.containsMouse ? Theme.surface
    : chip.highlighted ? Util.alpha(Theme.accent, 0.18)
    : "transparent"

  Loader {
    id: panelLoader
    active: chip.panelSource !== ""
    source: chip.panelSource !== "" ? Qt.resolvedUrl(chip.panelSource) : ""
    onLoaded: {
      chip.givePanel()
      Qt.callLater(chip.givePanel)
    }
  }

  Row {
    id: row
    visible: !chip.vertical
    anchors.centerIn: parent
    spacing: UiStyle.space(6)

    Text {
      visible: chip.glyph !== ""
      text: chip.glyph
      color: chip.glyphColor
      font.family: chip.glyphFamily
      font.pixelSize: Theme.fontSize
      anchors.verticalCenter: parent.verticalCenter
    }

    Text {
      visible: chip.text !== ""
      text: chip.text
      textFormat: Text.PlainText
      color: chip.textColor
      font.family: Theme.fontFamily
      font.pixelSize: Theme.fontSize
      anchors.verticalCenter: parent.verticalCenter
    }
  }

  Column {
    id: column
    visible: chip.vertical
    anchors.centerIn: parent
    spacing: 0

    Text {
      anchors.horizontalCenter: parent.horizontalCenter
      visible: chip.glyph !== "" || chip.verticalText === ""
      text: chip.glyph !== "" ? chip.glyph : chip.text.substring(0, 3)
      color: chip.glyph !== "" ? chip.glyphColor : chip.textColor
      font.family: chip.glyph !== "" ? chip.glyphFamily : Theme.fontFamily
      font.pixelSize: Theme.fontSize
    }

    Text {
      anchors.horizontalCenter: parent.horizontalCenter
      visible: chip.verticalText !== ""
      text: chip.verticalText
      textFormat: Text.PlainText
      color: chip.textColor
      font.family: Theme.fontFamily
      font.pixelSize: UiStyle.fontSmall
    }
  }

  MouseArea {
    id: area
    anchors.fill: parent
    hoverEnabled: true
    cursorShape: Qt.PointingHandCursor
    acceptedButtons: Qt.LeftButton | Qt.RightButton | Qt.MiddleButton

    onPressed: (mouse) => {
      chip.wasOpen = chip.panelOpen
    }

    onClicked: (mouse) => {
      if (mouse.button === Qt.LeftButton) {
        if (chip.leftOpensPanel && chip.effectivePanelId !== "") chip.togglePanel()
        chip.primaryClicked()
      } else if (mouse.button === Qt.MiddleButton) {
        if (chip.middleOpensPanel && chip.effectivePanelId !== "") chip.togglePanel()
        chip.middleClicked()
      } else {
        chip.secondaryClicked()
      }
    }

    onWheel: (wheel) => {
      var steps = chip.wheelSteps(wheel.angleDelta.y !== 0 ? wheel.angleDelta.y : wheel.angleDelta.x)
      if (steps !== 0) chip.scrolled(steps)
      wheel.accepted = true
    }
  }

  BarTooltip {
    target: chip
    bar: chip.bar
    text: chip.tooltipText
    shown: area.containsMouse && !chip.panelOpen
  }
}
