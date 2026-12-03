pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Controls.Basic as T
import qs.Commons

// Single-select dropdown whose popup leads with a filter field (for long lists such as
// timezones or keyboard layouts). Filtering is a case-insensitive substring match on
// each option's label and description; the filter clears when the popup closes.
// API: label, value, options (string[] or [{ value, label, description? }]),
//   placeholderText ("Search"), emptyText ("No matches"), triggerLabel (shown when value
//   matches nothing), showLabel, rowHeight, popupRowHeight, maxRows (8), hasCursor,
//   popupOpen (read-only), filtered (read-only), open(), close(), toggle(),
//   panelFocusable (true: Enter/Space opens), ownerPanel.
// Keyboard: Enter/Space opens with the filter focused; Down moves into the list, Up
//   from its first row returns to the filter; Enter picks (the first match from the
//   filter); Esc closes.
// Signals: changed(string value), hovered(bool).
Item {
  id: root

  property string label: ""
  property string value: ""
  property var options: []
  property string placeholderText: "Search"
  property string emptyText: "No matches"
  property string triggerLabel: ""
  property bool showLabel: true
  property int rowHeight: UiStyle.controlHeight
  property int popupRowHeight: UiStyle.popupRowHeight
  property int maxRows: 8
  property bool hasCursor: false
  property bool panelFocusable: true
  property var ownerPanel: null
  property var filtered: options

  readonly property bool popupOpen: popup.opened
  function open() { popup.open() }
  function close() { popup.close() }
  function toggle() { popup.opened ? popup.close() : popup.open() }
  function panelActivate(modifiers) { root.open() }

  signal changed(string value)
  signal hovered(bool isHovered)

  function optionValue(o) {
    return (o && typeof o === "object") ? String(o.value) : String(o)
  }
  function optionLabel(o) {
    return (o && typeof o === "object") ? String(o.label !== undefined ? o.label : o.value) : String(o)
  }
  function optionDescription(o) {
    return (o && typeof o === "object" && o.description) ? String(o.description) : ""
  }
  function currentLabel() {
    for (var i = 0; i < root.options.length; i++) {
      if (root.optionValue(root.options[i]) === root.value) return root.optionLabel(root.options[i])
    }
    return ""
  }
  function recompute() {
    var q = search.text.toLowerCase()
    if (!q) {
      root.filtered = root.options
      return
    }
    var out = []
    for (var i = 0; i < root.options.length; i++) {
      var o = root.options[i]
      if (root.optionLabel(o).toLowerCase().indexOf(q) >= 0 || root.optionDescription(o).toLowerCase().indexOf(q) >= 0) out.push(o)
    }
    root.filtered = out
  }
  function pick(o) {
    var v = root.optionValue(o)
    root.value = v
    root.changed(v)
    popup.close()
  }

  onOptionsChanged: root.recompute()

  implicitWidth: UiStyle.space(260)
  implicitHeight: (root.showLabel && root.label !== "" ? caption.implicitHeight + UiStyle.gapSm : 0) + root.rowHeight

  PointerMoveGate {
    id: pointerGate
    referenceItem: list
  }

  Text {
    id: caption
    visible: root.showLabel && root.label !== ""
    text: root.label
    textFormat: Text.PlainText
    color: Theme.muted
    font.family: Theme.fontFamily
    font.pixelSize: UiStyle.fontSmall
    font.bold: true
  }

  Rectangle {
    id: trigger

    readonly property bool hot: hover.hovered || root.hasCursor
    readonly property string shown: root.currentLabel() || root.triggerLabel

    anchors.bottom: parent.bottom
    width: parent.width
    height: root.rowHeight
    radius: Theme.radius - 2
    activeFocusOnTab: true
    color: trigger.activeFocus ? UiStyle.focusFill : (trigger.hot ? UiStyle.hoverFill : UiStyle.normalFill)
    border.width: UiStyle.borderWidth
    border.color: trigger.activeFocus ? UiStyle.focusBorder : (trigger.hot ? UiStyle.hoverBorder : UiStyle.normalBorder)

    HoverHandler {
      id: hover
      onHoveredChanged: root.hovered(hovered)
    }

    Keys.onPressed: (event) => {
      if (event.key === Qt.Key_Return || event.key === Qt.Key_Enter || event.key === Qt.Key_Space
          || event.key === Qt.Key_Down || event.text === "j") {
        root.toggle()
        event.accepted = true
      }
    }

    Text {
      anchors.left: parent.left
      anchors.right: chevron.left
      anchors.leftMargin: UiStyle.space(10)
      anchors.rightMargin: UiStyle.gapMd
      anchors.verticalCenter: parent.verticalCenter
      text: trigger.shown || root.placeholderText
      textFormat: Text.PlainText
      color: trigger.shown ? Theme.foreground : Theme.muted
      font.family: Theme.fontFamily
      font.pixelSize: UiStyle.fontBody
      elide: Text.ElideRight
    }

    Text {
      id: chevron
      anchors.right: parent.right
      anchors.rightMargin: UiStyle.gapMd
      anchors.verticalCenter: parent.verticalCenter
      text: "\u{f0140}"
      color: Theme.muted
      font.family: Theme.iconFamily
      font.pixelSize: UiStyle.fontBody
    }

    MouseArea {
      anchors.fill: parent
      cursorShape: Qt.PointingHandCursor
      onPositionChanged: (mouse) => {
        if (root.ownerPanel) root.ownerPanel.hoverRow(root, mouse)
      }
      onClicked: {
        trigger.forceActiveFocus()
        root.toggle()
      }
    }

    T.Popup {
      id: popup
      y: trigger.height + 2
      width: trigger.width
      padding: 4
      closePolicy: T.Popup.CloseOnPressOutsideParent | T.Popup.CloseOnEscape
      focus: true

      background: Rectangle {
        color: Theme.background
        border.color: Theme.overlay
        border.width: UiStyle.borderWidth
        radius: Theme.radius - 2
      }

      onOpened: {
        pointerGate.reset()
        list.currentIndex = -1
        search.forceActiveFocus()
      }
      onClosed: {
        search.text = ""
        if (root.ownerPanel) trigger.forceActiveFocus()
      }

      contentItem: Column {
        spacing: 4

        TextField {
          id: search
          width: parent.width
          panelFocusable: false
          placeholderText: root.placeholderText
          verticalPadding: UiStyle.space(4)
          onTextChanged: {
            root.recompute()
            list.currentIndex = -1
          }
          Keys.onPressed: (event) => {
            if (event.key === Qt.Key_Down) {
              if (root.filtered.length > 0) {
                list.currentIndex = 0
                list.forceActiveFocus()
              }
              event.accepted = true
            } else if (event.key === Qt.Key_Return || event.key === Qt.Key_Enter) {
              if (root.filtered.length > 0) root.pick(root.filtered[0])
              event.accepted = true
            } else if (event.key === Qt.Key_Escape) {
              popup.close()
              event.accepted = true
            }
          }
        }

        Text {
          visible: root.filtered.length === 0
          width: parent.width
          height: root.popupRowHeight
          verticalAlignment: Text.AlignVCenter
          horizontalAlignment: Text.AlignHCenter
          text: root.emptyText
          textFormat: Text.PlainText
          color: Theme.muted
          font.family: Theme.fontFamily
          font.pixelSize: UiStyle.fontBody
        }

        ListView {
          id: list
          visible: root.filtered.length > 0
          width: parent.width
          height: Math.min(root.filtered.length, root.maxRows) * root.popupRowHeight
          clip: true
          boundsBehavior: Flickable.StopAtBounds
          model: root.filtered
          currentIndex: -1

          Keys.onPressed: (event) => {
            if (event.key === Qt.Key_Escape) popup.close()
            else if (event.key === Qt.Key_Down || event.text === "j") {
              pointerGate.reset()
              list.currentIndex = Math.min(root.filtered.length - 1, list.currentIndex + 1)
            } else if (event.key === Qt.Key_Up || event.text === "k") {
              pointerGate.reset()
              if (list.currentIndex <= 0) {
                list.currentIndex = -1
                search.forceActiveFocus()
              } else {
                list.currentIndex = list.currentIndex - 1
              }
            } else if (event.key === Qt.Key_Return || event.key === Qt.Key_Enter || event.key === Qt.Key_Space) {
              if (list.currentIndex >= 0) root.pick(root.filtered[list.currentIndex])
            } else return
            event.accepted = true
          }

          WheelScroll {
            flickable: list
            stepHeight: root.popupRowHeight
            gate: pointerGate
          }

          delegate: Rectangle {
            id: option
            required property var modelData
            required property int index

            width: list.width
            height: root.popupRowHeight
            radius: Theme.radius - 3
            color: option.index === list.currentIndex ? UiStyle.hoverFill : "transparent"

            Text {
              id: optionLabel
              anchors.left: parent.left
              anchors.leftMargin: UiStyle.space(10)
              anchors.verticalCenter: parent.verticalCenter
              width: Math.min(implicitWidth, parent.width - UiStyle.space(20))
              text: root.optionLabel(option.modelData)
              textFormat: Text.PlainText
              color: root.optionValue(option.modelData) === root.value ? Theme.accent : Theme.foreground
              font.family: Theme.fontFamily
              font.pixelSize: UiStyle.fontBody
              elide: Text.ElideRight
            }

            Text {
              anchors.left: optionLabel.right
              anchors.leftMargin: UiStyle.gapMd
              anchors.right: parent.right
              anchors.rightMargin: UiStyle.space(10)
              anchors.verticalCenter: parent.verticalCenter
              text: root.optionDescription(option.modelData)
              textFormat: Text.PlainText
              color: Theme.muted
              font.family: Theme.fontFamily
              font.pixelSize: UiStyle.fontSmall
              elide: Text.ElideRight
            }

            MouseArea {
              anchors.fill: parent
              hoverEnabled: true
              cursorShape: Qt.PointingHandCursor
              onPositionChanged: (mouse) => {
                if (pointerGate.moved(option, mouse)) list.currentIndex = option.index
              }
              onClicked: root.pick(option.modelData)
            }
          }
        }
      }
    }
  }

  Component.onCompleted: if (!root.ownerPanel) root.ownerPanel = PanelRegistry.panelFor(root)
}
