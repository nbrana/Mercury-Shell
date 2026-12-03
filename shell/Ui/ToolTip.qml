import QtQuick
import QtQuick.Controls.Basic as T
import qs.Commons

// Themed tooltip (Qt Quick Controls ToolTip). Declare inside the hovered item and bind
// `visible`, e.g. ToolTip { visible: mouse.containsMouse; text: "Forget network" }.
// API: everything T.ToolTip has (text, delay 400 by default, timeout, x/y), plus
// panelForeground, panelBackground, panelBorder, fontFamily, fontSize. Text wraps once
// an instance caps its width. Renders inside its window, so near a small window's
// edge it is clipped; panels and overlays are full-screen surfaces, so they are fine.
T.ToolTip {
  id: root

  property color panelForeground: Theme.foreground
  property color panelBackground: Theme.background
  property color panelBorder: Theme.overlay
  property string fontFamily: Theme.fontFamily
  property real fontSize: UiStyle.fontSmall

  delay: 400
  padding: 0

  background: Rectangle {
    color: root.panelBackground
    border.color: root.panelBorder
    border.width: UiStyle.borderWidth
    radius: Theme.radius - 2
  }

  contentItem: Text {
    text: root.text
    textFormat: Text.PlainText
    color: root.panelForeground
    font.family: root.fontFamily
    font.pixelSize: root.fontSize
    wrapMode: Text.WordWrap
    leftPadding: UiStyle.gapMd
    rightPadding: UiStyle.gapMd
    topPadding: UiStyle.gapSm
    bottomPadding: UiStyle.gapSm
  }
}
