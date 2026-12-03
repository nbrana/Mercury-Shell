// Weather chip: the condition glyph and the temperature (Omarchy's weather widget).
// Left click opens the forecast panel, right click sends the full weather as a
// notification (notify-send), middle click refreshes. Vertical bars show the glyph
// with the temperature under it.

import QtQuick
import qs.Services
import qs.Commons
import "Glyphs.js" as Glyphs

StatusButton {
  id: root

  panelId: "weather"
  panelSource: "panels/WeatherPanel.qml"
  glyph: Glyphs.weather(Weather.code, Weather.night)
  text: Weather.ready ? Weather.temp + "°" + Weather.unit : "--"
  verticalText: Weather.ready ? Weather.temp + "°" : ""
  tooltipText: Weather.ready ? Weather.condition + (Weather.location ? " in " + Weather.location : "") : (Weather.error || "")

  // The whole report as notification text.
  function report() {
    if (!Weather.ready) return Weather.error !== "" ? Weather.error : "Fetching the weather..."
    var lines = [
      Weather.temp + "°" + Weather.unit + "  " + Weather.condition + " (feels like " + Weather.feelsLike + "°" + Weather.unit + ")",
      "Wind " + Weather.wind + ", humidity " + Weather.humidity
    ]
    var days = Weather.forecast || []
    for (let i = 0; i < days.length; i++)
      lines.push(days[i].dayName + ": " + days[i].max + "° / " + days[i].min + "°")
    return lines.join("\n")
  }

  onSecondaryClicked: {
    if (!Util.has("notify-send")) return
    Util.run(["notify-send", "-a", "Weather", Weather.location !== "" ? Weather.location : "Weather", root.report()])
  }
  onMiddleClicked: Weather.refresh()
}
