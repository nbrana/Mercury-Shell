pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Controls.Basic as T
import qs.Commons

// Themed single-select dropdown: a trigger row and a list popup below it.
// API: label (shown above unless showLabel is false), value, options (string[] or
//   [{ value, label }]), placeholderText (shown when value matches nothing and is
//   empty), rowHeight, popupRowHeight, maxRows (8), hasCursor, popupOpen (read-only),
//   open(), close(), toggle(), panelFocusable (true: Enter/Space opens), ownerPanel.
// Keyboard: Tab focuses the trigger; Enter/Space/Down/j opens; in the list j/k/Up/Down
//   walk, Enter picks, Esc closes.
// Signals: changed(string value) when the user picks; hovered(bool).
Item {
  id: root

  property string label: ""
  property string value: ""
  property var options: []
  property string placeholderText: ""
  property bool showLabel: true
  property int rowHeight: UiStyle.controlHeight
  property int popupRowHeight: UiStyle.popupRowHeight
  property int maxRows: 8
  property bool hasCursor: false
  property bool panelFocusable: true
  property var ownerPanel: null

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
  function currentLabel() {
    for (var i = 0; i < root.options.length; i++) {
      if (root.optionValue(root.options[i]) === root.value) return root.optionLabel(root.options[i])
    }
    return root.value
  }

  implicitWidth: UiStyle.space(220)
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
      text: root.currentLabel() || root.placeholderText
      textFormat: Text.PlainText
      color: root.currentLabel() ? Theme.foreground : Theme.muted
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
      padding: 2
      closePolicy: T.Popup.CloseOnPressOutsideParent | T.Popup.CloseOnEscape
      focus: true
      implicitHeight: Math.min(root.options.length, root.maxRows) * root.popupRowHeight + topPadding + bottomPadding

      background: Rectangle {
        color: Theme.background
        border.color: Theme.overlay
        border.width: UiStyle.borderWidth
        radius: Theme.radius - 2
      }

      onOpened: {
        pointerGate.reset()
        list.currentIndex = Math.max(0, list.indexOfValue(root.value))
        list.positionViewAtIndex(list.currentIndex, ListView.Contain)
        list.forceActiveFocus()
      }
      onClosed: if (root.ownerPanel) trigger.forceActiveFocus()

      contentItem: ListView {
        id: list
        clip: true
        boundsBehavior: Flickable.StopAtBounds
        implicitHeight: contentHeight
        model: root.options
        currentIndex: -1

        function indexOfValue(v) {
          for (var i = 0; i < root.options.length; i++) {
            if (root.optionValue(root.options[i]) === v) return i
          }
          return -1
        }
        function selectCurrent() {
          if (list.currentIndex < 0 || list.currentIndex >= root.options.length) return
          var v = root.optionValue(root.options[list.currentIndex])
          root.value = v
          root.changed(v)
          popup.close()
        }

        Keys.onPressed: (event) => {
          if (event.key === Qt.Key_Escape) popup.close()
          else if (event.key === Qt.Key_Down || event.text === "j") {
            pointerGate.reset()
            list.currentIndex = Math.min(root.options.length - 1, list.currentIndex + 1)
          } else if (event.key === Qt.Key_Up || event.text === "k") {
            pointerGate.reset()
            list.currentIndex = Math.max(0, list.currentIndex - 1)
          } else if (event.key === Qt.Key_Return || event.key === Qt.Key_Enter || event.key === Qt.Key_Space) {
            list.selectCurrent()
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
            anchors.left: parent.left
            anchors.right: parent.right
            anchors.leftMargin: UiStyle.space(10)
            anchors.rightMargin: UiStyle.space(10)
            anchors.verticalCenter: parent.verticalCenter
            text: root.optionLabel(option.modelData)
            textFormat: Text.PlainText
            color: root.optionValue(option.modelData) === root.value ? Theme.accent : Theme.foreground
            font.family: Theme.fontFamily
            font.pixelSize: UiStyle.fontBody
            elide: Text.ElideRight
          }

          MouseArea {
            anchors.fill: parent
            hoverEnabled: true
            cursorShape: Qt.PointingHandCursor
            onPositionChanged: (mouse) => {
              if (pointerGate.moved(option, mouse)) list.currentIndex = option.index
            }
            onClicked: {
              list.currentIndex = option.index
              list.selectCurrent()
            }
          }
        }
      }
    }
  }

  Component.onCompleted: if (!root.ownerPanel) root.ownerPanel = PanelRegistry.panelFor(root)
}
