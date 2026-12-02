pragma ComponentBehavior: Bound

import QtQuick
import qs.Commons
import qs.Services
import "../Glyphs.js" as Glyphs

// Weather panel: current conditions and a three-day forecast from the Weather
// service. The place comes from Config `weather.location`, or from IP detection.
// Port of omarchy/shell/plugins/panels/weather (current conditions and forecast).
PanelPopup {
  id: panel

  panelId: "weather"
  title: Weather.location !== "" ? Weather.location : "Weather"

  ItemRow {
    visible: Weather.ready
    width: parent.width
    glyph: Glyphs.weather(Weather.code, Weather.night)
    text: Weather.temp + "°" + Weather.unit + "  " + Weather.condition
    detail: "Feels like " + Weather.feelsLike + "°" + Weather.unit
  }

  ItemRow {
    visible: Weather.ready
    width: parent.width
    text: "Wind"
    trailing: Weather.wind
  }

  ItemRow {
    visible: Weather.ready
    width: parent.width
    text: "Humidity"
    trailing: Weather.humidity
  }

  Repeater {
    model: Weather.forecast

    delegate: ItemRow {
      required property var modelData

      width: parent.width
      glyph: Glyphs.weather(modelData.code, false)
      text: modelData.dayName
      trailing: modelData.max + "° / " + modelData.min + "°"
    }
  }

  Text {
    visible: !Weather.ready
    width: parent.width
    wrapMode: Text.WordWrap
    text: Weather.error !== "" ? Weather.error : "Fetching the weather..."
    color: Theme.muted
    font.family: Theme.fontFamily
    font.pixelSize: Theme.fontSize - 1
  }

  Text {
    visible: Weather.updatedAt !== null
    width: parent.width
    text: Weather.updatedAt ? "Updated " + Qt.formatTime(Weather.updatedAt, "HH:mm") : ""
    color: Theme.muted
    font.family: Theme.fontFamily
    font.pixelSize: Theme.fontSize - 2
  }
}
