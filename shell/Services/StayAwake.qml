pragma Singleton

import QtQuick
import Quickshell
import Quickshell.Io
import Quickshell.Wayland
import qs.Commons

// Stay awake: while `active`, the screen does not go idle. A 1x1 transparent layer
// surface holds a Wayland idle inhibitor. niri honours it, and Idle's IdleMonitor
// respects it too. State persists in ~/.local/state/mercury/stay-awake ("on" or "off").
Singleton {
  id: root

  property bool active: false
  readonly property string stateDir: Quickshell.env("HOME") + "/.local/state/mercury"
  property bool stateDirReady: false

  function toggle() {
    root.setActive(!root.active)
  }

  function setActive(value) {
    root.active = !!value
    root.persist()
  }

  function persist() {
    var text = root.active ? "on\n" : "off\n"
    if (root.stateDirReady) {
      store.setText(text)
      return
    }
    Util.capture(["mkdir", "-p", root.stateDir], function() {
      root.stateDirReady = true
      store.setText(text)
    })
  }

  FileView {
    id: store
    path: root.stateDir + "/stay-awake"
    printErrors: false
    onLoaded: root.active = text().trim() === "on"
  }

  // Layer surface with no input region and no size to speak of. It must be mapped for
  // the inhibitor to hold, so visibility follows `active`.
  PanelWindow {
    id: inhibitSurface

    implicitWidth: 1
    implicitHeight: 1
    color: "transparent"
    visible: root.active
    anchors {
      top: true
      left: true
    }
    exclusionMode: ExclusionMode.Ignore
    mask: Region {}

    WlrLayershell.namespace: "mercury-stay-awake"
    WlrLayershell.layer: WlrLayer.Background
  }

  IdleInhibitor {
    window: inhibitSurface
    enabled: root.active
  }
}
