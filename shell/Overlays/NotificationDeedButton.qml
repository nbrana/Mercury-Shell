import QtQuick
import qs.Commons
import qs.Ui

// One thing a notification card can do (copy a code, an --action button, a sender
// action): a segment of the card's button bar, its label centred, filled on hover. It
// draws its own hairlines, above and on its leading side. Used by NotificationToast.qml.
// Ported from omarchy/shell/plugins/notifications/DeedButton.qml.
Item {
  id: button

  property var deed: ({})
  // Not "card": the toast's id is `card`, so a property of that name would bind to itself.
  property var toast: null
  property string hint: ""              // the number key, in keyboard mode
  property real rule: 1
  property color ruleColor: "transparent"
  property bool leftRule: false

  // Matched on the value: a card with two codes has two Copy buttons.
  readonly property bool taken: toast !== null && deed.kind === "code" && toast.copiedCode === String(deed.value)

  // The deck's hover region sits above every card, so hover is worked out from the
  // pointer position the deck hands down.
  readonly property bool hot: toast ? toast.pointerOver(button) : false

  // A tick rather than a past-tense verb, so the width does not change.
  readonly property string labelText: taken ? "\u{f012c}" : String(deed.label || "")

  Rectangle {
    anchors.fill: parent
    anchors.topMargin: button.rule
    anchors.leftMargin: button.leftRule ? button.rule : 0
    color: button.hot ? UiStyle.hoverFill : "transparent"
    Behavior on color { ColorAnimation { duration: UiStyle.duration(120) } }
  }

  Rectangle { width: parent.width; height: button.rule; color: button.ruleColor }
  Rectangle {
    visible: button.leftRule
    anchors.left: parent.left
    anchors.top: parent.top
    anchors.bottom: parent.bottom
    width: button.rule
    color: button.ruleColor
  }

  Row {
    id: content
    anchors.centerIn: parent
    anchors.verticalCenterOffset: button.rule / 2
    spacing: UiStyle.space(6)

    Text {
      id: hintText
      visible: button.hint !== ""
      text: button.hint
      textFormat: Text.PlainText
      color: Theme.accent
      font.family: Theme.fontFamily
      font.pixelSize: UiStyle.fontBody
      font.bold: true
    }

    Text {
      id: label
      // Cut short only when it cannot fit, measured apart from the label.
      readonly property real room: button.width - UiStyle.space(8)
                                   - (hintText.visible ? hintText.implicitWidth + content.spacing : 0)
      readonly property bool tooLong: labelMetrics.advanceWidth > room
      width: tooLong ? room : Math.ceil(labelMetrics.advanceWidth)
      text: button.labelText
      textFormat: Text.PlainText
      elide: tooLong ? Text.ElideRight : Text.ElideNone
      color: button.hot ? Theme.foreground : Theme.muted
      font.family: Theme.fontFamily
      font.pixelSize: UiStyle.fontBody
    }
  }

  TextMetrics {
    id: labelMetrics
    font: label.font
    text: button.labelText
  }

  MouseArea {
    anchors.fill: parent
    cursorShape: Qt.PointingHandCursor
    onClicked: if (button.toast) button.toast.doDeed(button.deed)
  }
}
