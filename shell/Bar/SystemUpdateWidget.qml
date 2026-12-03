// Pending system updates badge (Omarchy's system-update widget), from Services Updates.
// Shown only while updates are pending. Left click runs mercury-update-run in a terminal
// (xdg-terminal-exec) and re-checks when it finishes; right click checks again now.
// Hidden when checkupdates (pacman-contrib) is missing; the tooltip of the Update menu
// says how to install it. The service owns the `updates` IPC target, not this widget.

import QtQuick
import Quickshell
import qs.Commons
import qs.Services
import "Glyphs.js" as Glyphs

StatusButton {
  id: root

  readonly property string runTool: Quickshell.shellDir + "/../bin/mercury-update-run"

  shown: Updates.available === true && Updates.missing !== true
  glyph: Glyphs.UPDATE
  text: Updates.count > 0 ? String(Updates.count) : ""
  verticalText: Updates.count > 0 ? String(Updates.count) : ""
  glyphColor: Theme.accent
  tooltipText: Updates.count === 1 ? "1 update pending" : Updates.count + " updates pending"

  onPrimaryClicked: {
    // The terminal stays open until Enter, then the badge re-checks.
    Util.run(["xdg-terminal-exec", "--title=System update", "-e", "bash", "-c",
      '"$1"; echo; read -r -p "Press Enter to close " _; qs -c mercury ipc call updates refresh >/dev/null 2>&1',
      "bash", root.runTool])
  }
  onSecondaryClicked: Updates.refresh()
}
