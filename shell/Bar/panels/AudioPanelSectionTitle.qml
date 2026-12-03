import QtQuick
import qs.Commons
import qs.Ui as Ui

// A section header for the audio panels: the name on the left and a readout (a percentage)
// on the right. API: text, value ("" hides it), dim (fades the readout, e.g. muted).
Item {
  id: root

  property string text: ""
  property string value: ""
  property bool dim: false

  width: parent ? parent.width : implicitWidth
  implicitHeight: Math.max(header.implicitHeight, readout.implicitHeight)

  Ui.SectionHeader {
    id: header
    anchors.left: parent.left
    anchors.verticalCenter: parent.verticalCenter
    text: root.text
  }

  Text {
    id: readout
    visible: root.value !== ""
    anchors.right: parent.right
    anchors.rightMargin: Ui.UiStyle.space(6)
    anchors.verticalCenter: parent.verticalCenter
    text: root.value
    textFormat: Text.PlainText
    color: Theme.muted
    opacity: root.dim ? 0.5 : 1
    font.family: Theme.fontFamily
    font.pixelSize: Ui.UiStyle.fontSmall
    font.bold: true
  }
}
