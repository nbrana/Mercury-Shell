// The media widget's cover-art panel (port of the popup in Omarchy's media
// BarWidget.qml), id "media". Reads Services Media.
//   - art (decoded only while the panel is open), title, artist, album
//   - a progress line when the player reports its position
//   - previous / play-pause / next buttons
//   - with more than one player, a row per source; Enter or click makes it the active one
// Keys: the panel's own (j/k, Enter, Esc, Tab), plus these letters:
// p play / pause, n next, b previous, s next source.

pragma ComponentBehavior: Bound

import QtQuick
import qs.Commons
import qs.Services
import qs.Ui
import "../Glyphs.js" as Glyphs

PanelPopup {
  id: panel

  panelId: "media"
  implicitWidth: UiStyle.space(340)

  readonly property var sources: Array.isArray(Media.sourcePlayers) ? Media.sourcePlayers : []

  function clock(seconds) {
    var s = Math.max(0, Math.floor(Number(seconds) || 0))
    var h = Math.floor(s / 3600)
    var m = Math.floor((s % 3600) / 60)
    var r = s % 60
    var mm = h > 0 && m < 10 ? "0" + m : String(m)
    return (h > 0 ? h + ":" : "") + mm + ":" + (r < 10 ? "0" : "") + r
  }

  onTextKey: (text, modifiers) => {
    if (text === "p") Media.playPause()
    else if (text === "n") Media.next()
    else if (text === "b") Media.previous()
    else if (text === "s") Media.sourceNext()
  }

  // ---- hero: art and track ------------------------------------------------------

  Item {
    width: parent.width
    height: UiStyle.space(72)

    Rectangle {
      id: artFrame
      anchors.left: parent.left
      anchors.verticalCenter: parent.verticalCenter
      width: UiStyle.space(72)
      height: UiStyle.space(72)
      radius: Theme.radius - 2
      color: UiStyle.normalFill
      border.color: UiStyle.normalBorder
      border.width: UiStyle.borderWidth
      clip: true

      SizedImage {
        id: art
        anchors.fill: parent
        anchors.margins: UiStyle.space(2)
        crop: true
        cache: false
        url: panel.opened && Media.artUrl !== "" ? Media.artUrl : ""
        visible: String(url) !== ""
      }

      Text {
        anchors.centerIn: parent
        visible: art.status !== Image.Ready
        text: Glyphs.MUSIC
        color: Theme.muted
        font.family: Theme.iconFamily
        font.pixelSize: UiStyle.fontDisplay
      }
    }

    Column {
      anchors.left: artFrame.right
      anchors.leftMargin: UiStyle.gapLg
      anchors.right: parent.right
      anchors.verticalCenter: parent.verticalCenter
      spacing: UiStyle.space(3)

      Text {
        width: parent.width
        text: Media.title !== "" ? Media.title : "Nothing playing"
        textFormat: Text.PlainText
        elide: Text.ElideRight
        color: Theme.foreground
        font.family: Theme.fontFamily
        font.pixelSize: UiStyle.fontTitle
        font.bold: true
      }

      Text {
        width: parent.width
        visible: text !== ""
        text: Media.artist
        textFormat: Text.PlainText
        elide: Text.ElideRight
        color: Theme.foreground
        opacity: 0.8
        font.family: Theme.fontFamily
        font.pixelSize: UiStyle.fontBody
      }

      Text {
        width: parent.width
        visible: text !== ""
        text: Media.album
        textFormat: Text.PlainText
        elide: Text.ElideRight
        color: Theme.muted
        font.family: Theme.fontFamily
        font.pixelSize: UiStyle.fontSmall
      }

      Text {
        width: parent.width
        visible: text !== "" && panel.sources.length <= 1
        text: Media.identity
        textFormat: Text.PlainText
        elide: Text.ElideRight
        color: Theme.muted
        font.family: Theme.fontFamily
        font.pixelSize: UiStyle.fontSmall
      }
    }
  }

  // ---- position -----------------------------------------------------------------

  Item {
    width: parent.width
    visible: Media.positionSupported && Media.length > 0
    height: visible ? UiStyle.space(18) : 0

    Text {
      id: elapsed
      anchors.left: parent.left
      anchors.verticalCenter: parent.verticalCenter
      text: panel.clock(Media.position)
      color: Theme.muted
      font.family: Theme.fontFamily
      font.pixelSize: UiStyle.fontSmall
    }

    Text {
      id: total
      anchors.right: parent.right
      anchors.verticalCenter: parent.verticalCenter
      text: panel.clock(Media.length)
      color: Theme.muted
      font.family: Theme.fontFamily
      font.pixelSize: UiStyle.fontSmall
    }

    Rectangle {
      anchors.left: elapsed.right
      anchors.right: total.left
      anchors.leftMargin: UiStyle.gapMd
      anchors.rightMargin: UiStyle.gapMd
      anchors.verticalCenter: parent.verticalCenter
      height: UiStyle.space(4)
      radius: height / 2
      color: UiStyle.separator

      Rectangle {
        width: Math.round(parent.width * Util.clamp(Media.length > 0 ? Media.position / Media.length : 0, 0, 1))
        height: parent.height
        radius: parent.radius
        color: Theme.accent
      }
    }
  }

  // ---- transport ----------------------------------------------------------------

  Row {
    anchors.horizontalCenter: parent.horizontalCenter
    spacing: UiStyle.gapMd
    LayoutMirroring.enabled: false
    LayoutMirroring.childrenInherit: true

    Button {
      panelFocusable: true
      iconText: Glyphs.MEDIA_PREV
      tooltipText: "Previous (b)"
      enabled: Media.canGoPrevious
      horizontalPadding: UiStyle.gapLg
      verticalPadding: UiStyle.gapSm
      onClicked: Media.previous()
    }

    Button {
      panelFocusable: true
      iconText: Media.playing ? Glyphs.MEDIA_PAUSE : Glyphs.MEDIA_PLAY
      tooltipText: Media.playing ? "Pause (p)" : "Play (p)"
      enabled: Media.canTogglePlaying
      iconSize: UiStyle.fontTitle + 4
      horizontalPadding: UiStyle.gapLg + UiStyle.gapSm
      verticalPadding: UiStyle.gapSm
      onClicked: Media.playPause()
    }

    Button {
      panelFocusable: true
      iconText: Glyphs.MEDIA_NEXT
      tooltipText: "Next (n)"
      enabled: Media.canGoNext
      horizontalPadding: UiStyle.gapLg
      verticalPadding: UiStyle.gapSm
      onClicked: Media.next()
    }
  }

  // ---- sources ------------------------------------------------------------------

  Separator {
    width: parent.width
    visible: panel.sources.length > 1
  }

  SectionHeader {
    visible: panel.sources.length > 1
    text: "Sources"
  }

  Repeater {
    model: panel.sources.length > 1 ? panel.sources : []

    PanelRow {
      id: sourceRow
      required property var modelData

      readonly property bool isActive: Media.activePlayer !== null && Media.playerKey(Media.activePlayer) === Media.playerKey(sourceRow.modelData)

      width: parent.width
      glyph: sourceRow.modelData && sourceRow.modelData.isPlaying ? Glyphs.MEDIA_PAUSE : Glyphs.MEDIA_PLAY
      text: sourceRow.modelData ? String(sourceRow.modelData.trackTitle || Media.labelFor(sourceRow.modelData) || "Media source") : "Media source"
      detail: sourceRow.modelData ? String(sourceRow.modelData.trackArtist || sourceRow.modelData.identity || "") : ""
      selected: sourceRow.isActive
      onActivated: Media.selectPlayer(Media.playerKey(sourceRow.modelData))
    }
  }
}
