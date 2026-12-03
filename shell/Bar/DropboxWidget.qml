// Dropbox chip (Omarchy's Dropbox widget). Shown only when dropbox-cli is installed
// (Install > Service adds it) and the panel (id "dropbox", panels/DropboxPanel.qml, built
// by the panels-net area) loaded and does not report `available: false`. Left click opens
// the panel. The glyph dims while the panel reports `active: false` (daemon not running).

import QtQuick
import qs.Commons
import "Glyphs.js" as Glyphs

StatusButton {
  id: root

  panelId: "dropbox"
  panelSource: Util.has("dropbox-cli") ? "panels/DropboxPanel.qml" : ""
  shown: Util.has("dropbox-cli") && !!root.panel && root.panel.available !== false
  glyph: Glyphs.DROPBOX
  glyphColor: root.panel && root.panel.active === false ? Theme.muted : Theme.foreground
  tooltipText: root.panel && root.panel.statusText ? String(root.panel.statusText) : "Dropbox"
}
