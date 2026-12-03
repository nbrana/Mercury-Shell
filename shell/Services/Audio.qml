pragma Singleton
pragma ComponentBehavior: Bound

import QtQuick
import Quickshell
import Quickshell.Io
import Quickshell.Services.Pipewire
import qs.Commons
import "AudioModel.js" as Model

// Default output and input (PipeWire), the device and app lists the audio panel draws, and the
// DSP-sink resolution. Ported from omarchy/shell/plugins/panels/audio and its scripts.
//   Devices: sink, source (the defaults), sinks, sources (hide unplugged ports; the current
//     device always shows), streams (app playback), hasSink, hasSource, headphones.
//   Rows for Repeaters: sinkRows, sourceRows, streamRows ([{ id, name }], refreshed while a
//     panel holds watch(true)); nodeFor(row) resolves one (null once the node is gone).
//   Output: volume (0..1), muted, sinkName, volumeSink. The volume and mute act on volumeSink:
//     the physical sink a DSP sink (speaker tuning, EasyEffects) feeds, as resolved by
//     bin/mercury-audio-output-sink, so the bar and the keys move the speakers, not the
//     processing input.
//   Input: sourceVolume, sourceMuted, sourceName, sourceLevelKnown, sourcePeakNode. A virtual
//     source with no PwNode.audio goes through wpctl.
//   anyAudible, toggleAllMuted() (the panel's master switch).
//   Setters: setVolume(v), setMuted(on), toggleMute(), setSourceVolume(v), setSourceMuted(on),
//     toggleSourceMute(), setNodeVolume(node, v), setNodeMuted(node, on), toggleNodeMuted(node),
//     setDefaultSink(node), setDefaultSource(node) (both move running streams).
//   Labels: nodeLabel(node), sinkGlyph(node), sourceGlyph(node), streamLabel(node),
//     streamIsActive(node) (the stream of the active Media player), volumeName(v, muted).
//   watch(on): panels call this while open; it refreshes the port availability every 5 s.
// The OSD and the bar read volume, muted, sinkName and sourceMuted: keep those names.
Singleton {
  id: root

  readonly property var sink: Pipewire.defaultAudioSink
  readonly property var source: Pipewire.defaultAudioSource
  readonly property var nodes: Pipewire.nodes ? Pipewire.nodes.values : []

  readonly property string binDir: Quickshell.shellDir + "/../bin"

  property var sinkAvailability: ({})
  property var sourceAvailability: ({})
  property int watchers: 0

  // --- device lists ----------------------------------------------------------------------

  readonly property var candidateSinks: root.nodes.filter(function(n) {
    return !!n && n.isSink && !n.isStream
  })
  readonly property var candidateSources: root.nodes.filter(function(n) {
    if (!n || n.isSink || n.isStream) return false
    var name = String(n.name || "")
    if (name === "quickshell" || name.indexOf(".monitor") !== -1) return false
    return !!n.audio || Model.isUntypedSource(n, root.sourceAvailability)
  })
  readonly property var candidateStreams: root.nodes.filter(function(n) {
    return !!n && Model.isPlaybackStream(n)
  })

  PwObjectTracker { objects: root.candidateSinks }
  PwObjectTracker { objects: root.candidateSources }
  PwObjectTracker { objects: root.candidateStreams }

  readonly property var sinks: Model.availableDevices(root.candidateSinks, root.sinkAvailability, root.sink)
  readonly property var sources: Model.availableDevices(root.candidateSources, root.sourceAvailability, root.source)
  readonly property var streams: root.candidateStreams.filter(function(n) { return !!n.audio })

  property var sinkRows: []
  property var sourceRows: []
  property var streamRows: []

  onSinksChanged: rowTimer.restart()
  onSourcesChanged: rowTimer.restart()
  onStreamsChanged: rowTimer.restart()

  Timer {
    id: rowTimer
    interval: 75
    onTriggered: root.refreshRows()
  }

  function refreshRows() {
    if (root.watchers <= 0) return
    root.sinkRows = Model.rowSnapshot(root.sinks)
    root.sourceRows = Model.rowSnapshot(root.sources)
    root.streamRows = Model.rowSnapshot(root.streams)
  }

  function nodeFor(row) {
    if (!row) return null
    for (var i = 0; i < root.nodes.length; i++) {
      var n = root.nodes[i]
      if (n && n.id === row.id && String(n.name || "") === row.name) return n
    }
    return null
  }

  function watch(on) {
    root.watchers = Math.max(0, root.watchers + (on ? 1 : -1))
    if (root.watchers > 0) {
      root.refreshRows()
      root.refreshAvailability()
    } else {
      root.sinkRows = []
      root.sourceRows = []
      root.streamRows = []
    }
  }

  function refreshAvailability() {
    if (!Util.has("pactl")) return
    Util.capture([root.binDir + "/mercury-audio-availability", "sinks"], function(out, code) {
      if (code === 0) root.sinkAvailability = Model.parseAvailability(out)
    })
    Util.capture([root.binDir + "/mercury-audio-availability", "sources"], function(out, code) {
      if (code === 0) root.sourceAvailability = Model.parseAvailability(out)
    })
  }

  Timer {
    interval: 5000
    running: root.watchers > 0
    repeat: true
    onTriggered: root.refreshAvailability()
  }

  // --- the sink volume really lives on ----------------------------------------------------

  property string volumeSinkName: ""
  property int resolveGeneration: 0
  property bool resolving: false
  property bool resolveAgain: false

  readonly property var volumeSink: {
    if (root.volumeSinkName === "" || !root.sink) return root.sink
    if (root.volumeSinkName === String(root.sink.name)) return root.sink
    for (var i = 0; i < root.candidateSinks.length; i++) {
      var n = root.candidateSinks[i]
      if (String(n.name) === root.volumeSinkName && n.audio) return n
    }
    return root.sink
  }

  function resolveVolumeSink() {
    root.resolveGeneration++
    var name = root.sink ? String(root.sink.name) : ""
    // A hardware output is its own volume sink; only a DSP sink needs the script.
    if (name === "" || name.indexOf("alsa_output.") === 0 || name.indexOf("bluez_output.") === 0 || !Util.has("pactl")) {
      root.volumeSinkName = name
      return
    }
    if (root.resolving) {
      root.resolveAgain = true
      return
    }
    root.resolving = true
    var generation = root.resolveGeneration
    Util.capture([root.binDir + "/mercury-audio-output-sink"], function(out, code) {
      root.resolving = false
      if (generation === root.resolveGeneration && code === 0) root.volumeSinkName = String(out).trim()
      if (root.resolveAgain) {
        root.resolveAgain = false
        Qt.callLater(root.resolveVolumeSink)
      }
    })
  }

  onSinkChanged: root.resolveVolumeSink()
  onNodesChanged: resolveTimer.restart()
  Component.onCompleted: root.resolveVolumeSink()

  Connections {
    target: Pipewire.linkGroups
    function onValuesChanged() { resolveTimer.restart() }
  }

  // An idle EasyEffects resolves through its configured output, which changes without
  // touching the graph.
  FileView {
    path: (Quickshell.env("XDG_CONFIG_HOME") || (Quickshell.env("HOME") + "/.config")) + "/easyeffects/db/easyeffectsrc"
    watchChanges: true
    printErrors: false
    onFileChanged: resolveTimer.restart()
  }

  Timer {
    id: resolveTimer
    interval: 500
    onTriggered: root.resolveVolumeSink()
  }

  // --- output ------------------------------------------------------------------------------

  readonly property bool hasSink: !!(root.volumeSink && root.volumeSink.audio)
  readonly property real volume: root.hasSink ? root.volumeSink.audio.volume : 0
  readonly property bool muted: root.hasSink && root.volumeSink.audio.muted === true
  readonly property string sinkName: root.sink ? root.nodeLabel(root.sink) : ""
  readonly property bool headphones: Model.isHeadphones(root.sink)

  function clamp01(v) {
    return Math.max(0, Math.min(1, Number(v) || 0))
  }

  function setVolume(v) {
    if (root.hasSink) root.volumeSink.audio.volume = root.clamp01(v)
  }

  function setMuted(on) {
    if (root.hasSink) root.volumeSink.audio.muted = !!on
  }

  function toggleMute() {
    if (root.hasSink) root.volumeSink.audio.muted = !root.volumeSink.audio.muted
  }

  // --- input -------------------------------------------------------------------------------

  // A virtual default source has no PwNode.audio; its level goes through wpctl.
  readonly property bool sourceViaWpctl: !!root.source && !root.source.audio
  property bool wpKnown: false
  property real wpVolume: 0
  property bool wpMuted: false
  property bool wpBusy: false
  property var wpPending: null

  readonly property bool hasSource: !!(root.source && root.source.audio) || (root.sourceViaWpctl && root.wpKnown)
  readonly property bool sourceLevelKnown: !root.sourceViaWpctl || root.wpKnown
  readonly property real sourceVolume: root.sourceViaWpctl ? root.wpVolume : (root.source && root.source.audio ? root.source.audio.volume : 0)
  readonly property bool sourceMuted: root.sourceViaWpctl ? root.wpMuted : !!(root.source && root.source.audio && root.source.audio.muted === true)
  readonly property string sourceName: root.source ? root.nodeLabel(root.source) : ""
  // The node a peak meter can watch (Quickshell's monitor takes typed nodes only).
  readonly property var sourcePeakNode: root.sourceViaWpctl ? null : root.source

  onSourceViaWpctlChanged: root.readWpctl()
  onSourceChanged: root.readWpctl()

  function readWpctl() {
    root.wpKnown = false
    if (!root.sourceViaWpctl || !Util.has("wpctl")) return
    var id = root.source.id
    Util.capture(["wpctl", "get-volume", String(id)], function(out, code) {
      if (!root.sourceViaWpctl || root.source.id !== id || root.wpPending) return
      var level = Model.parseWpctlVolume(out)
      if (code !== 0 || !level) return
      root.wpVolume = Math.min(1, level.volume)
      root.wpMuted = level.muted
      root.wpKnown = true
    })
  }

  // Writes run one at a time and only the latest is kept, so a drag cannot land late.
  function wpctlWrite(args) {
    root.wpPending = args
    if (root.wpBusy) return
    var next = root.wpPending
    root.wpPending = null
    root.wpBusy = true
    Util.capture(["wpctl"].concat(next), function() {
      root.wpBusy = false
      if (root.wpPending) root.wpctlWrite(root.wpPending)
    })
  }

  // External changes to a virtual source (keys, other apps) show up within a few seconds.
  Timer {
    interval: 3000
    repeat: true
    running: root.sourceViaWpctl && root.watchers > 0
    onTriggered: if (!root.wpBusy) root.readWpctl()
  }

  function setSourceVolume(v) {
    var level = root.clamp01(v)
    if (root.sourceViaWpctl) {
      root.wpVolume = level
      root.wpctlWrite(["set-volume", String(root.source.id), level.toFixed(2)])
    } else if (root.source && root.source.audio) {
      root.source.audio.volume = level
    }
  }

  function setSourceMuted(on) {
    if (root.sourceViaWpctl) {
      if (!root.wpKnown) return
      root.wpMuted = !!on
      root.wpctlWrite(["set-mute", String(root.source.id), on ? "1" : "0"])
    } else if (root.source && root.source.audio) {
      root.source.audio.muted = !!on
    }
  }

  function toggleSourceMute() {
    root.setSourceMuted(!root.sourceMuted)
  }

  // --- both --------------------------------------------------------------------------------

  // On while anything is still audible, so muting one channel does not flip the master.
  readonly property bool anyAudible: (root.hasSink && !root.muted) || (root.hasSource && !root.sourceMuted)

  function toggleAllMuted() {
    var mute = root.anyAudible
    if (root.hasSink) root.setMuted(mute)
    if (root.hasSource) root.setSourceMuted(mute)
  }

  // --- any node ----------------------------------------------------------------------------

  function setNodeVolume(node, v) {
    if (node && node.audio) node.audio.volume = root.clamp01(v)
  }

  function setNodeMuted(node, on) {
    if (node && node.audio) node.audio.muted = !!on
  }

  function toggleNodeMuted(node) {
    if (node && node.audio) node.audio.muted = !node.audio.muted
  }

  function setDefaultSink(node) {
    if (!node) return
    Pipewire.preferredDefaultAudioSink = node
    if (node.id !== undefined && node.name)
      Util.run([root.binDir + "/mercury-audio-set-default", "output", String(node.id), String(node.name)])
  }

  function setDefaultSource(node) {
    if (!node) return
    // Quickshell refuses an untyped node; the script still selects it.
    if (node.audio) Pipewire.preferredDefaultAudioSource = node
    if (node.id !== undefined && node.name)
      Util.run([root.binDir + "/mercury-audio-set-default", "input", String(node.id), String(node.name)])
  }

  // --- labels ------------------------------------------------------------------------------

  function nodeLabel(node) {
    return Model.nodeLabel(node)
  }

  function sinkGlyph(node) {
    return Model.sinkGlyph(node)
  }

  function sourceGlyph(node) {
    return Model.sourceGlyph(node)
  }

  function streamLabel(node) {
    return Model.streamLabel(node, Media.players, root.streams)
  }

  function streamIsActive(node) {
    return Model.streamRepresentsPlayer(node, Media.activePlayer, Media.players, root.streams)
  }

  function volumeName(v, isMuted) {
    return Model.volumeName(v, isMuted)
  }
}
