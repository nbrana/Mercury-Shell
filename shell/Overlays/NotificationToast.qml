pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Effects
import Quickshell
import qs.Commons
import qs.Services
import qs.Ui

// One notification card, drawn by Overlays/Notifications.qml. Services/Notifier.qml
// decides where it goes (`place`) and animates it there through its shared clock
// (`scene`); the card owns only what happens inside its own edges: icon, headline,
// relative time, body, the hover close mark, and the button bar (codes to copy,
// --action buttons, sender actions, numbered in keyboard mode).
// Ported from omarchy/shell/plugins/notifications/Toast.qml.
Item {
  id: card

  property var row: ({})
  property var place: ({ y: 0, scale: 1, opacity: 1, z: 1, front: true, hidden: false })
  property var scene: null                   // owns the clock; without it the card stands still
  property bool expanded: false
  property bool sole: false                  // the only card on screen
  property bool paused: false
  property bool hovered: false
  property bool selected: false              // the keyboard's card
  property double now: Date.now()
  property real baseWidth: UiStyle.space(380)
  property real minWidth: UiStyle.space(160)
  property real maxWidth: UiStyle.space(560)
  property var actions: []                   // what the sender put on the wire

  // The pointer in the deck's coordinates: the deck owns hover, so cards and their
  // buttons work out what is under it themselves.
  property real hoverX: -1
  property real hoverY: -1
  readonly property real localHoverX: hoverX - x
  readonly property real localHoverY: hoverY - y

  function pointerOver(item) {
    if (!hovered) return false
    var origin = item.mapToItem(card, 0, 0)
    return localHoverX >= origin.x && localHoverX <= origin.x + item.width
        && localHoverY >= origin.y && localHoverY <= origin.y + item.height
  }

  // Nothing while fresh, then minutes, then the clock time, then "Yesterday", then the day.
  function ago() {
    var t = Number(row.ts || 0) * 1000
    if (!t) return ""
    var s = Math.max(0, (now - t) / 1000)
    if (s < 300) return ""
    if (s < 3600) return Math.round(s / 60) + " min ago"
    var then = new Date(t)
    if (new Date(now).toDateString() === then.toDateString()) return Qt.formatTime(then, "HH:mm")
    if (new Date(now - 86400000).toDateString() === then.toDateString()) return "Yesterday"
    return Qt.formatDate(then, "ddd")
  }

  readonly property int fade: UiStyle.duration(150)

  signal expired()
  signal activated()
  signal dismissed()
  signal codeCopied(string code)
  signal actionInvoked(string identifier)
  signal execInvoked(int index)
  signal linkOpened()

  readonly property bool critical: row.urgency === 2
  readonly property color textColor: Theme.foreground
  readonly property color dimColor: Theme.muted
  readonly property color bodyColor: Util.mix(Theme.foreground, Theme.muted, 0.35)
  readonly property color accentColor: critical ? Theme.urgent : (row.urgency === 0 ? dimColor : Theme.accent)
  readonly property bool hasBody: String(row.body || "").length > 0
  readonly property string ageText: ago()
  readonly property bool redacted: Notifier.isRedacted(row)
  // Anonymous senders name no source worth a letter, and a summary that opens with
  // its own glyph already has its mark.
  readonly property bool anonymous: Notifier.isAnonymous(row.app)
  readonly property bool glyphLed: Notifier.glyphLed(row.summary)
  readonly property real contentPaddingY: hasBody ? UiStyle.space(10) : UiStyle.space(7)
  readonly property int borderWidth: Math.max(1, UiStyle.space(2))
  // A card behind the front of a collapsed deck is a shape: the cards are
  // translucent, so its text would read through the one in front.
  property real contentOpacity: expanded || place.front ? 1 : 0
  Behavior on contentOpacity {
    id: contentFade
    enabled: !(card.scene && card.scene.jumping)
    NumberAnimation {
      duration: contentFade.targetValue > 0 ? card.fade : card.fade / 2
      easing.type: Easing.OutCubic
    }
  }

  // The body opens in an open deck, or on hover when nothing else is on screen.
  readonly property bool bodyOpen: expanded || (hovered && sole)
  readonly property int bodyLines: bodyOpen ? 8 : 2

  readonly property var foundCodes: {
    var all = String(row.codes || row.code || "").split(" ")
    var out = []
    for (let i = 0; i < all.length; i++) if (all[i]) out.push(all[i])
    return out
  }

  // Every button, in NotificationDelivery.deeds order, with the code labels filled in.
  // Copy buttons need wl-copy; without it they are left off.
  readonly property var allDeeds: {
    var out = Notifier.cardDeeds(row, actions)
    var kept = []
    for (let i = 0; i < out.length; i++) {
      if (out[i].kind === "code") {
        if (!Notifier.canCopy) continue
        out[i].label = foundCodes.length > 1 ? "Copy " + out[i].value : "Copy code"
      }
      kept.push(out[i])
    }
    return kept
  }

  // A verification code is marked on the headline even where buttons are hidden.
  readonly property var marks: String(row.code || "") ? ["\u{f0306}"] : []

  function doDeed(deed) {
    var kind = String(deed.kind || "")
    if (kind === "action") { actionInvoked(String(deed.value)); return }
    if (kind === "exec") { execInvoked(Number(deed.value)); return }
    codeCopied(String(deed.value))
    copiedCode = String(deed.value)
    tick.restart()
  }

  // The code last copied, ticked for a moment: copying is silent.
  property string copiedCode: ""
  Timer { id: tick; interval: 1400; onTriggered: card.copiedCode = "" }

  // Pausing (hover, an open deck) holds the remaining time rather than restarting
  // it. An update (replaces_id) rewrites the row with a new arrival time and gets a
  // fresh display period; its picture may be new at the same path, so it reloads.
  property real remaining: Number(row.duration || 0)
  readonly property bool ticking: Number(row.duration || 0) > 0 && !paused
  readonly property string arrival: String(row.ts) + ":" + String(row.duration)
  property bool reloading: false
  onArrivalChanged: {
    remaining = Number(row.duration || 0)
    thumb.failed = 0
    reloading = true
    Qt.callLater(function() { card.reloading = false })
  }

  Timer {
    interval: 500
    repeat: true
    running: card.ticking && card.remaining > 0
    onTriggered: {
      card.remaining -= interval
      if (card.remaining <= 0) card.expired()
    }
  }

  // One-line toasts without buttons hug their text within [minWidth, maxWidth];
  // body and button cards keep the standard column.
  readonly property bool dynamicWidth: !hasBody && allDeeds.length === 0
  readonly property bool rightSideReserved: !dynamicWidth || hovered || ageText.length > 0
  readonly property real naturalWidth: Math.ceil(
    borderWidth * 2 + UiStyle.space(12) * 2
    + (thumb.visible ? thumb.width + layout.spacing : 0)
    + titleProbe.implicitWidth + 1
    + (titleMarks.visible ? titleMarks.width + UiStyle.space(7) : 0)
    + (rightSideReserved ? rightSide.width + UiStyle.space(8) : 0)
  )
  readonly property real targetWidth: dynamicWidth ? Math.min(maxWidth, Math.max(minWidth, naturalWidth)) : baseWidth
  property real drawnWidth: targetWidth

  width: drawnWidth > 0 ? drawnWidth : targetWidth
  height: body.height

  // Summed explicitly rather than taken from the laid-out height, which would loop.
  readonly property real textBlock: headline.height + (hasBody ? column.spacing + bodyBox.height : 0)
  // The same block at its two-line height: the icon is centred on this so a body
  // opening on hover does not walk it down the card.
  readonly property real restingBlock: headline.height + (hasBody ? column.spacing + bodyBox.restHeight : 0)
  readonly property real textOffset: Math.max(0, (thumb.height - restingBlock) / 2)
  readonly property real fixedHeight: borderWidth * 2 + contentPaddingY * 2 + Math.max(thumb.height, textOffset + textBlock)
  // The height this card's state implies; the deck lays out from it.
  readonly property real targetHeight: fixedHeight + deedArea.wanted
  // The height the scene says it is right now, on the way there.
  property real drawnHeight: targetHeight

  y: scene ? scene.at(row.key, "y") : 0
  z: place.z
  scale: scene ? scene.at(row.key, "scale") : 1
  opacity: place.hidden ? 0 : (scene ? scene.at(row.key, "opacity") : 1)
  transformOrigin: Item.Top
  // `visible` is deliberately unbound (it would loop through `heights`); a hidden
  // card is at opacity 0, and `enabled` refuses the pointer.
  enabled: !place.hidden && !place.leaving

  Rectangle {
    id: plate
    width: body.width
    height: body.height
    radius: Theme.radius
    color: Theme.background
    border.width: card.borderWidth
    border.color: card.critical ? Theme.urgent : Theme.surface
  }

  // The keyboard's card is tinted, buttons and all.
  Rectangle {
    anchors.fill: plate
    anchors.margins: card.borderWidth
    radius: Math.max(0, Theme.radius - card.borderWidth)
    visible: card.selected
    color: UiStyle.focusFill
  }

  Item {
    id: body
    width: parent.width
    height: card.drawnHeight
    clip: true

    Row {
      id: layout
      // Top-anchored: centred content would slide up as the card grows.
      anchors.left: parent.left
      anchors.top: parent.top
      anchors.leftMargin: card.borderWidth + UiStyle.space(12)
      anchors.topMargin: card.borderWidth + card.contentPaddingY
      width: Math.max(1, card.targetWidth - card.borderWidth * 2 - UiStyle.space(12) * 2)
      spacing: thumb.compact ? UiStyle.space(8) : UiStyle.space(12)

      // The sender's image, else the icon found for its source, else the glyph the
      // sender asked for, else the first letter of the source.
      Item {
        id: thumb
        readonly property bool pictured: picture.status === Image.Ready && best !== ""
        readonly property bool glyphed: !pictured && String(card.row.glyph || "").length > 0
        readonly property bool lettered: !pictured && !glyphed && !card.anonymous && !card.glyphLed
        // A one-line toast keeps its glyph at text size beside the line.
        readonly property bool compact: glyphed && !card.hasBody
        readonly property real slot: UiStyle.space(40)
        width: pictured || lettered ? slot : glyphed ? (compact ? glyphText.implicitWidth : slot) : 0
        height: width > 0 ? (compact ? glyphText.implicitHeight : slot) : 0
        visible: width > 0
        y: Math.max(0, (card.restingBlock - height) / 2)
        opacity: card.contentOpacity

        function iconUrl(name) {
          var value = String(name || "")
          if (!value) return ""
          if (value.charAt(0) === "/") return Notifier.imageUrl(value)
          return String(Quickshell.iconPath(value, true) || "")
        }

        function firstOf(names, look) {
          for (let i = 0; i < names.length; i++) {
            let found = look(names[i])
            if (found) return found
          }
          return ""
        }

        // What the sender handed over: an in-process pixmap or a local file.
        readonly property string sent: /^image:\/\/qsimage\/[0-9]+\/[0-9]+$/.test(String(card.row.image || ""))
                                       ? String(card.row.image) : Notifier.imageUrl(card.row.image)

        // Best first: the sender's picture, the icon theme, then a desktop entry's
        // icon. A file that will not load gives way to the next.
        readonly property var sources: {
          var appsRevision = DesktopEntries.applications.values.length
          var want = Notifier.iconCandidates(card.row)
          var found = [sent,
            firstOf(want.themed, function(name) { return thumb.iconUrl(name) }),
            firstOf(want.entries, function(name) {
              var entry = DesktopEntries.heuristicLookup(name)
              return entry ? thumb.iconUrl(entry.icon) : ""
            })]
          return found.filter(function(url, i) { return url && found.indexOf(url) === i })
        }
        readonly property string sourcesKey: sources.join("\n")
        property int failed: 0
        onSourcesKeyChanged: failed = 0
        readonly property string best: sources[failed] || ""
        readonly property bool photo: best !== "" && best === sent
        readonly property bool mono: !photo && Notifier.isSymbolicIcon(best)

        Rectangle {
          anchors.fill: parent
          visible: thumb.lettered
          radius: Theme.radius
          color: Util.alpha(card.accentColor, 0.16)

          Text {
            anchors.centerIn: parent
            textFormat: Text.PlainText
            text: String(card.row.source || card.row.app || "?").substring(0, 1).toUpperCase()
            color: card.dimColor
            font.family: Theme.fontFamily
            font.pixelSize: UiStyle.fontBody
            font.weight: Font.DemiBold
          }
        }

        Text {
          id: glyphText
          anchors.centerIn: parent
          visible: thumb.glyphed
          textFormat: Text.PlainText
          text: String(card.row.glyph || "")
          color: card.textColor
          font.family: Theme.iconFamily
          font.pixelSize: thumb.compact ? UiStyle.iconSize : UiStyle.fontDisplay
        }

        Image {
          id: picture
          anchors.fill: parent
          visible: thumb.pictured
          source: card.reloading ? "" : thumb.best
          onStatusChanged: if (status === Image.Error && thumb.failed < thumb.sources.length) thumb.failed += 1
          // A photo fills its square; an app icon keeps its own shape.
          fillMode: thumb.photo ? Image.PreserveAspectCrop : Image.PreserveAspectFit
          sourceSize.width: thumb.slot * 2
          sourceSize.height: thumb.slot * 2
          asynchronous: true
          // A sender may write each picture to the same path (cover art, say).
          cache: !(thumb.photo && thumb.best.indexOf("file:") === 0)
          readonly property bool rounded: thumb.photo && Theme.radius > 0
          opacity: thumb.mono ? 0.85 : 1
          // A one-colour icon is tinted with the theme's text colour; a photo is rounded.
          layer.enabled: visible && (thumb.mono || rounded)
          layer.effect: MultiEffect {
            maskEnabled: picture.rounded
            maskSource: mask
            brightness: thumb.mono ? 1.0 : 0.0
            colorization: thumb.mono ? 1.0 : 0.0
            colorizationColor: card.textColor
          }
        }

        Rectangle {
          id: mask
          anchors.fill: parent
          visible: false
          layer.enabled: true
          radius: Theme.radius
          // Only its alpha is read by the mask; any opaque token will do.
          color: Theme.foreground
        }
      }

      Column {
        id: column
        y: card.textOffset
        width: layout.width - (thumb.visible ? thumb.width + layout.spacing : 0)
        spacing: UiStyle.space(3)

        // Title, marks, and when it arrived.
        Item {
          id: headline
          width: parent.width
          height: Math.max(title.implicitHeight, rightSide.height)
          opacity: card.contentOpacity

          Text {
            id: title
            anchors.left: parent.left
            anchors.verticalCenter: parent.verticalCenter
            width: Math.max(1, parent.width
                   - (card.rightSideReserved ? rightSide.width + UiStyle.space(8) : 0)
                   - (titleMarks.visible ? titleMarks.width + UiStyle.space(7) : 0))
            textFormat: Text.PlainText
            text: card.redacted ? "Verification notification" : String(card.row.summary || "")
            color: card.textColor
            font.family: Theme.fontFamily
            font.pixelSize: UiStyle.fontBody
            font.bold: true
            wrapMode: Text.Wrap
            maximumLineCount: card.bodyOpen ? 8 : 3
            elide: Text.ElideRight
          }

          // Unwrapped measure of the headline, so a one-line card can size itself to
          // its words without feeding back into title.width.
          Text {
            id: titleProbe
            visible: false
            textFormat: Text.PlainText
            text: title.text
            font: title.font
          }

          Row {
            id: titleMarks
            visible: card.marks.length > 0
            anchors.verticalCenter: title.verticalCenter
            readonly property real titleInk: Math.min(title.implicitWidth, title.width)
            x: title.x + titleInk + UiStyle.space(7)
            spacing: UiStyle.space(5)

            Repeater {
              model: card.marks

              Text {
                required property var modelData
                textFormat: Text.PlainText
                text: modelData
                color: card.textColor
                opacity: 0.9
                font.family: Theme.iconFamily
                font.pixelSize: UiStyle.fontBody
              }
            }
          }

          Row {
            id: rightSide
            anchors.right: parent.right
            anchors.verticalCenter: title.verticalCenter
            spacing: UiStyle.space(5)

            // The time and the hover close mark share one square and crossfade.
            Item {
              width: Math.max(stamp.implicitWidth, shut.implicitWidth)
              height: Math.max(stamp.implicitHeight, shut.implicitHeight)
              anchors.verticalCenter: parent.verticalCenter

              Text {
                id: stamp
                anchors.centerIn: parent
                textFormat: Text.PlainText
                text: card.ageText
                color: card.dimColor
                opacity: card.hovered ? 0 : 1
                visible: opacity > 0.01
                font.family: Theme.fontFamily
                font.pixelSize: UiStyle.fontSmall
                Behavior on opacity { NumberAnimation { duration: card.fade; easing.type: Easing.InOutQuad } }
              }

              Item {
                id: shut
                anchors.right: parent.right
                anchors.verticalCenter: parent.verticalCenter
                implicitWidth: closeMark.implicitWidth + UiStyle.space(6)
                implicitHeight: closeMark.implicitHeight
                enabled: card.hovered
                opacity: card.hovered ? 1 : 0
                visible: opacity > 0.01
                readonly property bool hot: card.pointerOver(shut)
                Behavior on opacity { NumberAnimation { duration: card.fade; easing.type: Easing.InOutQuad } }

                Text {
                  id: closeMark
                  anchors.centerIn: parent
                  textFormat: Text.PlainText
                  text: "✕"
                  color: shut.hot ? card.textColor : card.dimColor
                  font.pixelSize: Math.round(UiStyle.fontSmall * 1.3)
                }

                MouseArea {
                  anchors.fill: parent
                  anchors.margins: -UiStyle.space(3)
                  cursorShape: Qt.PointingHandCursor
                  onClicked: card.dismissed()
                }
              }
            }
          }
        }

        FontMetrics {
          id: metrics
          font.family: Theme.fontFamily
          font.pixelSize: UiStyle.fontBody
        }

        // StyledText covers the tags NotificationMarkup lets through, keeps links
        // clickable, and can still end a long body in an ellipsis.
        Text {
          id: bodyBox
          width: parent.width
          // The closed height, read only by the icon so it does not move.
          readonly property real restHeight: Math.ceil(Math.max(1, metrics.height) * Math.min(2, lineCount))
          visible: card.hasBody
          opacity: card.contentOpacity
          textFormat: Text.StyledText
          text: card.redacted ? "[redacted]" : String(card.row.bodyRich || "")
          color: card.bodyColor
          linkColor: Theme.accent
          font.family: Theme.fontFamily
          font.pixelSize: UiStyle.fontBody
          wrapMode: Text.Wrap
          maximumLineCount: card.bodyLines
          elide: Text.ElideRight
          // Second gate: NotificationMarkup already drops anchors it will not vouch for.
          onLinkActivated: function(url) {
            card.linkOpened()
            Notifier.openLink(url)
          }
        }
      }
    }

    // The buttons, as a bar along the card's bottom edge: a hairline above, equal
    // segments split by hairlines, three to a line. In an open deck only the card
    // under the pointer (or the keyboard's) has them; otherwise each deck's front card.
    Item {
      id: deedArea
      anchors.left: parent.left
      anchors.right: parent.right
      anchors.bottom: parent.bottom
      anchors.leftMargin: card.borderWidth
      anchors.rightMargin: card.borderWidth
      anchors.bottomMargin: card.borderWidth

      readonly property bool shown: card.allDeeds.length > 0 && (card.expanded ? card.hovered : card.place.front)
      readonly property int columns: Math.max(1, Math.min(3, card.allDeeds.length))
      readonly property int rows: Math.ceil(card.allDeeds.length / columns)
      readonly property real rule: 1
      readonly property color ruleColor: Util.alpha(card.dimColor, 0.35)
      readonly property real segmentHeight: UiStyle.controlHeight
      readonly property real barHeight: rows * (rule + segmentHeight)
      readonly property real wanted: shown ? barHeight : 0
      height: Math.max(0, card.drawnHeight - card.fixedHeight)
      visible: height > 0
      clip: true

      Item {
        id: deedRow
        anchors.bottom: parent.bottom
        width: parent.width
        height: deedArea.barHeight
        opacity: deedArea.shown ? 1 : 0
        visible: opacity > 0.01
        Behavior on opacity { NumberAnimation { duration: card.fade; easing.type: Easing.InOutQuad } }

        Repeater {
          model: card.allDeeds

          NotificationDeedButton {
            required property var modelData
            required property int index
            readonly property int line: Math.floor(index / deedArea.columns)
            readonly property int slot: index % deedArea.columns
            readonly property int perLine: line < deedArea.rows - 1 ? deedArea.columns
                                           : card.allDeeds.length - line * deedArea.columns
            readonly property real start: Math.round(slot * deedRow.width / perLine)
            deed: modelData
            toast: card
            hint: card.selected && index < 9 ? String(index + 1) : ""
            rule: deedArea.rule
            ruleColor: deedArea.ruleColor
            leftRule: slot > 0
            width: Math.round((slot + 1) * deedRow.width / perLine) - start
            x: start
            y: line * (deedArea.rule + deedArea.segmentHeight)
            height: deedArea.rule + deedArea.segmentHeight
          }
        }
      }
    }

    // Under the content (z: -1) so buttons get their clicks first. Left click opens,
    // right or middle click dismisses.
    MouseArea {
      anchors.fill: parent
      z: -1
      // Not hoverEnabled: a card taking hover would starve the deck's region.
      hoverEnabled: false
      acceptedButtons: Qt.LeftButton | Qt.MiddleButton | Qt.RightButton
      cursorShape: Qt.PointingHandCursor
      onClicked: function(mouse) {
        if (mouse.button === Qt.LeftButton) card.activated()
        else card.dismissed()
      }
    }
  }
}
