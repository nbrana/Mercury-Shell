pragma Singleton
pragma ComponentBehavior: Bound

import QtQuick
import Quickshell
import Quickshell.Io
import Quickshell.Services.Mpris
import Quickshell.Services.Pipewire

// MPRIS media players (Quickshell.Services.Mpris), ported from Omarchy's media service.
// The active player is: the one the user last picked if it is playing; else the player
// that started playing first (one with a live PipeWire stream wins, playerctld proxies
// lose); else an idle player, preferring one with a stream, then track metadata.
//   players, activePlayer, hasPlayer, hasMedia, playing
//   title, artist, album, artUrl, identity
//   position, length (seconds; position ticks once a second while playing), positionSupported
//   canGoNext, canGoPrevious, canTogglePlaying
//   playPause(), play(), pause(), next(), previous()   (each returns true when handled)
//   sourceNext(), sourcePrevious()   pick the next or previous player as the active one
//   selectPlayer(key), playerKey(player), labelFor(player)
//   signal feedback(string message, string icon)   after an action, for the OSD;
//       icon is media, media-play, media-pause, media-next, media-previous or media-source
// IPC target "media": status (JSON), playPause, next, previous, play, pause, sourceNext,
// sourcePrevious; each action prints "ok" or "unhandled".
Singleton {
  id: root

  property string preferredPlayerKey: ""
  property var playerStartedAt: ({})
  property int playSerial: 0

  readonly property var players: Mpris.players ? Mpris.players.values : []
  readonly property var nodes: Pipewire.nodes ? Pipewire.nodes.values : []
  readonly property var playbackStreams: {
    var list = []
    for (var i = 0; i < root.nodes.length; i++) {
      var n = root.nodes[i]
      if (n && n.isStream && root.isPlaybackStream(n) && n.audio) list.push(n)
    }
    return list
  }
  readonly property var sourcePlayers: root.orderedSourcePlayers()
  readonly property var sourceCyclePlayers: root.orderedCycleSourcePlayers()
  readonly property var activePlayer: root.selectActivePlayer()

  readonly property bool hasPlayer: root.activePlayer !== null
  readonly property bool hasMedia: root.activePlayer !== null && !!(root.activePlayer.trackTitle || root.activePlayer.trackArtist)
  readonly property bool playing: root.activePlayer !== null && root.activePlayer.isPlaying === true
  readonly property string title: root.activePlayer ? (root.activePlayer.trackTitle || "") : ""
  readonly property string artist: root.activePlayer ? (root.activePlayer.trackArtist || "") : ""
  readonly property string album: root.activePlayer ? (root.activePlayer.trackAlbum || "") : ""
  readonly property string artUrl: root.activePlayer ? (root.activePlayer.trackArtUrl || "") : ""
  readonly property string identity: root.activePlayer ? (root.activePlayer.identity || root.activePlayer.desktopEntry || "") : ""
  readonly property real position: root.activePlayer ? Number(root.activePlayer.position) || 0 : 0
  readonly property real length: root.activePlayer ? Number(root.activePlayer.length) || 0 : 0
  readonly property bool positionSupported: root.activePlayer !== null && root.activePlayer.positionSupported === true
  readonly property bool canGoNext: root.activePlayer !== null && root.activePlayer.canGoNext === true
  readonly property bool canGoPrevious: root.activePlayer !== null && root.activePlayer.canGoPrevious === true
  readonly property bool canTogglePlaying: root.activePlayer !== null && root.activePlayer.canTogglePlaying === true

  signal feedback(string message, string icon)

  // --- player facts ----------------------------------------------------------

  function isProxyPlayer(player) {
    var dbusName = String(player && player.dbusName || "").toLowerCase()
    var desktopEntry = String(player && player.desktopEntry || "").toLowerCase()
    return dbusName.indexOf("playerctld") !== -1 || desktopEntry === "playerctld"
  }

  function hasMetadata(player) {
    return !!(player && (player.trackTitle || player.trackArtist || player.identity || player.desktopEntry))
  }

  function hasTrackMetadata(player) {
    return !!(player && (player.trackTitle || player.trackArtist || player.trackAlbum || player.trackArtUrl))
  }

  function hasShownTrack(player) {
    return !!(player && (player.trackTitle || player.trackArtist))
  }

  function playerCanControl(player) {
    return !!(player && (player.canTogglePlaying || player.canPlay || player.canPause || player.canGoNext || player.canGoPrevious))
  }

  function canHandleAction(player, action) {
    if (!player) return false
    if (action === "next") return !!player.canGoNext
    if (action === "previous") return !!player.canGoPrevious
    if (action === "play") return !!(player.canPlay || player.canTogglePlaying)
    if (action === "pause") return !!(player.canPause || player.canTogglePlaying)
    if (action === "playPause") return !!(player.canTogglePlaying || player.canPlay || player.canPause)
    return false
  }

  function canCycleSource(player) {
    return !!(player && root.hasMetadata(player) && (player.isPlaying || player.canPlay))
  }

  function isPlaybackStream(node) {
    if (!node || !node.isStream) return false
    if (node.isSink === true) return true
    var mediaClass = String(node.type || "")
    return mediaClass.indexOf("Output") !== -1
  }

  function streamLabelKey(label) {
    var key = String(label || "").toLowerCase()
    key = key.replace(/^pipewire alsa \[/, "").replace(/\]$/, "").replace(/^alsa playback \[/, "")
    return key.replace(/[^a-z0-9]+/g, "")
  }

  function rawStreamLabel(node) {
    if (!node) return ""
    var p = node.ready && node.properties ? node.properties : {}
    return p["application.name"] || node.description || p["media.name"] || p["node.name"] || node.name
  }

  function playerAppLabel(player) {
    if (!player) return ""
    var dbus = String(player.dbusName || "").replace(/^org\.mpris\.MediaPlayer2\./, "").replace(/\.instance[0-9]+$/, "")
    return player.desktopEntry || player.identity || dbus
  }

  function playerHasPlaybackStream(player) {
    var key = root.streamLabelKey(root.playerAppLabel(player))
    if (!key) return false
    for (var i = 0; i < root.playbackStreams.length; i++) {
      var streamKey = root.streamLabelKey(root.rawStreamLabel(root.playbackStreams[i]))
      if (!streamKey) continue
      if (streamKey === key || streamKey.indexOf(key) !== -1 || key.indexOf(streamKey) !== -1) return true
    }
    return false
  }

  function playerKey(player) {
    if (!player) return ""
    return String(player.dbusName || player.desktopEntry || player.identity || "")
  }

  function labelFor(player) {
    if (!player) return ""
    return String(player.identity || player.desktopEntry || root.playerAppLabel(player) || "")
  }

  function playerForKey(key) {
    if (!key) return null
    for (var i = 0; i < root.players.length; i++) {
      if (root.playerKey(root.players[i]) === key) return root.players[i]
    }
    return null
  }

  function playerOrder(player, fallback) {
    var key = root.playerKey(player)
    var value = key ? root.playerStartedAt[key] : undefined
    return value === undefined ? fallback : value
  }

  // --- selection -------------------------------------------------------------

  // Remembers when each player started playing, so the first one to start stays active.
  function syncPlayingOrder() {
    var next = {}
    var alive = {}
    var serial = root.playSerial
    for (var i = 0; i < root.players.length; i++) {
      var p = root.players[i]
      var key = root.playerKey(p)
      if (!key) continue
      alive[key] = true
      if (!p.isPlaying) continue
      if (root.playerStartedAt[key] === undefined) {
        serial += 1
        next[key] = serial
      } else {
        next[key] = root.playerStartedAt[key]
      }
    }
    if (root.preferredPlayerKey && !alive[root.preferredPlayerKey]) root.preferredPlayerKey = ""
    root.playSerial = serial
    root.playerStartedAt = next
  }

  function orderedSourcePlayers() {
    var list = root.players.filter(function(p) { return root.hasMetadata(p) })
    list.sort(function(a, b) {
      if (!!a.isPlaying !== !!b.isPlaying) return a.isPlaying ? -1 : 1
      if (root.isProxyPlayer(a) !== root.isProxyPlayer(b)) return root.isProxyPlayer(a) ? 1 : -1
      if (a.isPlaying && b.isPlaying) {
        var delta = root.playerOrder(a, 1000) - root.playerOrder(b, 1000)
        if (delta !== 0) return delta
      }
      return root.labelFor(a).localeCompare(root.labelFor(b))
    })
    return list
  }

  function orderedCycleSourcePlayers() {
    var list = root.players.filter(function(p) { return root.canCycleSource(p) })
    list.sort(function(a, b) {
      if (root.isProxyPlayer(a) !== root.isProxyPlayer(b)) return root.isProxyPlayer(a) ? 1 : -1
      return root.labelFor(a).localeCompare(root.labelFor(b))
    })
    return list
  }

  function oldestPlayingPlayer(requireStream) {
    var oldest = null
    var oldestOrder = 0
    var proxy = null
    var proxyOrder = 0
    for (var i = 0; i < root.players.length; i++) {
      var p = root.players[i]
      if (!p || !p.isPlaying) continue
      if (requireStream && !root.playerHasPlaybackStream(p)) continue
      var order = root.playerOrder(p, i + 1000)
      if (!root.isProxyPlayer(p)) {
        if (!oldest || order < oldestOrder) {
          oldest = p
          oldestOrder = order
        }
      } else if (!proxy || order < proxyOrder) {
        proxy = p
        proxyOrder = order
      }
    }
    return oldest || proxy || null
  }

  // Nothing is playing: prefer a player with a live stream, then track metadata, then
  // one that can be controlled, then any with a name. The user's pick wins its bucket.
  function idlePlayer(preferred) {
    var slots = {}
    for (var i = 0; i < root.players.length; i++) {
      var p = root.players[i]
      if (!p) continue
      var bucket = root.playerHasPlaybackStream(p) ? "stream"
        : root.hasTrackMetadata(p) ? "track"
        : root.playerCanControl(p) ? "controllable"
        : root.hasMetadata(p) ? "identity"
        : ""
      if (!bucket) continue
      var slot = bucket + (root.isProxyPlayer(p) ? "Proxy" : "Player")
      if (!slots[slot] || (!root.hasShownTrack(slots[slot]) && root.hasShownTrack(p))) slots[slot] = p
    }
    var streamPreferred = preferred && root.playerHasPlaybackStream(preferred) ? preferred : null
    var candidates = [streamPreferred, slots.streamPlayer, slots.streamProxy, preferred, slots.trackPlayer,
      slots.trackProxy, slots.controllablePlayer, slots.controllableProxy, slots.identityPlayer, slots.identityProxy]
    var fallback = null
    for (var j = 0; j < candidates.length; j++) {
      var c = candidates[j]
      if (!c) continue
      if (c === preferred || root.hasShownTrack(c)) return c
      if (!fallback) fallback = c
    }
    return fallback
  }

  function selectActivePlayer() {
    var preferred = null
    for (var i = 0; i < root.players.length; i++) {
      var p = root.players[i]
      if (p && root.preferredPlayerKey && root.playerKey(p) === root.preferredPlayerKey && root.hasMetadata(p)) preferred = p
    }
    if (preferred && preferred.isPlaying) return preferred
    return root.oldestPlayingPlayer(true) || root.oldestPlayingPlayer(false) || root.idlePlayer(preferred)
  }

  function selectPlayer(key) {
    var player = root.playerForKey(key)
    if (!player || !root.hasMetadata(player)) return false
    root.preferredPlayerKey = root.playerKey(player)
    return true
  }

  // --- actions ---------------------------------------------------------------

  function playerForAction(action) {
    if (action === "pause" || action === "playPause") {
      var oldest = root.oldestPlayingPlayer(true) || root.oldestPlayingPlayer(false)
      if (oldest) return oldest
    }
    if (root.canHandleAction(root.activePlayer, action)) return root.activePlayer
    for (var i = 0; i < root.sourcePlayers.length; i++) {
      if (root.canHandleAction(root.sourcePlayers[i], action)) return root.sourcePlayers[i]
    }
    return root.activePlayer
  }

  function describe(player, fallback) {
    if (!player) return fallback
    var track = [player.trackTitle || "", player.trackArtist || ""].filter(function(s) { return s !== "" }).join(" - ")
    return track !== "" ? track : (root.labelFor(player) || fallback)
  }

  function runAction(action) {
    var player = root.playerForAction(action)
    var handled = false
    var label = "Play/Pause"
    var icon = "media"
    if (!player) return false

    if (action === "next") {
      label = "Next"
      icon = "media-next"
      if (player.canGoNext) {
        player.next()
        handled = true
      }
    } else if (action === "previous") {
      label = "Previous"
      icon = "media-previous"
      if (player.canGoPrevious) {
        player.previous()
        handled = true
      }
    } else if (action === "play") {
      label = "Play"
      icon = "media-play"
      if (player.canPlay) {
        player.play()
        handled = true
      } else if (player.canTogglePlaying && !player.isPlaying) {
        player.togglePlaying()
        handled = true
      }
    } else if (action === "pause") {
      label = "Pause"
      icon = "media-pause"
      if (player.canPause) {
        player.pause()
        handled = true
      } else if (player.canTogglePlaying && player.isPlaying) {
        player.togglePlaying()
        handled = true
      }
    } else if (action === "playPause") {
      var wasPlaying = player.isPlaying
      label = wasPlaying ? "Pause" : "Play"
      icon = wasPlaying ? "media-pause" : "media-play"
      if (wasPlaying && player.canPause) {
        player.pause()
        handled = true
      } else if (!wasPlaying && player.canPlay) {
        player.play()
        handled = true
      } else if (player.canTogglePlaying) {
        player.togglePlaying()
        handled = true
      }
    }

    if (handled) {
      root.preferredPlayerKey = root.playerKey(player)
      if (action === "next" || action === "previous") {
        // The new track's metadata arrives after the call returns.
        pendingFeedback.player = player
        pendingFeedback.icon = icon
        pendingFeedback.restart()
      } else {
        root.feedback(label + ": " + root.describe(player, ""), icon)
      }
    }
    return handled
  }

  function switchSource(delta) {
    var list = root.sourceCyclePlayers
    if (!list || list.length === 0) return false
    var activeKey = root.playerKey(root.activePlayer)
    var index = 0
    for (var i = 0; i < list.length; i++) {
      if (root.playerKey(list[i]) === activeKey) {
        index = i
        break
      }
    }
    index = (index + delta + list.length) % list.length
    var next = list[index]
    root.preferredPlayerKey = root.playerKey(next)
    root.feedback("Source: " + root.labelFor(next), "media-source")
    return true
  }

  function playPause() { return root.runAction("playPause") }
  function play() { return root.runAction("play") }
  function pause() { return root.runAction("pause") }
  function next() { return root.runAction("next") }
  function previous() { return root.runAction("previous") }
  function sourceNext() { return root.switchSource(1) }
  function sourcePrevious() { return root.switchSource(-1) }

  function statusJson() {
    var p = root.activePlayer
    return JSON.stringify({
      hasPlayer: p !== null,
      hasMedia: root.hasMedia,
      playing: root.playing,
      identity: p ? (p.identity || "") : "",
      desktopEntry: p ? (p.desktopEntry || "") : "",
      title: root.title,
      artist: root.artist,
      album: root.album,
      artUrl: root.artUrl,
      position: root.position,
      length: root.length,
      canGoNext: root.canGoNext,
      canGoPrevious: root.canGoPrevious,
      canTogglePlaying: root.canTogglePlaying
    })
  }

  Timer {
    id: pendingFeedback
    property var player: null
    property string icon: "media"
    interval: 400
    onTriggered: root.feedback(root.describe(pendingFeedback.player, "Media"), pendingFeedback.icon)
  }

  Component.onCompleted: root.syncPlayingOrder()
  onPlayersChanged: root.syncPlayingOrder()

  Instantiator {
    model: root.players
    delegate: Connections {
      required property var modelData
      target: modelData
      function onIsPlayingChanged() { root.syncPlayingOrder() }
    }
  }

  // MPRIS does not stream the position; ask for it once a second while playing.
  Timer {
    interval: 1000
    repeat: true
    running: root.playing && root.positionSupported
    onTriggered: if (root.activePlayer) root.activePlayer.positionChanged()
  }

  PwObjectTracker {
    objects: root.playbackStreams
  }

  IpcHandler {
    target: "media"

    function status(): string { return root.statusJson() }
    function playPause(): string { return root.playPause() ? "ok" : "unhandled" }
    function next(): string { return root.next() ? "ok" : "unhandled" }
    function previous(): string { return root.previous() ? "ok" : "unhandled" }
    function play(): string { return root.play() ? "ok" : "unhandled" }
    function pause(): string { return root.pause() ? "ok" : "unhandled" }
    function sourceNext(): string { return root.sourceNext() ? "ok" : "unhandled" }
    function sourcePrevious(): string { return root.sourcePrevious() ? "ok" : "unhandled" }
  }
}
