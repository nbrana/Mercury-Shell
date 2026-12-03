import QtQuick
import Quickshell
import Quickshell.Wayland
import qs.Commons

// The outline of where the dock would land while it is dragged (Overlays/Dock.qml): drawn on
// the nearest edge, clear of the bar's edge. Mapped only while `active`, over the whole screen,
// with an empty input region so it never takes the drag.
// API: screen, active, edge (top|bottom|left|right, "" for none), barEdge, thickness and length
// (the dock's short and long sides, in pixels).
PanelWindow {
  id: preview

  property bool active: false
  property string edge: ""
  property string barEdge: "top"
  property int thickness: 0
  property int length: 0

  readonly property bool vertical: preview.edge === "left" || preview.edge === "right"
  readonly property int gap: Theme.radius
  readonly property int barSpace: Theme.barHeight
  readonly property int keepLeft: preview.barEdge === "left" ? preview.barSpace : 0
  readonly property int keepRight: preview.barEdge === "right" ? preview.barSpace : 0
  readonly property int keepTop: preview.barEdge === "top" ? preview.barSpace : 0
  readonly property int keepBottom: preview.barEdge === "bottom" ? preview.barSpace : 0

  visible: preview.active && preview.edge !== ""
  color: "transparent"
  anchors {
    top: true
    bottom: true
    left: true
    right: true
  }
  exclusionMode: ExclusionMode.Ignore
  mask: Region {}
  WlrLayershell.namespace: "mercury-dock-preview"
  WlrLayershell.layer: WlrLayer.Overlay
  WlrLayershell.keyboardFocus: WlrKeyboardFocus.None

  Rectangle {
    id: outline
    width: preview.vertical ? preview.thickness : preview.length
    height: preview.vertical ? preview.length : preview.thickness
    x: preview.edge === "left" ? preview.keepLeft + preview.gap
      : preview.edge === "right" ? preview.width - preview.keepRight - preview.gap - width
      : preview.keepLeft + Math.round((preview.width - preview.keepLeft - preview.keepRight - width) / 2)
    y: preview.edge === "top" ? preview.keepTop + preview.gap
      : preview.edge === "bottom" ? preview.height - preview.keepBottom - preview.gap - height
      : preview.keepTop + Math.round((preview.height - preview.keepTop - preview.keepBottom - height) / 2)
    radius: Theme.radius
    color: Util.alpha(Theme.accent, 0.18)
    border.color: Theme.accent
    border.width: 1
  }
}
