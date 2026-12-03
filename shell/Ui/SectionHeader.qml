import QtQuick
import qs.Commons

// Small bold muted label that introduces a panel section ("Output device", "Paired
// devices"). Sits between a Separator and the rows.
// API: everything Text has; text, foreground (Theme.muted), fontFamily, fontSize.
Text {
  id: root

  property color foreground: Theme.muted
  property string fontFamily: Theme.fontFamily
  property real fontSize: UiStyle.fontSmall

  textFormat: Text.PlainText
  color: root.foreground
  font.family: root.fontFamily
  font.pixelSize: root.fontSize
  font.bold: true
  topPadding: Math.ceil(root.fontSize * 0.15)
  elide: Text.ElideRight
}
