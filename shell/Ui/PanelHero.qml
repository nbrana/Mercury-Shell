pragma ComponentBehavior: Bound

import QtQuick
import qs.Commons

// The large header block at the top of a panel: a big icon, a bold title with an
// optional detail pill, a small caps meta line, and an optional trailing control.
// API: glyph (Nerd Font icon) or iconComponent (any Component, wins over glyph),
//   title, meta (shown upper-case), detail (pill after the title), foreground,
//   fontFamily, iconSize, iconOpacity, metaOpacity, trailingControl (Component pinned
//   to the trailing edge, e.g. a ToggleSwitch; its room is reserved).
Item {
  id: root

  property string glyph: ""
  property Component iconComponent: null
  property string title: ""
  property string meta: ""
  property string detail: ""
  property color foreground: Theme.foreground
  property string fontFamily: Theme.fontFamily
  property real iconSize: UiStyle.fontDisplay
  property real iconOpacity: 1
  property alias metaOpacity: metaText.opacity
  property Component trailingControl: null

  readonly property real trailingInset: trailingLoader.status === Loader.Ready && trailingLoader.width > 0 ? trailingLoader.width + UiStyle.gapLg : 0

  width: parent ? parent.width : implicitWidth
  implicitWidth: 300
  implicitHeight: Math.max(iconLoader.implicitHeight, labels.implicitHeight, trailingLoader.implicitHeight)

  Component {
    id: glyphIcon
    Text {
      text: root.glyph
      color: root.foreground
      font.family: Theme.iconFamily
      font.pixelSize: root.iconSize
    }
  }

  Loader {
    id: iconLoader
    anchors.left: parent.left
    anchors.verticalCenter: parent.verticalCenter
    sourceComponent: root.iconComponent ? root.iconComponent : (root.glyph !== "" ? glyphIcon : null)
    opacity: root.iconOpacity
  }

  Column {
    id: labels
    anchors.left: iconLoader.right
    anchors.leftMargin: iconLoader.width > 0 ? UiStyle.gapLg : 0
    anchors.right: parent.right
    anchors.rightMargin: root.trailingInset
    anchors.verticalCenter: parent.verticalCenter
    spacing: 2

    Row {
      visible: root.title !== "" || root.detail !== ""
      width: parent.width
      spacing: UiStyle.gapMd

      Text {
        id: titleText
        visible: root.title !== ""
        width: Math.min(implicitWidth, Math.max(0, parent.width - (pill.visible ? pill.width + parent.spacing : 0)))
        text: root.title
        textFormat: Text.PlainText
        color: root.foreground
        font.family: root.fontFamily
        font.pixelSize: UiStyle.fontTitle
        font.bold: true
        elide: Text.ElideRight
        anchors.verticalCenter: parent.verticalCenter
      }

      Rectangle {
        id: pill
        visible: root.detail !== ""
        width: detailText.implicitWidth + UiStyle.space(10)
        height: detailText.implicitHeight + UiStyle.space(4)
        anchors.verticalCenter: parent.verticalCenter
        color: "transparent"
        radius: Theme.radius - 2
        border.width: UiStyle.borderWidth
        border.color: UiStyle.normalBorder

        Text {
          id: detailText
          anchors.centerIn: parent
          text: root.detail
          textFormat: Text.PlainText
          color: Theme.muted
          font.family: root.fontFamily
          font.pixelSize: UiStyle.fontSmall
          font.bold: true
        }
      }
    }

    Text {
      id: metaText
      width: parent.width
      visible: text !== ""
      text: root.meta.toUpperCase()
      textFormat: Text.PlainText
      color: Theme.muted
      font.family: root.fontFamily
      font.pixelSize: UiStyle.fontSmall
      font.bold: true
      font.letterSpacing: 1.2
      elide: Text.ElideRight
    }
  }

  Loader {
    id: trailingLoader
    anchors.right: parent.right
    anchors.verticalCenter: parent.verticalCenter
    sourceComponent: root.trailingControl
  }
}
