import QtQuick
import qs.Services
import "panels"
import "Glyphs.js" as Glyphs

// Weather chip: the condition glyph and the temperature. Left click opens the panel.
StatusButton {
  id: root

  panelId: "weather"
  glyph: Glyphs.weather(Weather.code, Weather.night)
  text: Weather.ready ? Weather.temp + "°" + Weather.unit : "--"

  WeatherPanel {
    bar: root.bar
    anchorItem: root
  }
}
