import QtQuick
import qs.Commons
import qs.Ui as Ui

// A label over a value, for the power panel's stats ("Battery size" / "53.1 Wh").
// API: label, value, valueColor.
Column {
  id: root

  property string label: ""
  property string value: ""
  property color valueColor: Theme.foreground

  spacing: 1

  Text {
    width: parent.width
    text: root.label
    textFormat: Text.PlainText
    elide: Text.ElideRight
    color: Theme.muted
    font.family: Theme.fontFamily
    font.pixelSize: Ui.UiStyle.fontSmall
  }

  Text {
    width: parent.width
    text: root.value
    textFormat: Text.PlainText
    elide: Text.ElideRight
    color: root.valueColor
    font.family: Theme.fontFamily
    font.pixelSize: Ui.UiStyle.fontBody
    font.bold: true
  }
}
