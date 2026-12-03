pragma ComponentBehavior: Bound

import QtQuick
import Quickshell
import Quickshell.Wayland
import qs.Services
import qs.Ui

// The notification deck: one layer surface per output, mapped only on the deck's
// output (Notifier.targetDisplayName) while it has cards. The engine, the rules and the
// `notifications` IPC target live in Services/Notifier.qml; this file draws the cards
// (NotificationToast.qml) and turns the pointer into deck hover: hovering a deck fans
// it out, and new cards wait while you read. In keyboard mode the surface takes the
// keyboard and hands keys to Notifier.keyboardPressed.
Scope {
  id: root

  Variants {
    model: Quickshell.screens

    PanelWindow {
      id: surface

      required property var modelData
      screen: modelData

      readonly property string outputName: String(modelData.name)
      readonly property bool showingNotifications: Notifier.showsOn(outputName)
      readonly property var deckMargins: Notifier.marginsFor(outputName)
      readonly property int maxCardWidth: Math.min(Notifier.maxNotificationWidth,
          Math.max(Notifier.notificationWidth, Math.round(modelData.width * 0.6)))
      readonly property bool takesKeyboard: Notifier.keyboardMode && showingNotifications

      // A surface that just gained the keyboard does not hand its first key to an
      // item on its own, so the key catcher takes focus explicitly.
      onTakesKeyboardChanged: if (takesKeyboard) Qt.callLater(function() {
        if (surface.takesKeyboard) keyCatcher.forceActiveFocus()
      })

      visible: showingNotifications && Notifier.toastModel.count > 0
      color: "transparent"

      WlrLayershell.namespace: "mercury-notifications"
      WlrLayershell.layer: WlrLayer.Overlay
      WlrLayershell.keyboardFocus: takesKeyboard ? WlrKeyboardFocus.Exclusive : WlrKeyboardFocus.None
      exclusionMode: ExclusionMode.Ignore

      // Constant width and full height, so the buffer is allocated once.
      anchors.top: true
      anchors.bottom: true
      anchors.right: true
      implicitWidth: clipper.width + UiStyle.space(10)

      // Only the deck takes the pointer; the rest is see-through to the desktop.
      mask: Region { item: surface.showingNotifications ? deck : null }

      Item {
        id: keyCatcher
        anchors.fill: parent
        focus: surface.takesKeyboard
        Keys.onPressed: function(event) {
          event.accepted = Notifier.keyboardPressed(event.key, event.text)
        }
      }

      Item {
        id: clipper
        visible: surface.showingNotifications
        anchors.right: parent.right
        anchors.top: parent.top
        anchors.topMargin: surface.deckMargins.top
        // Room for the arrival's scale animation, and the gap from the edge.
        readonly property int motionInset: UiStyle.gapSm
        width: surface.maxCardWidth + motionInset + surface.deckMargins.right
        height: deck.y + deck.height + motionInset
        clip: true

        Item {
          id: deck
          anchors.right: parent.right
          anchors.rightMargin: surface.deckMargins.right
          width: Notifier.layout.width
          height: Notifier.deckHeight

          // One hover region over the whole deck, so crossing between cards does not
          // flicker it shut. It takes no buttons; clicks reach the cards.
          MouseArea {
            id: hoverArea
            z: 5000
            anchors.fill: parent
            anchors.margins: -UiStyle.space(4)
            hoverEnabled: true
            acceptedButtons: Qt.NoButton
            propagateComposedEvents: true
            cursorShape: containsMouse && !Notifier.keyboardMode && Notifier.hoverKey !== "" ? Qt.PointingHandCursor : Qt.ArrowCursor

            // The cards cannot see hover under this region, so they are told.
            function hoverAt(x, y) {
              Notifier.hoverX = x
              Notifier.hoverY = y
              var places = Notifier.placements
              var found = ""
              for (let key in places) {
                let pl = places[key]
                if (pl.hidden || pl.leaving) continue
                let h = pl.height || Notifier.defaultCardHeight
                let w = pl.width || Notifier.notificationWidth
                let left = deck.width - w
                if (x >= left && x <= deck.width && y >= pl.y && y <= pl.y + h) {
                  found = key
                  break
                }
              }
              Notifier.hoverKey = found
            }

            // Cards move under a still pointer after a dismissal: hit-test again once
            // settled, or a second click would land on a stale card.
            Connections {
              target: Notifier
              function onSettled() {
                Qt.callLater(function() {
                  if (hoverArea.containsMouse) hoverArea.hoverAt(hoverArea.mouseX, hoverArea.mouseY)
                })
              }
            }

            onContainsMouseChanged: {
              Notifier.pointerIn = containsMouse
              if (containsMouse) {
                Notifier.pointerEntered(undefined)
                hoverAt(mouseX, mouseY)
              } else {
                Notifier.hoverKey = ""
                Notifier.pointerLeft()
              }
            }

            onPositionChanged: function(mouse) {
              hoverAt(mouse.x, mouse.y)
              // Which deck you are over decides which opens.
              var decks = Notifier.layout.decks
              for (let i = 0; i < decks.length; i++) {
                let first = decks[i].rows[0]
                let place = Notifier.layout.placements[first.key]
                if (!place) continue
                let top = place.y
                let bottom = top + (Notifier.heights[first.key] || Notifier.defaultCardHeight)
                let left = deck.width - (place.width || Notifier.notificationWidth)
                let slack = UiStyle.space(6)
                if (mouse.x >= left - slack && mouse.y >= top - slack && mouse.y <= bottom + slack) {
                  // Opening another deck would hide the keyboard's card.
                  if (Notifier.keyboardMode && decks[i].key !== Notifier.openDeck) Notifier.stopKeyboard()
                  Notifier.pointerEntered(decks[i].key)
                  return
                }
              }
            }
          }

          Repeater {
            model: Notifier.toastModel

            NotificationToast {
              id: toastCard

              required property var model
              readonly property string key: String(model.key)

              row: model
              scene: Notifier
              x: deck.width - width
              baseWidth: Notifier.notificationWidth
              maxWidth: surface.maxCardWidth
              place: Notifier.placements[key] || ({ y: 0, scale: 1, opacity: 0, z: 1, front: false, hidden: true })
              hovered: Notifier.keyboardMode ? Notifier.keyboardKey === key : Notifier.hoverKey === key
              selected: Notifier.keyboardMode && Notifier.keyboardKey === key
              actions: Notifier.actionsOf(key, Notifier.refsRevision)
              hoverX: Notifier.hoverX
              hoverY: Notifier.hoverY
              now: Notifier.nowTick
              expanded: Notifier.expanded && Notifier.openDeck === Notifier.groupKeyFor(model)
              // Hover opens the body only when there is nothing else to open.
              sole: Notifier.toastModel.count === 1
              // Hovering (an open deck) pauses every timer.
              paused: Notifier.expanded

              drawnWidth: Notifier.at(key, "width") || targetWidth
              drawnHeight: Notifier.at(key, "height")
              // A hidden output's measurements must not overwrite the visible deck's.
              onTargetWidthChanged: if (surface.showingNotifications) Notifier.noteSize(key, targetWidth, targetHeight)
              onTargetHeightChanged: if (surface.showingNotifications) Notifier.noteSize(key, targetWidth, targetHeight)
              Component.onCompleted: if (surface.showingNotifications) Notifier.noteSize(key, targetWidth, targetHeight)

              // Report this output's clamped size again when the deck moves here.
              Connections {
                target: surface
                function onShowingNotificationsChanged() {
                  if (surface.showingNotifications)
                    Notifier.noteSize(toastCard.key, toastCard.targetWidth, toastCard.targetHeight)
                }
              }

              // A click is the mouse taking over: it ends keyboard mode.
              onActionInvoked: function(identifier) {
                Notifier.stopKeyboard()
                Notifier.invokeAction(key, identifier)
              }
              onExecInvoked: function(index) {
                Notifier.stopKeyboard()
                Notifier.runExecAction(key, index)
              }
              onCodeCopied: function(code) {
                Notifier.stopKeyboard()
                Notifier.copyCode(code, key)
              }
              onLinkOpened: Notifier.stopKeyboard()
              onExpired: Notifier.closeToast(key, "expired")
              onActivated: {
                Notifier.stopKeyboard()
                Notifier.activate(key)
              }
              onDismissed: {
                Notifier.stopKeyboard()
                Notifier.closeToast(key, "dismissed")
              }
            }
          }
        }
      }
    }
  }

  // The history view: one per session, on the focused monitor while it is open.
  NotificationHistory {}
}
