import QtQuick
import qs.Commons
import "Glyphs.js" as Glyphs

// The menu button at the left of the bar. A left click toggles the launcher
// (Menu.qml's toggle()). Replaces omarchy/shell/plugins/menu/BarWidget.qml, which
// opened Omarchy's own menu tree.
StatusButton {
  id: root

  glyph: Glyphs.MENU
  glyphColor: Theme.accent

  onPrimaryClicked: {
    if (root.bar && root.bar.launcherWindow) root.bar.launcherWindow.toggle()
  }
}
