pragma Singleton

import QtQuick
import Quickshell
import Quickshell.Services.Pipewire

// Default output and input (PipeWire) plus the device and app lists the audio
// panels draw. Volumes are 0 to 1. The OSD and the bar read volume, muted, sinkName
// and sourceMuted: keep those names. Ported from omarchy/shell/plugins/panels/audio.
Singleton {
  id: root

  readonly property var sink: Pipewire.defaultAudioSink
  readonly property var source: Pipewire.defaultAudioSource
  readonly property var nodes: Pipewire.nodes ? Pipewire.nodes.values : []

  // Audio properties of a node are only live while it is bound by a tracker.
  PwObjectTracker { objects: root.nodes }

  readonly property bool hasSink: !!(root.sink && root.sink.audio)
  readonly property bool hasSource: !!(root.source && root.source.audio)
  readonly property real volume: root.hasSink ? root.sink.audio.volume : 0
  readonly property bool muted: root.hasSink && root.sink.audio.muted === true
  readonly property string sinkName: root.nodeLabel(root.sink)
  readonly property real sourceVolume: root.hasSource ? root.source.audio.volume : 0
  readonly property bool sourceMuted: root.hasSource && root.source.audio.muted === true
  readonly property string sourceName: root.nodeLabel(root.source)
  readonly property bool headphones: root.isHeadphones(root.sink)

  // Output devices, input devices (monitors of outputs left out) and app playback streams.
  readonly property var sinks: root.nodes.filter(function(n) {
    return !!n && n.isSink && !n.isStream
  })
  readonly property var sources: root.nodes.filter(function(n) {
    return !!n && !n.isSink && !n.isStream && !!n.audio && String(n.name).indexOf(".monitor") === -1
  })
  readonly property var streams: root.nodes.filter(function(n) {
    return !!n && n.isStream && !n.isSink && root.mediaClass(n).indexOf("Stream/Output") === 0
  })

  function mediaClass(node) {
    return node && node.properties ? String(node.properties["media.class"] || "") : ""
  }

  function nodeLabel(node) {
    if (!node) return ""
    return String(node.description || node.nickname || node.name || "")
  }

  function isHeadphones(node) {
    if (!node) return false
    var text = (String(node.description || "") + " " + String(node.name || "")).toLowerCase()
    return text.indexOf("headphone") !== -1 || text.indexOf("headset") !== -1
  }

  function clamp01(v) {
    return Math.max(0, Math.min(1, Number(v) || 0))
  }

  // Output (default sink).
  function setVolume(v) {
    if (root.hasSink) root.sink.audio.volume = root.clamp01(v)
  }

  function setMuted(on) {
    if (root.hasSink) root.sink.audio.muted = !!on
  }

  function toggleMute() {
    if (root.hasSink) root.sink.audio.muted = !root.sink.audio.muted
  }

  // Input (default source).
  function setSourceVolume(v) {
    if (root.hasSource) root.source.audio.volume = root.clamp01(v)
  }

  function setSourceMuted(on) {
    if (root.hasSource) root.source.audio.muted = !!on
  }

  function toggleSourceMute() {
    if (root.hasSource) root.source.audio.muted = !root.source.audio.muted
  }

  // Any node, e.g. a row in the device or app lists.
  function setNodeVolume(node, v) {
    if (node && node.audio) node.audio.volume = root.clamp01(v)
  }

  function setNodeMuted(node, on) {
    if (node && node.audio) node.audio.muted = !!on
  }

  function setDefaultSink(node) {
    if (node) Pipewire.preferredDefaultAudioSink = node
  }

  function setDefaultSource(node) {
    if (node && node.audio) Pipewire.preferredDefaultAudioSource = node
  }
}
