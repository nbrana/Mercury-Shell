import QtQuick
import qs.Commons
import "Glyphs.js" as Glyphs

// Elsewhen world clock chip (Omarchy's Elsewhen widget). Left click opens the world
// clock panel (id "elsewhen", panels/ElsewhenPanel.qml, built by the panels-net area);
// right or middle click refreshes it (the panel's refresh(), when it has one). Hidden
// when the panel file is missing or the panel reports `available: false`.
StatusButton {
  id: root

  panelId: "elsewhen"
  panelSource: "panels/ElsewhenPanel.qml"
  shown: !!root.panel && root.panel.available !== false
  glyph: Glyphs.WORLD
  tooltipText: "World clock"

  function refresh() {
    if (root.panel && typeof root.panel.refresh === "function") root.panel.refresh()
  }

  onSecondaryClicked: root.refresh()
  onMiddleClicked: root.refresh()
}
