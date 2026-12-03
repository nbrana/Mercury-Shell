// The menu button at the left of the bar (Omarchy's menu widget). Left click toggles
// the Mercury menu, the tree from menu.json (Menu.qml's toggleTree(), as Super+Space);
// right click opens a new terminal. Super+Alt+Space is the app grid.

import QtQuick
import qs.Commons
import "Glyphs.js" as Glyphs

StatusButton {
  id: root

  glyph: Glyphs.MENU
  glyphColor: Theme.accent
  tooltipText: "Menu (right click: terminal)"

  onPrimaryClicked: {
    if (root.bar && root.bar.launcherWindow) root.bar.launcherWindow.toggleTree()
  }
  onSecondaryClicked: Util.run(["xdg-terminal-exec"])
}
