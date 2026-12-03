// Webcam tuning chip (Omarchy's camera widget). Shown only when a tuned camera relay is
// set up: ~/.config/mercury/camera-relay.env exists and is not empty. When the camera
// panel (id "camera", panels/CameraPanel.qml, built by the panels-system area) is loaded
// and has `available` and `cameraActive`, those decide instead: the chip shows while the
// relay is available and the camera streams, or while the panel is open (as in Omarchy).
// Left click opens the panel.

import QtQuick
import Quickshell
import Quickshell.Io
import qs.Commons
import "Glyphs.js" as Glyphs

StatusButton {
  id: root

  readonly property string configHome: Quickshell.env("XDG_CONFIG_HOME") || (Quickshell.env("HOME") + "/.config")
  property bool relayConfigured: false

  readonly property bool available: root.panel && root.panel.available !== undefined
    ? root.panel.available === true
    : root.relayConfigured
  readonly property bool streaming: root.panel && root.panel.cameraActive !== undefined
    ? root.panel.cameraActive === true
    : true

  panelId: "camera"
  panelSource: root.relayConfigured ? "panels/CameraPanel.qml" : ""
  shown: root.available && (root.streaming || root.panelOpen)
  glyph: Glyphs.CAMERA
  highlighted: root.panel && root.panel.cameraActive === true
  tooltipText: "Camera tuning"

  FileView {
    path: root.configHome + "/mercury/camera-relay.env"
    watchChanges: true
    printErrors: false
    onFileChanged: reload()
    onLoaded: root.relayConfigured = String(text() || "").trim() !== ""
    onLoadFailed: root.relayConfigured = false
  }
}
