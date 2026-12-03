import QtQuick
import QtMultimedia

// A looping, muted video wallpaper for Overlays/BackgroundScreen.qml. Kept in its own file
// because QtMultimedia (Arch package qt6-multimedia) is optional: when the import fails,
// the Loader that loads this reports an error and the background shows a still frame.
// API: source (url), playing (pause while hidden), ready (a frame is up), failed.
Item {
  id: root

  property url source: ""
  property bool playing: true
  readonly property bool ready: player.playbackState === MediaPlayer.PlayingState && player.hasVideo
  readonly property bool failed: player.error !== MediaPlayer.NoError

  MediaPlayer {
    id: player
    source: root.source
    loops: MediaPlayer.Infinite
    videoOutput: output
    audioOutput: null
    onSourceChanged: if (root.playing) player.play()
  }

  VideoOutput {
    id: output
    anchors.fill: parent
    fillMode: VideoOutput.PreserveAspectCrop
  }

  onPlayingChanged: root.playing ? player.play() : player.pause()
  Component.onCompleted: if (root.playing) player.play()
}
