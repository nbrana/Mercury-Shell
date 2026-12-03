pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Effects
import QtQuick.Shapes
import Quickshell
import Quickshell.Wayland
import qs.Commons

// One screen's wallpaper, on the Background layer (Overlays/Background.qml makes one per
// screen and drives them all). Draws:
//   base      the displayed background: a still, or a video through BackgroundVideo.qml
//             (Qt Multimedia); without Qt Multimedia a video shows its still frame
//   incoming  the next still, revealed through a slanted band that opens from the middle
//             as service.revealProgress runs 0 -> 1 (port of Omarchy's background reveal)
// Stills decode at the screen's physical size. A double-click on bare desktop opens the
// background switcher (left button) or the theme switcher (right button).
// API: modelData (the screen), service (the Background scope); readonly incomingReady.
PanelWindow {
  id: panel

  required property var modelData
  property var service: null

  readonly property int decodeWidth: Math.ceil(panel.width * (panel.modelData ? panel.modelData.devicePixelRatio : 1))
  readonly property int decodeHeight: Math.ceil(panel.height * (panel.modelData ? panel.modelData.devicePixelRatio : 1))
  readonly property bool sized: panel.width > 0 && panel.height > 0
  readonly property string displayed: panel.service ? panel.service.displayed : ""
  readonly property string incoming: panel.service ? panel.service.incoming : ""
  readonly property bool displayedVideo: panel.service ? panel.service.isVideo(panel.displayed) : false
  readonly property bool incomingReady: panel.incoming !== "" && incomingFrame.status === Image.Ready
  // The loaded BackgroundVideo, typed loosely: its file may not load at all.
  readonly property var video: videoLoader.item
  readonly property bool baseReady: panel.displayedVideo
    ? (videoLoader.status === Loader.Ready && panel.video && panel.video.ready) || posterImage.status === Image.Ready
    : baseImage.status === Image.Ready
  // Qt Multimedia could not load: the video shows its poster instead.
  readonly property bool videoUnavailable: videoLoader.status === Loader.Error
    || (videoLoader.status === Loader.Ready && panel.video && panel.video.failed)

  function urlFor(path) {
    return panel.service ? panel.service.urlFor(path) : ""
  }

  screen: panel.modelData
  color: Theme.background
  anchors {
    top: true
    bottom: true
    left: true
    right: true
  }
  exclusionMode: ExclusionMode.Ignore
  WlrLayershell.namespace: "mercury-background"
  WlrLayershell.layer: WlrLayer.Background
  WlrLayershell.keyboardFocus: WlrKeyboardFocus.None

  onIncomingReadyChanged: if (panel.incomingReady && panel.service) panel.service.screenReady(panel)
  onBaseReadyChanged: if (panel.baseReady && panel.service) panel.service.baseSettled(panel)
  onVideoUnavailableChanged: if (panel.videoUnavailable && panel.service) panel.service.videoUnavailable()

  Image {
    id: baseImage
    anchors.fill: parent
    visible: !panel.displayedVideo
    source: !panel.displayedVideo && panel.sized ? panel.urlFor(panel.displayed) : ""
    sourceSize.width: panel.decodeWidth
    sourceSize.height: panel.decodeHeight
    fillMode: Image.PreserveAspectCrop
    asynchronous: true
    cache: true
    smooth: true
    onStatusChanged: if (baseImage.status === Image.Error && panel.service) panel.service.loadFailed(panel.displayed)
  }

  Loader {
    id: videoLoader
    anchors.fill: parent
    active: panel.displayedVideo
    source: "BackgroundVideo.qml"
    onLoaded: {
      panel.video.source = panel.urlFor(panel.displayed)
      panel.video.playing = Qt.binding(function() { return panel.visible })
    }
  }

  Connections {
    target: panel
    function onDisplayedChanged() {
      if (panel.video && panel.displayedVideo) panel.video.source = panel.urlFor(panel.displayed)
    }
  }

  // The still frame of a video: behind the player while it starts, alone when it cannot play.
  Image {
    id: posterImage
    anchors.fill: parent
    z: -1
    visible: panel.displayedVideo
    source: panel.displayedVideo && panel.service && panel.service.poster !== "" ? panel.urlFor(panel.service.poster) : ""
    sourceSize.width: panel.decodeWidth
    sourceSize.height: panel.decodeHeight
    fillMode: Image.PreserveAspectCrop
    asynchronous: true
  }

  Item {
    id: incomingLayer
    anchors.fill: parent
    visible: panel.incomingReady
    layer.enabled: panel.incoming !== ""
    layer.smooth: true
    layer.effect: MultiEffect {
      maskEnabled: true
      maskSource: revealMask
      maskThresholdMin: 0.5
      maskSpreadAtMin: 0.02
    }

    Image {
      id: incomingFrame
      anchors.fill: parent
      source: panel.incoming !== "" && panel.sized ? panel.urlFor(panel.incoming) : ""
      sourceSize.width: panel.decodeWidth
      sourceSize.height: panel.decodeHeight
      fillMode: Image.PreserveAspectCrop
      asynchronous: true
      cache: true
      smooth: true
    }
  }

  // A band slanted off vertical that widens from the middle until it covers the screen.
  Item {
    id: revealMask
    anchors.fill: parent
    visible: false
    layer.enabled: panel.incoming !== ""

    readonly property real slant: -0.18
    readonly property real centerTop: width / 2 - slant * height / 2
    readonly property real centerBottom: width / 2 + slant * height / 2
    readonly property real reach: width / 2 + Math.abs(slant) * height / 2 + 4
    readonly property real spread: reach * (panel.service ? panel.service.revealProgress : 1)

    Shape {
      anchors.fill: parent
      antialiasing: true
      preferredRendererType: Shape.CurveRenderer

      ShapePath {
        fillColor: "white"
        strokeColor: "transparent"
        startX: revealMask.centerTop - revealMask.spread
        startY: 0
        PathLine { x: revealMask.centerTop + revealMask.spread; y: 0 }
        PathLine { x: revealMask.centerBottom + revealMask.spread; y: revealMask.height }
        PathLine { x: revealMask.centerBottom - revealMask.spread; y: revealMask.height }
        PathLine { x: revealMask.centerTop - revealMask.spread; y: 0 }
      }
    }
  }

  MouseArea {
    anchors.fill: parent
    acceptedButtons: Qt.LeftButton | Qt.RightButton
    onDoubleClicked: (mouse) => {
      if (!panel.service) return
      if (mouse.button === Qt.RightButton) panel.service.openThemeSwitcher()
      else panel.service.openSwitcher()
    }
  }
}
