// Pure helpers for Services/Audio.qml and the audio panels, ported from
// omarchy/shell/plugins/panels/audio/Model.js: node rows, device labels and glyphs,
// availability parsing, and matching PipeWire playback streams to MPRIS players.
.pragma library

var GLYPH_SPEAKER = "󰓃"     // U+F04C3 speaker
var GLYPH_HEADPHONES = "󰋋"  // U+F02CB headphones
var GLYPH_BLUETOOTH = "󰂯"   // U+F00AF bluetooth
var GLYPH_DISPLAY = "󰍹"     // U+F0379 monitor
var GLYPH_MIC = "󰍬"         // U+F036C microphone
var GLYPH_MIC_OFF = "󰍭"     // U+F036D microphone off
var GLYPH_WEBCAM = "󰄀"      // U+F0100 camera
var GLYPH_APP = "󰝚"         // U+F075A music note

// PipeWire deletes nodes outright, and a Repeater row holding the PwNode itself can be
// dereferenced after that. Rows hold primitives; delegates resolve the node by id + name
// (PipeWire reuses ids, the name pins the node it came from).
function nodeRow(node) {
  if (!node) return null
  var id = node.id
  if (id === undefined || id === null) return null
  return { id: id, name: String(node.name || "") }
}

function rowSnapshot(list) {
  var rows = []
  for (var i = 0; list && i < list.length; i++) {
    var row = nodeRow(list[i])
    if (row) rows.push(row)
  }
  return rows
}

// Playback streams publish as sinks (they accept audio from a client).
function isPlaybackStream(node) {
  if (!node || !node.isStream) return false
  if (node.isSink === true) return true
  var mediaClass = String(node.type || "")
  return mediaClass.indexOf("Stream/Output/Audio") !== -1 || mediaClass.indexOf("AudioOutStream") !== -1
}

// "name<TAB>1|0" lines from bin/mercury-audio-availability.
function parseAvailability(raw) {
  var next = {}
  var lines = String(raw || "").split("\n")
  for (var i = 0; i < lines.length; i++) {
    var parts = lines[i].trim().split("\t")
    if (parts.length >= 2 && parts[0] !== "") next[parts[0]] = parts[1] !== "0"
  }
  return next
}

// A virtual source (Audio/Source/Virtual, e.g. EasyEffects' microphone) has no PwNode.audio
// in Quickshell; PulseAudio still lists it, so the availability listing names it.
function isUntypedSource(node, sourceAvailability) {
  if (!node || node.audio || node.isStream || node.isSink) return false
  var name = String(node.name || "")
  return name !== "" && !!sourceAvailability && Object.prototype.hasOwnProperty.call(sourceAvailability, name)
}

// Devices whose ports are all unplugged stay out; the current device always stays, first.
function availableDevices(candidates, availability, current) {
  var list = []
  for (var i = 0; i < candidates.length; i++) {
    var name = candidates[i] && candidates[i].name
    if (!name || availability[String(name)] !== false) list.push(candidates[i])
  }
  if (current && list.indexOf(current) < 0 && candidates.indexOf(current) >= 0) list.unshift(current)
  return list
}

function friendlyDeviceLabel(text) {
  var label = String(text || "").trim()
  label = label.replace(/^sof-soundwire\s+/i, "")
  label = label.replace(/^built-?in audio\s+/i, "")
  label = label.replace(/\s+Output$/i, "")
  label = label.replace(/\s+Input$/i, "")
  label = label.replace(/\bMicrophones\b/g, "Microphone")
  return label
}

function nodeProps(node) {
  return node && node.ready && node.properties ? node.properties : {}
}

function nodeLabel(node) {
  if (!node) return "Unknown"
  var p = nodeProps(node)
  var nick = friendlyDeviceLabel(node.nickname || p["node.nick"] || p["device.profile.description"] || "")
  if (nick) return nick
  return friendlyDeviceLabel(node.description || p["node.description"] || node.name || "Unknown")
}

function blob(node, keys) {
  if (!node) return ""
  var p = nodeProps(node)
  var parts = [node.name, node.description, node.nickname]
  for (var i = 0; i < keys.length; i++) parts.push(p[keys[i]] || "")
  return parts.join(" ").toLowerCase()
}

function isHeadphones(node) {
  var b = blob(node, ["device.icon-name", "device.product.name", "node.description", "node.nick"])
  return b.indexOf("headphone") !== -1 || b.indexOf("headset") !== -1 || b.indexOf("earbud") !== -1
    || b.indexOf("earphone") !== -1 || b.indexOf("airpod") !== -1
}

function sinkGlyph(node) {
  if (!node) return GLYPH_SPEAKER
  if (isHeadphones(node)) return GLYPH_HEADPHONES
  var b = blob(node, ["device.icon-name", "device.product.name"])
  if (b.indexOf("bluetooth") !== -1 || b.indexOf("bluez") !== -1) return GLYPH_BLUETOOTH
  if (b.indexOf("hdmi") !== -1 || b.indexOf("displayport") !== -1 || b.indexOf("display") !== -1) return GLYPH_DISPLAY
  return GLYPH_SPEAKER
}

