pragma Singleton

import QtQuick
import Quickshell
import Quickshell.Io
import Quickshell.Services.Notifications
import qs.Commons
import qs.Services

import "NotificationStore.js" as Store
import "NotificationSecurity.js" as Security
import "NotificationLayout.js" as Layout
import "NotificationMarkup.js" as Markup
import "NotificationDelivery.js" as Delivery
import "NotificationIcons.js" as Icons

// The notification daemon. Quickshell's NotificationServer owns
// org.freedesktop.Notifications; this singleton keeps the cards on screen (`toastModel`),
// grouped into decks per app or site, the deck's layout and its one animation clock,
// keyboard mode, Do Not Disturb, and the persisted live/history JSON under
// ~/.local/state/mercury/notifications/. Overlays/Notifications.qml draws it.
// Ported from omarchy/shell/plugins/notifications/Service.qml (Omapager, MIT).
//
// Public API: dnd, setDnd(bool), toggleDnd(), count (cards on screen), history (newest
// first), historyCount, clear(), activate(key), invokeAction(key, id), dismiss(key),
// dismissAll(), replayHistory(), startKeyboard(), stopKeyboard(), openLink(url).
// IPC target `notifications`: see the IpcHandler at the bottom.
Singleton {
  id: service

  // ------------------------------------------------------------- sizes
  function space(px) {
    return Math.max(1, Math.round(px * Theme.fontSize / 13))
  }
  function duration(ms) {
    return Config.get("ui.reduceMotion", false) === true ? 0 : ms
  }

  readonly property int gap: space(6)
  readonly property int edgeGap: space(8)
  readonly property int notificationWidth: space(380)
  readonly property int maxNotificationWidth: space(560)
  readonly property int defaultCardHeight: space(58)

  // ------------------------------------------------------------- displays
  //
  // A new deck lands on the focused output and stays there until it empties.
  property string deckDisplayName: ""
  readonly property var displayNames: Quickshell.screens.map(function(screen) { return String(screen.name) })
  readonly property string focusedDisplayName: {
    var name = Niri.focusedOutput
    return displayNames.indexOf(name) >= 0 ? name : (displayNames[0] || "")
  }
  readonly property string targetDisplayName: displayNames.indexOf(deckDisplayName) >= 0 ? deckDisplayName : focusedDisplayName
  onDisplayNamesChanged: {
    if (deckDisplayName && displayNames.indexOf(deckDisplayName) < 0) deckDisplayName = focusedDisplayName
  }
  function pinDeckDisplay() {
    if (toasts.count === 0) deckDisplayName = focusedDisplayName
  }
  function showsOn(name) {
    return name === targetDisplayName
  }

  // The deck hangs from the top-right corner, clearing the bar on the top or right
  // edge while it is shown.
  readonly property string barPosition: String(Config.get("bar.position", "top"))
  readonly property bool barVertical: barPosition === "left" || barPosition === "right"
  readonly property int barThickness: {
    if (Toggles.isOn("bar-off")) return 0
    var h = Number(Config.get("bar.height", Theme.barHeight)) || Theme.barHeight
    if (!barVertical) return h
    return Number(Config.get("bar.verticalWidth", h + 4)) || (h + 4)
  }
  function marginsFor(screenName) {
    return Delivery.deckMargins(barPosition, barThickness, edgeGap)
  }

  // ------------------------------------------------------------- quiet
  property bool doNotDisturb: false
  readonly property bool dnd: doNotDisturb

  function setDnd(value) {
    var on = !!value
    if (on === doNotDisturb) return
    doNotDisturb = on
    saveSoon("quiet")
  }
  function toggleDnd() {
    setDnd(!doNotDisturb)
  }

  // ---------------------------------------------------- fullscreen windows
  //
  // niri's IPC (26.04) has no fullscreen flag, so a notification that would be held
  // back asks niri for the focused window and compares its size with its output's
  // (NotificationDelivery.fillsOutput). Off with notifications.quietFullscreen: false.
  readonly property bool quietFullscreen: Config.get("notifications.quietFullscreen", true) !== false
  property bool fullscreenNow: false
  property string fullscreenOutput: ""

  function fullscreenOn(name) {
    return quietFullscreen && fullscreenNow && name !== "" && fullscreenOutput === name
  }

  function probeFullscreen(done) {
    Niri.request(["focused-window"], function(win) {
      var output = ""
      if (win && win.workspace_id !== undefined) {
        for (let i = 0; i < Niri.workspaces.length; i++)
          if (Niri.workspaces[i].id === win.workspace_id) output = Niri.workspaces[i].output
      }
      service.fullscreenOutput = output
      service.fullscreenNow = output !== "" && Delivery.fillsOutput(win, Niri.outputs[output])
      if (done) done()
    })
  }

  // A fullscreen window can only be on screen while one is focused.
  Connections {
    target: Niri
    function onFocusedWindowChanged() {
      if (!Niri.focusedWindow) service.fullscreenNow = false
    }
  }

  // ------------------------------------------------------------- lifetime
  readonly property int lowDuration: 5000
  readonly property int normalDuration: 8000
  readonly property int maxDuration: 30000

  // Critical waits for you. Everything else gets at least its urgency's minimum,
  // stretched up to 30 s when the sender asks for longer.
  function durationFor(urgency, requested) {
    if (urgency === NotificationUrgency.Critical) return 0
    var base = urgency === NotificationUrgency.Low ? lowDuration : normalDuration
    return Math.min(maxDuration, Math.max(base, requested > 0 ? requested : 0))
  }

  // ------------------------------------------------------------- state
  //
  // Live Notification objects stay in a JS map, never the model: a QObject in a
  // ListModel role dangles once the server destroys it.
  property var refs: ({})
  property int refsRevision: 0
  property int keySeed: 0

  readonly property ListModel toastModel: ListModel {
    id: toasts
    onCountChanged: {
      if (count === 0) service.deckDisplayName = ""
      if (service.keyboardMode) Qt.callLater(function() { service.keepSelection(0) })
    }
  }

  // Cards on screen, not counting any on their way out.
  readonly property int count: {
    var _ = layoutRevision
    var n = 0
    for (let i = 0; i < toasts.count; i++) if (!leaving[toasts.get(i).key]) n++
    return n
  }

  // ------------------------------------------------------ live capacity
  //
  // One reservation per row across held, waiting and visible states. Callbacks
  // compare reservation identity, so a closed row cannot come back on key reuse.
  readonly property int maxLiveNotifications: 100
  property var liveKeys: Object.create(null)

  function liveCount() { return Object.keys(liveKeys).length }

  function reserveLive(key) {
    if (!key) return false
    if (liveKeys[key]) return true
    if (liveCount() >= maxLiveNotifications) return false
    liveKeys[key] = { originalId: 0, row: null, scheduled: false, held: false }
    return true
  }

  function releaseLive(key) {
    if (!liveKeys[key]) return
    delete liveKeys[key]
    held = held.filter(function(heldKey) { return heldKey !== key })
  }

  // One clock for every card's relative time. It stops with no cards on screen and
  // catches up as soon as one shows.
  property double nowTick: Date.now()
  Timer {
    interval: 20000
    repeat: true
    triggeredOnStart: true
    running: toasts.count > 0
    onTriggered: service.nowTick = Date.now()
  }

  // ------------------------------------------------------------- the deck
  //
  // Expansion follows the pointer, with a grace period for crossing gaps.
  property bool pointerIn: false
  property bool expanded: false
  property string openDeck: ""
  property string hoverKey: ""     // the card under the pointer, when open
  property real hoverX: -1         // where it is, in the deck's coordinates
  property real hoverY: -1

  property var heights: ({})       // key -> measured card height
  property var widths: ({})        // key -> measured card width
  property int layoutRevision: 0
  // Cards that arrived since the deck last opened or closed: once still, they
  // settle into their measured height at once instead of growing.
  property var fresh: ({})
  onExpandedChanged: fresh = ({})
  property string arriving: ""

  Timer {
    id: collapseGrace
    interval: 120
    onTriggered: {
      // The keyboard holds the deck open while the pointer passes through.
      if (service.keyboardMode) return
      service.commit(function() { service.expanded = false; service.openDeck = "" })
      service.releaseHeld()
    }
  }

  // New cards wait while the deck is held open, so nothing moves mid-read.
  property var held: []

  function holding() { return (pointerIn || keyboardMode) && expanded }

  function releaseHeld() {
    if (!held.length) return
    var queue = held
    held = []
    for (let i = 0; i < queue.length; i++) {
      let pending = liveKeys[queue[i]]
      if (!pending || !pending.row) continue
      pending.held = false
      service.showRow(pending.row)
    }
  }

  // Nothing waits forever: a pointer parked over the deck must not silence the machine.
  Timer {
    interval: 30000
    running: service.held.length > 0
    onTriggered: service.releaseHeld()
  }

  function pointerEntered(deckKey) {
    collapseGrace.stop()
    if (expanded && (deckKey === undefined || openDeck === deckKey)) return
    commit(function() {
      service.expanded = true
      if (deckKey !== undefined) service.openDeck = deckKey
    })
  }
  function pointerLeft() { collapseGrace.restart() }

  // ------------------------------------------------------------- keyboard
  //
  // Notifications never take the keyboard on their own. The `keyboard` IPC call
  // starts this: the newest card is selected and its deck opened; j/k or arrows move,
  // number keys press a button, Enter clicks the card, Delete dismisses it, and
  // Escape, any choice, or ten idle seconds give the keyboard back.
  property bool keyboardMode: false
  property string keyboardKey: ""
  // Cards that fit only until selection showed their buttons, skipped for the rest
  // of this session so Down does not keep landing on them.
  property var keyboardRejected: ({})

  Timer { id: keyboardIdle; interval: 10000; onTriggered: service.stopKeyboard() }

  // Cards in the order they stand: deck by deck, front to back.
  function keyboardOrder() {
    var out = [], decks = layout.decks
    for (let i = 0; i < decks.length; i++)
      for (let j = 0; j < decks[i].rows.length; j++) out.push(String(decks[i].rows[j].key))
    return out
  }

  function selectCard(key) {
    var at = rowIndexFor(key)
    if (at < 0) return false
    keyboardKey = key
    hoverKey = key
    pointerEntered(Layout.groupKeyFor(toasts.get(at)))
    return true
  }

  function startKeyboard(key) {
    var order = keyboardOrder()
    if (!order.length) return false
    keyboardMode = true
    keyboardRejected = ({})
    selectCard(order.indexOf(key) >= 0 ? key : order[0])
    keyboardIdle.restart()
    return true
  }

  function stopKeyboard() {
    if (!keyboardMode) return
    keyboardIdle.stop()
    keyboardMode = false
    keyboardKey = ""
    // With the pointer over the deck, hover stays where the pointer put it.
    if (!pointerIn) {
      hoverKey = ""
      collapseGrace.restart()
    }
  }

  // The selected card went away: select the one that took its place, or the nearest
  // one above it, or stop.
  function keepSelection(fromIndex) {
    if (!keyboardMode || rowIndexFor(keyboardKey) >= 0 && !leaving[keyboardKey]) return
    var order = keyboardOrder()
    for (let i = Math.min(Math.max(0, fromIndex), order.length - 1); i >= 0; i--) {
      if (!keyboardRejected[order[i]] && reachable(order[i])) { selectCard(order[i]); return }
    }
    stopKeyboard()
  }

  // The deck does not scroll, so a card that would open below the screen's bottom is
  // out of reach, for the keyboard as for the pointer.
  function reachable(key) {
    var at = rowIndexFor(key)
    if (at < 0) return false
    var place = layoutWith(true, Layout.groupKeyFor(toasts.get(at))).placements[key]
    if (!place || place.hidden) return false
    var screen = Niri.screenNamed(targetDisplayName)
    if (!screen) return true
    var room = screen.height - marginsFor(targetDisplayName).top - gap
    return place.y + (place.height || defaultCardHeight) <= room
  }

  function moveSelection(step) {
    var order = keyboardOrder()
    for (let next = order.indexOf(keyboardKey) + step; next >= 0 && next < order.length; next += step) {
      if (!keyboardRejected[order[next]] && reachable(order[next])) { selectCard(order[next]); return }
    }
  }

  // Selecting a card shows its buttons and can open its body, so it grows after
  // reachable() said yes. Step back if it no longer fits.
  function keepSelectionInReach() {
    if (!keyboardMode || reachable(keyboardKey)) return
    keyboardRejected[keyboardKey] = true
    var order = keyboardOrder()
    for (let i = order.indexOf(keyboardKey) - 1; i >= 0; i--) {
      if (!keyboardRejected[order[i]] && reachable(order[i])) { selectCard(order[i]); return }
    }
  }

  // The card's buttons in NotificationDelivery.deeds order, which the card draws
  // and numbers in the same order.
  function deedsFor(key) {
    var at = rowIndexFor(key)
    return at < 0 ? [] : Delivery.deeds(toasts.get(at), actionsOf(key, refsRevision))
  }

  function runDeed(key, index) {
    var deed = deedsFor(key)[index]
    if (!deed) return false
    if (deed.kind === "code") copyCode(deed.value, key)
    else if (deed.kind === "exec") runExecAction(key, Number(deed.value))
    else invokeAction(key, String(deed.value))
    return true
  }

  // True when the key was ours.
  function keyboardPressed(key, text) {
    if (!keyboardMode) return false
    keyboardIdle.restart()
    var selected = keyboardKey
    if (key === Qt.Key_Escape) {
      stopKeyboard()
    } else if (key === Qt.Key_Down || key === Qt.Key_J || key === Qt.Key_Tab) {
      moveSelection(1)
    } else if (key === Qt.Key_Up || key === Qt.Key_K || key === Qt.Key_Backtab) {
      moveSelection(-1)
    } else if (key === Qt.Key_Return || key === Qt.Key_Enter || key === Qt.Key_Space) {
      stopKeyboard()
      activate(selected)
    } else if (key === Qt.Key_Delete || key === Qt.Key_Backspace || key === Qt.Key_D || key === Qt.Key_X) {
      let at = keyboardOrder().indexOf(selected)
      closeToast(selected, "dismissed", true)
      keepSelection(at)
    } else if (/^[1-9]$/.test(text)) {
      if (Number(text) <= deedsFor(selected).length) {
        stopKeyboard()
        runDeed(selected, Number(text) - 1)
      }
    } else {
      return false
    }
    return true
  }

  // Fed target sizes, never mid-animation ones, so layout moves on events.
  function noteSize(key, w, h) {
    var dw = Math.abs((widths[key] || 0) - w) >= 0.5
    var dh = Math.abs((heights[key] || 0) - h) >= 0.5
    if (!dw && !dh) return
    // Measured while it is being inserted: the arrival's own move follows.
    if (key === arriving) {
      if (dw) widths[key] = w
      if (dh) heights[key] = h
      return
    }
    if (fresh[key] && !expanded && !sceneRun.running) {
      if (dw) widths[key] = w
      if (dh) heights[key] = h
      land()
    } else {
      commit(function() {
        if (dw) service.widths[key] = w
        if (dh) service.heights[key] = h
      })
    }
    if (dh && key === keyboardKey) keepSelectionInReach()
  }

  // ------------------------------------------------------- the scene clock
  //
  // One clock for the whole deck: each card interpolates from `was` to its
  // placement by t. A Behavior per card would restart on every retarget. Whatever
  // leaves goes quicker than it came.
  readonly property int arriveDuration: 250
  readonly property int leaveDuration: 200
  property int sceneDuration: arriveDuration
  // How far a card drops in from, and rises by on its way out.
  readonly property real travel: space(24)

  property real t: 1                 // 0..1, eased, shared by every card
  property var was: ({})             // where each card was when the target moved
  property real deckWas: 0
  // Set while a change lands without the clock, so the cards' text jumps too.
  property bool jumping: false

  NumberAnimation {
    id: sceneRun
    target: service
    property: "t"
    from: 0
    to: 1
    duration: Math.max(1, service.duration(service.sceneDuration))
    easing.type: Easing.OutCubic
    onFinished: {
      service.finishLeaving()
      service.settled()
    }
  }

  function at(key, what) {
    var target = placements[key]
    if (!target) return 0
    var to = target[what]
    if (t >= 1) return to
    var from = was[key]
    if (!from || from[what] === undefined) return to
    return from[what] + (to - from[what]) * t
  }

  readonly property real deckHeight: t >= 1 ? layout.height : deckWas + (layout.height - deckWas) * t

  // Taken before a change: afterwards the layout already points at the new target.
  function snapshot() {
    var snap = {}
    for (let key in placements)
      snap[key] = { y: at(key, "y"), scale: at(key, "scale"), opacity: at(key, "opacity"),
                    height: at(key, "height"), width: at(key, "width") }
    return snap
  }

  // Snapshot, change, then one move for everything from the same instant.
  function commit(change) {
    var snap = snapshot(), deckNow = deckHeight
    change()
    retarget(snap, deckNow, expanded ? arriveDuration : leaveDuration)
  }

  function retarget(snap, deckNow, ms) {
    if (!snap) { snap = snapshot(); deckNow = deckHeight }
    deckWas = deckNow
    was = snap
    sceneDuration = ms || arriveDuration
    layoutRevision += 1
    t = 0
    sceneRun.restart()
  }

  // Keyboard dismissals skip the clock: everything jumps to its place.
  function land() {
    sceneRun.stop()
    jumping = true
    layoutRevision += 1
    t = 1
    jumping = false
    Qt.callLater(landed)
  }

  // Cards come to rest when the clock finishes or a jump has been drawn.
  signal settled()
  function landed() { if (t >= 1) settled() }

  readonly property var layout: { var _ = layoutRevision; return layoutWith(expanded, openDeck) }

  function layoutWith(isExpanded, deckKey) {
    var rows = []
    for (let i = 0; i < toasts.count; i++) {
      let row = toasts.get(i)
      if (!leaving[row.key]) rows.push(row)   // a card on its way out takes no space
    }
    return Layout.compute(rows, {
      expanded: isExpanded,
      openDeck: deckKey,
      gap: gap,
      deckGap: space(11),
      heightOf: function(key) { return service.heights[key] || service.defaultCardHeight },
      widthOf: function(key) { return (service.widths && service.widths[key]) || service.notificationWidth }
    })
  }

  // A leaving card takes no room in the layout but keeps a placement of its own,
  // rising out of where it was while the others close over it.
  property var departures: ({})
  readonly property var placements: {
    var out = {}
    var base = layout.placements
    for (let k in base) out[k] = base[k]
    for (let key in leaving) if (departures[key]) out[key] = departures[key]
    return out
  }

  // Our own identity: the sender's id is reused by replaces_id.
  function nextKey() {
    var key
    do {
      keySeed += 1
      key = "n" + Date.now().toString(36) + keySeed.toString(36)
    } while (liveKeys[key])
    return key
  }

  function rowIndexFor(key) {
    for (let i = 0; i < toasts.count; i++)
      if (toasts.get(i).key === key) return i
    return -1
  }

  // id 0 means "a new notification", not "replace the one with id 0".
  function keyForOriginal(id) {
    if (!id) return ""
    for (let key in liveKeys)
      if (liveKeys[key].originalId === id && refs[key]) return key
    return ""
  }

  // The card a new notification repeats word for word (Store.isDuplicate), shown or
  // still waiting, offering the same buttons. One on its way out is left to go.
  function keyForDuplicate(row, notification) {
    var buttons = JSON.stringify(senderActions(notification))
    for (let key in liveKeys) {
      if (leaving[key]) continue
      let at = rowIndexFor(key)
      let shown = liveKeys[key].row || (at >= 0 ? toasts.get(at) : null)
      if (Store.isDuplicate(row, shown) && JSON.stringify(actionsOf(key)) === buttons) return key
    }
    return ""
  }

  // ------------------------------------------------------------- arrival
  //
  // A notification that fullscreen quieting could hold back waits for niri's answer
  // about the focused window first (one short request).
  function receive(notification) {
    var mayQuiet = quietFullscreen && !doNotDisturb && Niri.focusedWindow !== null
    if (!mayQuiet) {
      handleNotification(notification)
      return
    }
    var gone = false
    notification.tracked = true
    notification.closed.connect(function() { gone = true })
    probeFullscreen(function() {
      if (gone) return
      try { service.handleNotification(notification) } catch (e) {}
    })
  }

  function handleNotification(notification) {
    // Replacements reuse the same slot, including before their first insertion.
    var known = keyForOriginal(notification.id)
    var row = Store.snapshot(notification, known, NotificationUrgency, trustToken)
    // So does an identical copy under a new id: it takes over the card it repeats.
    var key = known || keyForDuplicate(row, notification) || nextKey()
    row.key = key
    // An anonymous sender's toast is grouped by its own key, known only now.
    row.groupKey = Markup.regroup(row)

    if (!reserveLive(key)) {
      notification.tracked = false
      return
    }
    liveKeys[key].originalId = notification.id || 0
    // Otherwise the object is destroyed when this handler returns.
    notification.tracked = true

    row.duration = row.sticky ? 0 : durationFor(notification.urgency, row.expireTimeout)

    var previous = refs[key]
    refs[key] = notification
    refsRevision += 1
    if (previous !== notification) watchNotification(notification, key)
    if (previous && previous !== notification) {
      try { previous.tracked = false } catch (e) {}
    }

    // Quiet (Do Not Disturb, or a fullscreen window on the deck's output) still
    // records it, unless ephemeral, straight to history.
    var muted = Delivery.quietReason(row, doNotDisturb, fullscreenOn(targetDisplayName))
    if (muted) {
      if (!Delivery.isEphemeral(row)) {
        storeRecord(row, muted)
        // Drop any earlier live row so closing a superseded card cannot overwrite
        // this newer update in history.
        storeDrop(key)
      }
      release(key)
      // A replacement for a card on screen leaves that card as it was; one still
      // waiting to be shown is gone, and so is its saved row.
      if (rowIndexFor(key) < 0) {
        releaseLive(key)
        storeDrop(key)
      } else {
        liveKeys[key].row = null
      }
      return
    }

    storePut(row)

    // Only a new card waits while the deck is held; an update changes a card in place.
    if (holding() && rowIndexFor(key) < 0) {
      let pending = liveKeys[key]
      pending.row = row
      if (!pending.held) {
        pending.held = true
        held = held.concat([key])
      }
      return
    }

    showRow(row)
  }

  function watchNotification(notification, key) {
    var reservation = liveKeys[key]
    notification.closed.connect(function() {
      if (service.refs[key] !== notification) return
      delete service.refs[key]
      service.refsRevision += 1
      // A card on screen outlives its sender; a waiting row must not appear after
      // the sender withdrew it.
      if (service.rowIndexFor(key) < 0) service.finishClose(key, "closed")
    })
    // A replaces_id update mutates this object and emits its property signals:
    // snapshot once after the whole update rather than once per field.
    var queued = false
    var refresh = function() {
      if (!queued) return
      queued = false
      if (reservation.refresh === refresh) reservation.refresh = null
      if (service.liveKeys[key] !== reservation || service.refs[key] !== notification) return
      service.handleNotification(notification)
    }
    var schedule = function() {
      if (queued || service.liveKeys[key] !== reservation || service.refs[key] !== notification) return
      queued = true
      reservation.refresh = refresh
      Qt.callLater(refresh)
    }
    var signals = [notification.summaryChanged, notification.bodyChanged,
                   notification.appNameChanged, notification.appIconChanged,
                   notification.imageChanged, notification.urgencyChanged,
                   notification.expireTimeoutChanged, notification.hintsChanged,
                   notification.actionsChanged]
    for (let i = 0; i < signals.length; i++) signals[i].connect(schedule)
  }

  // Qt.callLater: changing the model while a Repeater is building a delegate crashes.
  function showRow(row) {
    var key = String(row.key || "")
    if (!reserveLive(key)) return
    var pending = liveKeys[key]
    pending.row = row
    pending.originalId = row.originalId || 0
    if (pending.held) {
      pending.held = false
      held = held.filter(function(heldKey) { return heldKey !== key })
    }
    if (pending.scheduled) return
    pending.scheduled = true
    Qt.callLater(function() {
      if (service.liveKeys[key] !== pending) return
      // A replaces_id update queued before this insertion goes first, quiet
      // decision included.
      if (pending.refresh) pending.refresh()
      pending.scheduled = false
      if (service.liveKeys[key] !== pending || pending.held || !pending.row) return
      var next = pending.row
      pending.row = null
      var at = service.rowIndexFor(key)
      var snap = service.snapshot(), deckNow = service.deckHeight
      if (at >= 0) {
        // A sender replacing a card on its way out brings it back.
        if (service.leaving[key]) service.unmarkLeaving(key)
        Store.applyTo(toasts, at, next)
        service.retarget(snap, deckNow)
      } else {
        service.pinDeckDisplay()
        service.fresh[key] = true
        service.arriving = key
        toasts.insert(0, next)
        service.arriving = ""
        // It drops in from just above where it lands, fading in on the way.
        let landing = service.layout.placements[key]
        snap[key] = { y: (landing ? landing.y : 0) - service.travel,
                      scale: landing ? landing.scale : 1, opacity: 0,
                      height: landing ? landing.height : 0,
                      width: landing ? landing.width : service.notificationWidth }
        service.retarget(snap, deckNow, service.arriveDuration)
      }
    })
  }

  // Let go of the sender's object. Untracking tells it the notification closed.
  function release(key, reason) {
    var ref = refs[key]
    if (!ref) return
    // Clear identity first: its close signal can run synchronously.
    delete refs[key]
    refsRevision += 1
    try {
      if (reason === "expired") ref.expire()
      else if (reason) ref.dismiss()
      else ref.tracked = false
    } catch (e) {}
  }

  // ------------------------------------------------------------- departure
  //
  // A leaving row loses its layout room at once but keeps its model slot until it
  // has risen out of sight. Dismissed from the keyboard, it vanishes at once.
  property var leaving: ({})

  function closeToast(key, reason, instant) { closeToasts([key], reason, instant) }

  function closeToasts(keys, reason, instant) {
    var next = {}, marked = false
    for (let k in leaving) next[k] = leaving[k]
    for (let i = 0; i < keys.length; i++) {
      let key = keys[i]
      if (next[key]) continue
      if (rowIndexFor(key) < 0) {
        finishClose(key, reason || "dismissed")
        continue
      }
      next[key] = reason || "dismissed"
      marked = true
    }
    if (!marked) return
    if (instant) {
      jumping = true
      leaving = next
      jumping = false
      land()
      Qt.callLater(finishLeaving)
      return
    }
    var snap = snapshot(), deckNow = deckHeight
    var staying = 0
    for (let r = 0; r < toasts.count; r++) if (!next[toasts.get(r).key]) staying++
    var gone = {}
    for (let d in departures) gone[d] = departures[d]
    for (let j = 0; j < keys.length; j++) {
      let from = snap[keys[j]], place = placements[keys[j]]
      if (!next[keys[j]] || gone[keys[j]] || !from) continue
      gone[keys[j]] = { y: from.y - travel, scale: from.scale, opacity: 0,
                        height: from.height, width: from.width,
                        z: 0, front: staying === 0, hidden: place ? place.hidden === true : true,
                        leaving: true, until: Date.now() + duration(leaveDuration) }
    }
    departures = gone
    leaving = next
    retarget(snap, deckNow, leaveDuration)
    if (!departureDeadline.running) departureDeadline.start()
  }

  // A departure ends on its own clock: arrivals restart the scene's.
  Timer {
    id: departureDeadline
    interval: Math.max(1, service.duration(service.leaveDuration))
    onTriggered: service.finishDeparted(Date.now())
  }

  function finishDeparted(now) {
    var keys = Object.keys(departures), waiting = false
    for (let i = 0; i < keys.length; i++) {
      if (departures[keys[i]].until <= now) finishClose(keys[i], leaving[keys[i]])
      else waiting = true
    }
    if (waiting) departureDeadline.restart()
  }

  function finishLeaving() {
    var keys = Object.keys(leaving)
    for (let i = 0; i < keys.length; i++) finishClose(keys[i], leaving[keys[i]])
  }

  function unmarkLeaving(key) {
    var rest = {}, stay = {}
    for (let k in leaving) if (k !== key) rest[k] = leaving[k]
    for (let g in departures) if (g !== key) stay[g] = departures[g]
    leaving = rest
    departures = stay
  }

  function finishClose(key, reason) {
    unmarkLeaving(key)
    var at = rowIndexFor(key)
    if (!liveKeys[key]) return
    releaseLive(key)
    release(key, reason)
    if (at >= 0) toasts.remove(at)
    delete heights[key]
    delete widths[key]
    delete fresh[key]
    // A placeholder (the empty-history notice) was never recorded.
    if (key.indexOf("placeholder") !== 0) storeClose(key, reason)
    layoutRevision += 1
  }

  // Over a snapshot of the keys: closeToast marks a row leaving rather than removing it.
  function clearAll(reason, instant) {
    var keys = Object.keys(liveKeys)
    closeToasts(keys, reason, instant)
    return keys.length
  }

  // The newest card still on screen, past any on their way out.
  function newestLive() {
    for (let i = 0; i < toasts.count; i++) {
      let key = String(toasts.get(i).key)
      if (!leaving[key]) return key
    }
    return ""
  }

  function dismissNewest(instant) {
    var key = newestLive()
    if (!key) return false
    closeToast(key, "dismissed", instant)
    return true
  }

  // The newest card, by what it offers, its click counting as one: with nothing it
  // is dismissed, with one thing that is done, with more it takes the keyboard.
  function actOnNewest() {
    var key = newestLive()
    if (!key) return false
    var deeds = deedsFor(key).length
    var click = clickable(key)
    if (deeds + (click ? 1 : 0) > 1) startKeyboard(key)
    else if (click) activate(key, true)
    else if (deeds) runDeed(key, 0)
    else closeToast(key, "dismissed", true)
    return true
  }

  // Whether a click does something of the card's own: the --exec command, the
  // sender's default action, the sender's window, or a site to go to.
  function clickable(key) {
    var at = rowIndexFor(key)
    if (at < 0) return false
    var row = toasts.get(at)
    if (Security.parseExecArgv(row.execArgv)) return true
    var ref = refs[key]
    var actions = (ref && ref.actions) || []
    for (let i = 0; i < Math.min(actions.length, Security.MAX_ACTIONS); i++)
      if (String(actions[i].identifier) === "default") return true
    return !!(windowForPid(row.senderPid) || Markup.hostname(row.source) || String(row.link || ""))
  }

  // What the sender said can be done. A restored row has no live sender.
  function actionsOf(key, revision) { return senderActions(refs[key]) }

  function senderActions(ref) {
    var out = []
    if (!ref || !ref.actions) return out
    for (let i = 0; i < Math.min(ref.actions.length, Security.MAX_ACTIONS); i++) {
      let a = ref.actions[i]
      let identifier = String(a.identifier || "")
      if (identifier.length > Security.MAX_ACTION_ID || !identifier) continue
      // The card click already runs the default action.
      if (identifier === "default") continue
      let label = Security.bounded(String(a.text || identifier), Security.MAX_ACTION_LABEL)
      if (/^settings$/i.test(label) || /^settings$/i.test(identifier)) continue
      out.push({ id: identifier, text: label })
    }
    return out
  }

  function invokeAction(key, identifier) {
    if (typeof identifier !== "string" || identifier.length > Security.MAX_ACTION_ID) return
    invokeSenderAction(key, identifier)
    closeToast(key, "activated")
  }

  // An --action button: its argv runs like the click command, detached.
  function runExecAction(key, index) {
    var at = rowIndexFor(key)
    var actions = Security.parseExecActions(at >= 0 ? toasts.get(at).execActions : "")
    if (!actions || index < 0 || index >= actions.length) return
    raiseUntil = 0
    Util.run(actions[index].argv)
    closeToast(key, "activated")
  }

  function invokeSenderAction(key, identifier) {
    var ref = refs[key]
    if (!ref || !ref.actions) return false
    for (let i = 0; i < Math.min(ref.actions.length, Security.MAX_ACTIONS); i++) {
      if (String(ref.actions[i].identifier) === identifier) {
        try { ref.actions[i].invoke() } catch (e) { return false }
        let at = rowIndexFor(key)
        let row = at >= 0 ? toasts.get(at) : {}
        raiseFor = { pid: Number(row.senderPid || 0), source: String(row.source || ""), app: String(row.app || "") }
        raiseUntil = Date.now() + 3000
        return true
      }
    }
    return false
  }

  // A sender answers an action by raising its window, which niri only marks urgent:
  // the click that asked for it landed here. That click is the consent, so a window
  // of the sender's going urgent right after an action is focused.
  property double raiseUntil: 0
  property var raiseFor: null

  Connections {
    target: Niri
    function onWindowsChanged() {
      if (Date.now() > service.raiseUntil || !service.raiseFor) return
      var own = service.windowsForSource(service.raiseFor.source).concat(service.windowsForSource(service.raiseFor.app))
      var pid = service.raiseFor.pid
      if (pid) own = own.concat(service.openWindows().filter(function(w) { return w.pid === pid }))
      for (let i = 0; i < own.length; i++) {
        if (!own[i].urgent) continue
        service.raiseUntil = 0
        service.focusWindow(own[i])
        return
      }
    }
  }

  // ------------------------------------------------------- source routing
  //
  // Which open window already shows the source: web apps carry their host in the
  // app id (exact); a browser tab only in its title (cautious).

  // Whole words only: "slack" must not match "slackline".
  function wordIn(text, word) {
    var at = text.indexOf(word)
    while (at >= 0) {
      let before = at === 0 ? "" : text.charAt(at - 1)
      let after = text.charAt(at + word.length)
      if (!/[a-z0-9]/.test(before) && !/[a-z0-9]/.test(after)) return true
      at = text.indexOf(word, at + 1)
    }
    return false
  }

  // niri windows, focused first.
  function openWindows() {
    var list = Niri.windows || []
    var out = []
    for (let i = 0; i < list.length; i++) {
      let w = list[i]
      if (!w || !w.appId) continue
      out.push({ id: w.id, wmClass: String(w.appId), title: String(w.title || ""), pid: Number(w.pid || 0),
                 urgent: w.isUrgent === true, focusOrder: w.isFocused ? 0 : 1 })
    }
    return out
  }

  readonly property var browserClasses: /^(chrome|chromium|firefox|zen|brave|edge|vivaldi|helium|librewolf)/
  readonly property var browserSuffix:
    /\s*[-–—|]\s*(google chrome|chromium|mozilla firefox|firefox|zen browser|brave origin|brave|microsoft edge|vivaldi|helium|librewolf)\s*$/
  // Labels that name nobody: common subdomains and public suffixes.
  readonly property var genericLabels: ({ www: 1, app: 1, web: 1, my: 1, m: 1, mail: 1, com: 1, org: 1, net: 1,
                                          io: 1, co: 1, dev: 1, ai: 1, so: 1, site: 1, uk: 1 })

  // What to look for in a title: "app.slack.com" gives ["slack"].
  function brandsOf(host) {
    var labels = String(host || "").toLowerCase().split(".")
    var out = []
    for (let i = 0; i < labels.length; i++) {
      if (labels[i].length >= 4 && !genericLabels[labels[i]]) { out.push(labels[i]); break }
    }
    var registered = labels.length >= 2 ? labels[labels.length - 2] : ""
    if (registered.length >= 4 && !genericLabels[registered] && out.indexOf(registered) < 0) out.push(registered)
    return out
  }

  // The sender process's own window: the one identity that is never a guess.
  function windowForPid(pid) {
    var want = Number(pid || 0)
    if (!want) return null
    var windows = openWindows()
    for (let i = 0; i < windows.length; i++)
      if (windows[i].pid === want) return windows[i]
    return null
  }

  function mostRecent(candidates) {
    if (!candidates.length) return null
    var best = candidates[0]
    for (let i = 1; i < candidates.length; i++)
      if (candidates[i].focusOrder < best.focusOrder) best = candidates[i]
    return best
  }

  function windowForSource(source) { return mostRecent(windowsForSource(source)) }

  function windowsForSource(source) {
    var name = String(source || "").toLowerCase()
    if (!name) return []
    var windows = openWindows()
    var i
    var found = []
    if (name.indexOf(".") > 0) {
      for (i = 0; i < windows.length; i++)
        if (windows[i].wmClass.toLowerCase().indexOf(name) >= 0) found.push(windows[i])
      if (found.length) return found
      // A browser tab, then. Browsers only: "slack" in an editor's title is a filename.
      let brands = brandsOf(name)
      for (let b = 0; b < brands.length; b++) {
        found = []
        for (i = 0; i < windows.length; i++) {
          if (!browserClasses.test(windows[i].wmClass.toLowerCase())) continue
          let title = windows[i].title.toLowerCase().replace(browserSuffix, "")
          if (wordIn(title, brands[b])) found.push(windows[i])
        }
        if (found.length) return found
      }
      return []
    }
    // An app name ("Signal"): whole web-app host labels and native app ids, never
    // shorter than four characters.
    var slug = name.replace(/[^a-z0-9]+/g, "")
    if (slug.length < 4) return []
    // Several words also match an app id ending in them: "Telegram Desktop" is
    // org.telegram.desktop.
    var words = name.split(/[^a-z0-9]+/).filter(function(w) { return w })
    var tail = words.length > 1 ? "." + words.join(".") : ""
    found = []
    for (i = 0; i < windows.length; i++) {
      let lower = windows[i].wmClass.toLowerCase()
      if (lower === slug) { found.push(windows[i]); continue }
      let dotted = "." + lower.replace(/[^a-z0-9]+/g, ".")
      if (tail && dotted.slice(-tail.length) === tail) { found.push(windows[i]); continue }
      if (dotted.slice(-slug.length - 1) === "." + slug) { found.push(windows[i]); continue }
      if (lower.indexOf("chrome-") !== 0) continue
      let labels = lower.substring(7).split("__")[0].split(".")
      for (let l = 0; l < labels.length; l++)
        if (labels[l] === slug) { found.push(windows[i]); break }
    }
    return found
  }

  // Last resort for a click: a window whose app id contains the app name.
  function windowForApp(app) {
    var want = String(app || "").toLowerCase()
    if (want.length < 3) return null
    var windows = openWindows().filter(function(w) { return w.wmClass.toLowerCase().indexOf(want) >= 0 })
    return mostRecent(windows)
  }

  // By niri window id, because an app id is not an identity.
  function focusWindow(win) {
    if (!win || typeof win.id !== "number") return
    Niri.focusWindow(win.id)
  }

  // A click: the --exec command first, then the sender's default action, then its
  // window, then its site or the first link.
  function activate(key, instant) {
    raiseUntil = 0
    var at = rowIndexFor(key)
    var row = at >= 0 ? toasts.get(at) : null
    var argv = Security.parseExecArgv(row ? row.execArgv : "")
    if (argv) {
      Util.run(argv)
      closeToast(key, "activated", instant)
      return
    }
    var handled = invokeSenderAction(key, "default")
    if (!handled && row) {
      // Source first, link last: a Slack message quoting a link is still a Slack
      // notification, and the link is clickable in its text.
      let win = windowForPid(row.senderPid) || windowForSource(row.source)
      if (win) focusWindow(win)
      else if (Markup.hostname(row.source)) Security.openExternalUrl("https://" + Markup.hostname(row.source) + "/")
      else if (String(row.link || "")) Security.openExternalUrl(String(row.link))
      else focusWindow(windowForApp(row.app))
    }
    closeToast(key, "activated", instant)
  }

  function dismiss(key, reason) {
    closeToast(String(key), reason === "expired" ? "expired" : "dismissed")
  }

  function dismissAll() {
    return clearAll("dismissed", true)
  }

  // Dismiss every card and empty the history.
  function clear() {
    clearAll("dismissed", true)
    historyEntries = []
    saveSoon("history")
  }

  // A link in a card body. Only http(s) and single mailto addresses pass.
  function openLink(url) {
    Security.openExternalUrl(String(url || ""))
  }

  // -------------------------------------------------------------- codes
  //
  // A code goes on the clipboard with --sensitive (kept out of clipboard history)
  // and is cleared after a minute, but only if it is still what is there.
  readonly property bool canCopy: Util.has("wl-copy")
  property string secretHeld: ""

  function copySecret(text) {
    var value = String(text || "")
    if (!value || value.length > 64) return
    Util.run(["wl-copy", "--sensitive", "--", value])
    secretHeld = value
    secretLife.restart()
  }

  Timer {
    id: secretLife
    interval: 60000
    onTriggered: {
      Util.capture(["wl-paste", "--no-newline"], function(out) {
        if (service.secretHeld && String(out) === service.secretHeld) Util.run(["wl-copy", "--clear"])
        service.secretHeld = ""
      })
    }
  }

  function copyCode(value, key) {
    var at = rowIndexFor(String(key || ""))
    var codes = at >= 0 ? String(toasts.get(at).codes) : ""
    if (at < 0 || codes.split(" ").indexOf(String(value)) < 0) return
    copySecret(value)
    // A copied code finishes its card unless it carried several, a moment after the
    // press so the button's tick is seen.
    if (codes.indexOf(" ") <= 0) codeTaken.keys = codeTaken.keys.concat([String(key)])
  }

  Timer {
    id: codeTaken
    property var keys: []
    interval: 900
    repeat: true
    running: keys.length > 0
    onTriggered: {
      var pending = keys
      keys = []
      for (let i = 0; i < pending.length; i++) service.closeToast(pending[i], "activated")
    }
  }

  // ------------------------------------------------------------- store
  //
  // ~/.local/state/mercury/notifications/: live.json (on screen), history.json and
  // quiet.json, formats in NotificationStore.js. Each file is read once at startup
  // and rewritten whole a moment after it changes.
  readonly property string stateRoot: (Quickshell.env("XDG_STATE_HOME") || (Quickshell.env("HOME") + "/.local/state")) + "/mercury"
  readonly property string stateDir: stateRoot + "/notifications"
  property bool storeReady: false
  property bool liveLoaded: false
  property bool historyLoaded: false
  property bool quietLoaded: false
  // Persisted rows: on screen oldest first, history newest first.
  property var liveEntries: []
  property var historyEntries: []
  property var unsaved: ({})

  // History as shown to others: newest first, within the retention window.
  readonly property var history: historyEntries
  readonly property int historyCount: historyEntries.length

  function storePut(row) {
    // A transient card is not restored after a restart or kept in history.
    if (row.transient) {
      storeDrop(row.key)
      return
    }
    liveEntries = Store.putLive(liveEntries, Store.persistable(row))
    saveSoon("live")
  }

  // A row that closes moves from live to history.
  function storeClose(key, reason) {
    var entry = Store.liveEntry(liveEntries, key)
    if (!entry) return
    storeDrop(key)
    storeRecord(entry, reason)
  }

  function storeDrop(key) {
    if (!Store.liveEntry(liveEntries, key)) return
    liveEntries = Store.dropLive(liveEntries, key)
    saveSoon("live")
  }

  function storeRecord(row, reason) {
    var now = Date.now() / 1000
    historyEntries = Store.addHistory(historyEntries, Store.closedEntry(row, reason, now), now)
    saveSoon("history")
  }

  function currentHistory() {
    var kept = Store.retain(historyEntries, Date.now() / 1000)
    if (kept.length !== historyEntries.length) {
      historyEntries = kept
      saveSoon("history")
    }
    return kept
  }

  function saveSoon(file) {
    unsaved[file] = true
    if (!saveTimer.running) saveTimer.start()
  }

  // Started, never restarted, so a flood still writes every quarter second.
  Timer {
    id: saveTimer
    interval: 250
    onTriggered: service.flushStore()
  }

  // A file is written only once it has been read, so startup never overwrites what
  // the last session left.
  function flushStore() {
    if (unsaved.live && liveLoaded) {
      delete unsaved.live
      liveFile.setText(Store.serialise(liveEntries))
    }
    if (unsaved.history && historyLoaded) {
      delete unsaved.history
      historyFile.setText(Store.serialise(historyEntries))
    }
    if (unsaved.quiet && quietLoaded) {
      delete unsaved.quiet
      quietFile.setText(Store.serialiseQuiet({ dnd: doNotDisturb }))
    }
  }

  function loadLive(text) {
    if (liveLoaded) return
    var stored = Store.parseLive(text)
    liveLoaded = true
    restoreRows(stored, false)
    // Anything that arrived while the file was being read is newer.
    liveEntries = Store.mergeLive(stored.filter(function(entry) { return !!service.liveKeys[entry.key] }), liveEntries)
    if (unsaved.live || Store.serialise(liveEntries) !== String(text)) saveSoon("live")
  }

  function loadHistory(text) {
    if (historyLoaded) return
    historyEntries = Store.retain(historyEntries.concat(Store.parseHistory(text)), Date.now() / 1000)
    historyLoaded = true
    if (unsaved.history || Store.serialise(historyEntries) !== String(text)) saveSoon("history")
  }

  // quiet.json, or the single-file DND state older Mercury builds wrote.
  function loadQuiet(text) {
    if (quietLoaded) return
    var read = Store.parseQuiet(text)
    if (read) {
      applyQuiet(read)
      return
    }
    Util.capture(["cat", "--", stateRoot + "/notifications.json"], function(out) {
      service.applyQuiet(Store.parseQuiet(out))
    })
  }

  function applyQuiet(read) {
    if (quietLoaded) return
    // A DND change made before the file was read wins.
    if (read && !unsaved.quiet) doNotDisturb = read.dnd
    quietLoaded = true
    saveSoon("quiet")
  }

  FileView {
    id: liveFile
    path: service.storeReady ? service.stateDir + "/live.json" : ""
    atomicWrites: true
    printErrors: false
    onLoaded: service.loadLive(text())
    onLoadFailed: service.loadLive("")
  }

  FileView {
    id: historyFile
    path: service.storeReady ? service.stateDir + "/history.json" : ""
    atomicWrites: true
    printErrors: false
    onLoaded: service.loadHistory(text())
    onLoadFailed: service.loadHistory("")
  }

  FileView {
    id: quietFile
    path: service.storeReady ? service.stateDir + "/quiet.json" : ""
    atomicWrites: true
    printErrors: false
    onLoaded: service.loadQuiet(text())
    onLoadFailed: service.loadQuiet("")
  }

  // The trust token that bin/mercury-notify writes on first use (see Security.js
  // trusted()). It is created after the shell may have started, so the file is
  // watched; until it exists, no sender is trusted.
  property string trustToken: ""
  FileView {
    id: trustFile
    path: service.storeReady ? service.stateDir + "/trust" : ""
    printErrors: false
    watchChanges: true
    onLoaded: service.trustToken = Security.trustToken(text())
    onLoadFailed: service.trustToken = ""
    onFileChanged: reload()
  }

  // Once at startup: the private directory and its files, at 0700/0600. An atomic
  // write keeps the mode of the file it replaces. The path is an argument, never
  // part of the script text.
  Process {
    id: storePrepare
    command: ["bash", "-c",
      "umask 077\n" +
      "dir=$1\n" +
      "mkdir -p -- \"$dir\" && chmod 700 -- \"$dir\" || exit 1\n" +
      "for name in live.json history.json quiet.json; do\n" +
      "  file=$dir/$name\n" +
      "  if [[ -L $file ]]; then rm -f -- \"$file\"; fi\n" +
      "  if [[ -f $file ]]; then chmod 600 -- \"$file\"; elif [[ ! -e $file ]]; then : >\"$file\"; fi\n" +
      "done\n" +
      "trust=$dir/trust\n" +
      "if [[ -L $trust ]]; then rm -f -- \"$trust\"; fi\n" +
      "if ! [[ $(cat -- \"$trust\" 2>/dev/null) =~ ^[0-9a-f]{32}$ ]]; then\n" +
      "  tok=$(head -c 16 /dev/urandom | od -An -tx1 | tr -d ' \\n')\n" +
      "  printf '%s\\n' \"$tok\" >\"$trust\" && chmod 600 -- \"$trust\"\n" +
      "fi\n",
      "mercury-notifications-state", service.stateDir]
    onExited: function(code) { service.storeReady = code === 0 }
  }

  Component.onCompleted: storePrepare.running = true
  // A reload inside the save delay still writes.
  Component.onDestruction: flushStore()

  function restoreRows(rows, replay) {
    // Restore is oldest first; history is newest first. Both insert at the top.
    for (let i = replay ? rows.length - 1 : 0; replay ? i >= 0 : i < rows.length; i += replay ? -1 : 1) {
      let row = Store.restored(rows[i])
      if (!row) continue
      if (liveKeys[row.key]) {
        // Startup must not overwrite a newer live arrival. Replaying the same entry
        // deliberately makes a separate card.
        if (!replay) continue
        row.key = nextKey()
        row.groupKey = Markup.regroup(row)
      }
      if (!reserveLive(row.key)) break
      showRow(row)
    }
  }

  // ------------------------------------------------------------- server
  NotificationServer {
    id: server
    keepOnReload: false
    imageSupported: true
    actionsSupported: true
    bodyMarkupSupported: true
    bodyHyperlinksSupported: true
    persistenceSupported: true

    onNotification: function(notification) { service.receive(notification) }
  }

  // ------------------------------------------------------------- history replay
  //
  // The last few come back as restored rows: no live sender, a short grace. Do Not
  // Disturb keeps silenced ones here, so this is also how they are seen.
  readonly property int replayCount: 6

  function replayHistory() {
    var rows = currentHistory().slice(0, replayCount)
    // Replaying nothing at all looks like a dead keybinding, so say so.
    if (rows.length === 0) showPlaceholder("No recent notifications")
    else restoreRows(rows, true)
  }

  // The history view (Overlays/NotificationHistory.qml): newest first, click one to
  // put it back on the deck.
  property bool historyOpen: false
  function openHistory() { historyOpen = true }
  function closeHistory() { historyOpen = false }
  function restoreEntry(index) {
    var rows = currentHistory()
    if (index < 0 || index >= rows.length) return false
    restoreRows([rows[index]], true)
    historyOpen = false
    return true
  }

  function showPlaceholder(summary) {
    var key = "placeholder" + nextKey()
    if (!reserveLive(key)) return
    var row = Store.normalise({ key: key, app: "mercury-action", summary: summary, glyph: "\u{f009a}",
                                urgency: NotificationUrgency.Low, ts: Date.now() / 1000 })
    row.duration = lowDuration
    row.restored = true
    showRow(row)
  }

  // ------------------------------------------------------------- card helpers
  //
  // Overlays/NotificationToast.qml reads the JS rules through these, so the
  // libraries stay in one place.
  function cardDeeds(row, actions) { return Delivery.deeds(row, actions) }
  function execActionsOf(row) { return Security.parseExecActions(row ? row.execActions : "") || [] }
  function isRedacted(row) { return Store.redacted(row) }
  function isAnonymous(app) { return Markup.isAnonymous(app) }
  function glyphLed(summary) { return Delivery.summaryStartsWithGlyph(summary) }
  function iconCandidates(row) { return Icons.candidates(row) }
  function isSymbolicIcon(source) { return Icons.isSymbolic(source) }
  function imageUrl(raw) { return Security.localImageUrl(raw) }
  function groupKeyFor(row) { return Layout.groupKeyFor(row) }

  // ------------------------------------------------------------- IPC
  IpcHandler {
    target: "notifications"

    function isDnd(): string { return service.doNotDisturb ? "on" : "off" }

    function toggleDnd(): string {
      service.toggleDnd()
      return isDnd()
    }

    function setDnd(value: string): string {
      var v = String(value || "").toLowerCase()
      service.setDnd(v === "true" || v === "1" || v === "on" || v === "yes")
      return isDnd()
    }

    // Dismiss, press the one button on, or open the newest card.
    function act(): string { return service.actOnNewest() ? "ok" : "none" }

    // Dismiss the newest card on screen.
    function dismissOne(): string { return service.dismissNewest(true) ? "ok" : "none" }

    // Every card, every deck.
    function dismissAll(): string {
      service.dismissAll()
      return "ok"
    }

    // Click the newest card, as the pointer would.
    function invokeLast(): string {
      var key = service.newestLive()
      if (!key) return "none"
      service.activate(key, true)
      return "ok"
    }

    // Press button n (from 1) on the newest card.
    function invokeAction(n: int): string {
      var key = service.newestLive()
      if (!key) return "none"
      return service.runDeed(key, n - 1) ? "ok" : "none"
    }

    // Hand the keyboard to the notifications until Escape or a choice.
    function keyboard(): string {
      if (service.keyboardMode) {
        service.stopKeyboard()
        return "off"
      }
      return service.startKeyboard() ? "on" : "none"
    }

    // Open the history view: every recent card, newest first.
    function showHistory(): string {
      service.openHistory()
      return "ok"
    }

    function closeHistory(): string {
      service.closeHistory()
      return "ok"
    }

    // Put the last few back on screen as cards.
    function replayHistory(): string {
      service.replayHistory()
      return "ok"
    }

    // Dismiss every card and empty the history.
    function clear(): string {
      service.clear()
      return "ok"
    }

    // Take cards off the screen by summary substring.
    function dismiss(summary: string): string {
      var needle = String(summary || "")
      if (!needle) return "none"
      var keys = []
      for (let i = 0; i < toasts.count; i++)
        if (String(toasts.get(i).summary || "").indexOf(needle) !== -1) keys.push(String(toasts.get(i).key))
      service.closeToasts(keys, "dismissed")
      return keys.length ? "ok" : "none"
    }

    function count(): string { return String(service.count) }

    // History as JSON, newest first, for scripts and menus.
    function history(): string { return JSON.stringify(service.currentHistory()) }

    // Open the deck as hovering would, or close it again.
    function expand(): string {
      if (service.expanded) {
        service.commit(function() {
          service.expanded = false
          service.openDeck = ""
          service.hoverKey = ""
        })
      } else if (toasts.count > 0) {
        let front = toasts.get(0)
        service.pointerEntered(Layout.groupKeyFor(front))
        service.hoverKey = String(front.key)
      }
      return service.expanded ? "expanded" : "collapsed"
    }

    // What the daemon thinks is true, for scripts to check.
    function probe(): string {
      return JSON.stringify({ toasts: toasts.count, doNotDisturb: service.doNotDisturb, expanded: service.expanded,
                              keyboardMode: service.keyboardMode, keyboardKey: service.keyboardKey,
                              displays: service.displayNames, focusedDisplay: service.focusedDisplayName,
                              targetDisplay: service.targetDisplayName, fullscreen: service.fullscreenNow,
                              fullscreenOutput: service.fullscreenOutput, history: service.historyEntries.length })
    }
  }
}
