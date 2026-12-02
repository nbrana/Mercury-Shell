import QtQuick
import qs.Commons
import qs.Services

// Title of the focused window, hidden when there is none. Port of
// omarchy/shell/plugins/bar/widgets/ActiveWindow.qml; the title comes from niri
// (Niri.focusedWindow) rather than Hyprland's toplevel manager.
Item {
  id: root

  // The owning PanelWindow (Bar.qml). Set by WidgetSlot.
  property var bar: null

  readonly property string title: {
    var w = Niri.focusedWindow
    if (!w) return ""
    return String(w.title || w.appId || "")
  }

  visible: title !== ""
  implicitWidth: visible ? Math.min(360, label.implicitWidth) : 0
  implicitHeight: bar ? bar.height : 24
  width: implicitWidth

  Text {
    id: label
    anchors.verticalCenter: parent.verticalCenter
    anchors.left: parent.left
    width: Math.min(360, implicitWidth)
    text: root.title
    textFormat: Text.PlainText
    color: Theme.muted
    font.family: Theme.fontFamily
    font.pixelSize: Theme.fontSize
    elide: Text.ElideRight
  }
}
