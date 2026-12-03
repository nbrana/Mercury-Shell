// The menu button at the left of the bar (Omarchy's menu widget). Left click toggles
// the launcher (Menu.qml's toggle()); right click opens a new terminal.

import QtQuick
import qs.Commons
import "Glyphs.js" as Glyphs

StatusButton {
  id: root

  glyph: Glyphs.MENU
  glyphColor: Theme.accent
  tooltipText: "Menu (right click: terminal)"

  onPrimaryClicked: {
    if (root.bar && root.bar.launcherWindow) root.bar.launcherWindow.toggle()
  }
  onSecondaryClicked: Util.run(["xdg-terminal-exec"])
}