function sourceGlyph(node) {
  if (!node) return GLYPH_MIC
  var b = blob(node, ["device.icon-name"])
  if (b.indexOf("headset") !== -1) return GLYPH_HEADPHONES
  if (b.indexOf("bluetooth") !== -1 || b.indexOf("bluez") !== -1) return GLYPH_BLUETOOTH
  if (b.indexOf("webcam") !== -1 || b.indexOf("camera") !== -1) return GLYPH_WEBCAM
  return GLYPH_MIC
}

// A playful name for an output level; the bands are wide so small tweaks keep the name.
function volumeName(volume, muted) {
  if (muted) return "Muted"
  var p = Math.round(volume * 100)
  if (p === 0) return "Silenced"
  if (p >= 100) return "Concert hall"
  if (p >= 85) return "Party mode"
  if (p >= 70) return "Cranked up"
  if (p >= 50) return "Steady groove"
  if (p >= 30) return "Easy listening"
  if (p >= 15) return "Murmur"
  return "Whisper"
}

// --- stream labels (MPRIS matching) -------------------------------------------------------

function friendlyStreamLabel(label) {
  label = String(label || "").trim()
  if (!label) return ""
  var known = { "spotify": "Spotify" }
  return known[label.toLowerCase()] || label
}

function streamLabelKey(label) {
  return String(label || "").trim().toLowerCase()
}

// Spotify (and some others) name their stream "audio-src".
function streamLabelIsGeneric(label) {
  return streamLabelKey(label) === "audio-src"
}

function rawStreamLabel(node) {
  if (!node) return ""
  var p = nodeProps(node)
  return p["application.name"] || node.description || p["media.name"] || p["node.name"] || node.name || ""
}

function mprisPlayerLabel(player) {
  if (!player) return ""
  return friendlyStreamLabel(player.identity || player.desktopEntry || "")
}

function mprisPlayerIsProxy(player) {
  var dbusName = String(player && player.dbusName || "").toLowerCase()
  var desktopEntry = String(player && player.desktopEntry || "").toLowerCase()
  return dbusName.indexOf("playerctld") !== -1 || desktopEntry === "playerctld"
}

function streamRepresentsMprisPlayer(streamLabel, playerLabel) {
  var s = streamLabelKey(friendlyStreamLabel(streamLabel))
  var p = streamLabelKey(playerLabel)
  if (!s || !p) return false
  return s === p || s.indexOf(p) !== -1 || p.indexOf(s) !== -1
}

// The one player label the predicate accepts, preferring playing and non-proxy players;
// "" when it is ambiguous.
function mprisLabelsFor(players, predicate) {
  var playing = [], all = [], playingProxy = [], proxy = []
  for (var i = 0; players && i < players.length; i++) {
    var player = players[i]
    if (!player || (!player.isPlaying && !player.canPlay)) continue
    var label = mprisPlayerLabel(player)
    if (!label || !predicate(label)) continue
    if (mprisPlayerIsProxy(player)) {
      if (player.isPlaying) playingProxy.push(label)
      proxy.push(label)
    } else {
      if (player.isPlaying) playing.push(label)
      all.push(label)
    }
  }
  if (playing.length === 1) return playing[0]
  if (playing.length === 0 && playingProxy.length === 1) return playingProxy[0]
  if (all.length === 1) return all[0]
  if (all.length === 0 && proxy.length === 1) return proxy[0]
  return ""
}

function streamLabel(node, players, streams) {
  if (!node) return "Stream"
  var label = rawStreamLabel(node)
  var matched = ""
  if (!streamLabelIsGeneric(label)) {
    matched = mprisLabelsFor(players, function(playerLabel) {
      return streamRepresentsMprisPlayer(label, playerLabel)
    })
  } else {
    // A generic stream takes the one player no other stream already represents.
    matched = mprisLabelsFor(players, function(playerLabel) {
      for (var i = 0; streams && i < streams.length; i++) {
        var other = rawStreamLabel(streams[i])
        if (!streamLabelIsGeneric(other) && streamRepresentsMprisPlayer(other, playerLabel)) return false
      }
      return true
    })
  }
  return friendlyStreamLabel(matched || label) || "Stream"
}

function streamRepresentsPlayer(node, player, players, streams) {
  if (!node || !player) return false
  var playerLabel = mprisPlayerLabel(player)
  if (!playerLabel) return false
  var label = rawStreamLabel(node)
  if (!streamLabelIsGeneric(label)) return streamRepresentsMprisPlayer(label, playerLabel)
  return streamRepresentsMprisPlayer(streamLabel(node, players, streams), playerLabel)
}

// "Volume: 0.45 [MUTED]" from wpctl get-volume.
function parseWpctlVolume(raw) {
  var m = /Volume:\s*([0-9.]+)/.exec(String(raw || ""))
  if (!m) return null
  return { volume: Math.max(0, Math.min(1.5, Number(m[1]) || 0)), muted: String(raw).indexOf("[MUTED]") !== -1 }
}
