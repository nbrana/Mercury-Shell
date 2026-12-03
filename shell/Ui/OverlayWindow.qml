import QtQuick
import Quickshell
import Quickshell.Wayland
import qs.Services

// Full-screen layer-shell overlay that opens on the focused monitor (Niri.focusedScreen,
// latched at open so it does not jump when focus moves while it is up). When niri has
// not reported a focused output yet, the compositor picks the output.
// API: shown (drive this, not visible), shownLayer (WlrLayer.Overlay),
//   shownKeyboardFocus (WlrKeyboardFocus.Exclusive), layerNamespace ("mercury-overlay"),
//   followFocus (false: true re-targets to the newly focused monitor while shown),
//   targetScreen (read-only), and everything PanelWindow has. Children are the content;
//   the window is transparent, so draw your own scrim.
// If its output disappears while shown, it remaps on the focused one.
PanelWindow {
  id: window

  property bool shown: false
  property int shownLayer: WlrLayer.Overlay
  property int shownKeyboardFocus: WlrKeyboardFocus.Exclusive
  property string layerNamespace: "mercury-overlay"
  property bool followFocus: false

  property var targetScreen: null
  property bool mapped: false

  function retarget() {
    window.mapped = false
    window.targetScreen = Niri.focusedScreen
    Qt.callLater(function() {
      if (window.shown) window.mapped = true
    })
  }

  onShownChanged: {
    if (window.shown) window.retarget()
    else window.mapped = false
  }

  Connections {
    target: Niri
    function onFocusedOutputChanged() {
      if (window.shown && window.followFocus && Niri.focusedScreen && Niri.focusedScreen !== window.targetScreen) window.retarget()
    }
  }

  Connections {
    target: Quickshell
    function onScreensChanged() {
      if (!window.shown || !window.targetScreen) return
      if (Quickshell.screens.indexOf(window.targetScreen) < 0) window.retarget()
    }
  }

  screen: window.targetScreen
  visible: window.shown && window.mapped
  anchors {
    top: true
    bottom: true
    left: true
    right: true
  }
  color: "transparent"
  exclusionMode: ExclusionMode.Ignore
  WlrLayershell.namespace: window.layerNamespace
  WlrLayershell.layer: window.shownLayer
  WlrLayershell.keyboardFocus: window.shown ? window.shownKeyboardFocus : WlrKeyboardFocus.None
}
