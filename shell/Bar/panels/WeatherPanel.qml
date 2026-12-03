pragma ComponentBehavior: Bound

import QtQuick
import qs.Commons
import qs.Services
import qs.Ui as Ui
import "."
import "../Glyphs.js" as Glyphs

// Weather panel (port of omarchy/shell/plugins/panels/weather on Mercury's Ui.Panel).
//   Hero: the condition glyph (day or night), temperature, condition and place.
//   Feels like, wind, humidity, sunrise and sunset; then the next days' forecast.
//   LOCATION: the place in use ("auto" when found by IP). "Change location" opens a search
//     field: typing looks places up with Open-Meteo's geocoder (debounced); Enter or a
//     click picks one, and it is saved to Config weather.location. "Use my location" goes
//     back to IP auto-location.
//   UNITS: Auto (by country, then locale), Metric or Imperial (Config weather.units).
//   Buttons: refresh, and send the full forecast as a notification.
// Keys besides the panel's own: e edit the location, r refresh, n notify the forecast.
// The bar chip's right click sends the forecast as a notification, middle click refreshes.
PanelPopup {
  id: panel

  panelId: "weather"
  implicitWidth: Ui.UiStyle.space(360)

  readonly property string glyphRefresh: ""
  readonly property string glyphBell: ""
  readonly property string glyphPin: ""
  readonly property string glyphCrosshair: "󰒩"
  readonly property string glyphSunrise: ""
  readonly property string glyphSunset: ""

  property bool editing: false
  property var suggestions: []
  property bool searching: false
  property string lastQuery: ""

  onOpenedChanged: {
    if (!panel.opened) panel.stopEditing()
    else if (!Weather.ready && !Weather.loading) Weather.refresh()
  }

  function startEditing() {
    panel.editing = true
    panel.suggestions = []
    placeField.text = ""
    Qt.callLater(function() { placeField.forceActiveFocus() })
  }

  function stopEditing() {
    panel.editing = false
    panel.suggestions = []
    panel.searching = false
    placeField.text = ""
  }

  function pick(place) {
    if (!place) return
    Weather.setLocation(place)
    panel.stopEditing()
  }

  function search() {
    var q = placeField.text.trim()
    panel.lastQuery = q
    if (q.length < 2) {
      panel.suggestions = []
      return
    }
    panel.searching = true
    Weather.searchPlaces(q, function(results) {
      if (q !== panel.lastQuery) return
      panel.searching = false
      panel.suggestions = results
    })
  }

  Timer {
    id: searchDelay
    interval: 350
    onTriggered: panel.search()
  }

  onTextKey: (text, modifiers) => {
    if (text === "e") panel.startEditing()
    else if (text === "r") Weather.refresh()
    else if (text === "n") Weather.notifyForecast()
  }

  function timeText(d) {
    return d ? Qt.formatTime(d, Qt.locale().timeFormat(Locale.ShortFormat)) : "--"
  }

  // --- hero -------------------------------------------------------------------------

  Ui.PanelHero {
    width: parent.width
    glyph: Glyphs.weather(Weather.code, Weather.night)
    iconOpacity: Weather.ready ? 1 : 0.5
    title: Weather.ready ? Weather.temp + "°" + Weather.unit + "  " + Weather.condition
      : (Weather.loading ? "Fetching the weather..." : (Weather.error || "No weather yet"))
    meta: Weather.location !== "" ? Weather.location : (Weather.autoLocated ? "Your location" : "")
    detail: Weather.autoLocated ? "auto" : ""
    trailingControl: Component {
      Row {
        spacing: Ui.UiStyle.gapSm

        Ui.PanelActionButton {
          iconText: panel.glyphBell
          tooltipText: "Forecast as a notification (n)"
          visible: Weather.ready && Util.has("notify-send")
          panelFocusable: true
          onClicked: Weather.notifyForecast()
        }

        Ui.PanelActionButton {
          iconText: panel.glyphRefresh
          tooltipText: "Refresh (r)"
          spinning: Weather.loading
          panelFocusable: true
          onClicked: Weather.refresh()
        }
      }
    }
  }

  Text {
    visible: Weather.ready && Weather.error !== ""
    width: parent.width
    wrapMode: Text.WordWrap
    text: Weather.error + " (showing the last report)"
    color: Theme.warning
    font.family: Theme.fontFamily
    font.pixelSize: Ui.UiStyle.fontSmall
  }

  component Stat: Column {
    property string label: ""
    property string value: ""
    width: (panel.contentArea.width - Ui.UiStyle.gapMd * 2) / 3
    Text {
      text: parent.label
      color: Theme.muted
      font.family: Theme.fontFamily
      font.pixelSize: Ui.UiStyle.fontSmall
    }
    Text {
      width: parent.width
      text: parent.value
      elide: Text.ElideRight
      color: Theme.foreground
      font.family: Theme.fontFamily
      font.pixelSize: Ui.UiStyle.fontBody
    }
  }

  Grid {
    visible: Weather.ready
    width: parent.width
    columns: 3
    columnSpacing: Ui.UiStyle.gapMd
    rowSpacing: Ui.UiStyle.gapSm

    Stat {
      label: "Feels like"
      value: Weather.feelsLike + "°" + Weather.unit
    }
    Stat {
      label: "Wind"
      value: Weather.wind
    }
    Stat {
      label: "Humidity"
      value: Weather.humidity
    }
    Stat {
      label: panel.glyphSunrise + " Sunrise"
      value: panel.timeText(Weather.sunrise)
    }
    Stat {
      label: panel.glyphSunset + " Sunset"
      value: panel.timeText(Weather.sunset)
    }
    Stat {
      label: "Updated"
      value: panel.timeText(Weather.updatedAt)
    }
  }

  // --- forecast -----------------------------------------------------------------------

  Ui.Separator {
    visible: Weather.forecast.length > 1
    width: parent.width
  }

  Ui.SectionHeader {
    visible: Weather.forecast.length > 1
    text: "FORECAST"
  }

  Repeater {
    model: Weather.forecast.slice(1)

    delegate: Item {
      id: day
      required property var modelData
      width: panel.contentArea.width
      height: Ui.UiStyle.rowHeight - 4

      Text {
        id: dayGlyph
        anchors.left: parent.left
        anchors.verticalCenter: parent.verticalCenter
        width: Ui.UiStyle.space(24)
        text: Glyphs.weather(day.modelData.code, false)
        color: Theme.foreground
        font.family: Theme.iconFamily
        font.pixelSize: Ui.UiStyle.iconSize
      }

      Text {
        anchors.left: dayGlyph.right
        anchors.leftMargin: Ui.UiStyle.gapSm
        anchors.right: temps.left
        anchors.rightMargin: Ui.UiStyle.gapSm
        anchors.verticalCenter: parent.verticalCenter
        elide: Text.ElideRight
        text: day.modelData.dayName + "  " + day.modelData.condition
          + (day.modelData.rainChance > 0 ? "  " + day.modelData.rainChance + "%" : "")
        color: Theme.foreground
        font.family: Theme.fontFamily
        font.pixelSize: Ui.UiStyle.fontBody
      }

      Text {
        id: temps
        anchors.right: parent.right
        anchors.verticalCenter: parent.verticalCenter
        text: day.modelData.max + "° / " + day.modelData.min + "°"
        color: Theme.muted
        font.family: Theme.fontFamily
        font.pixelSize: Ui.UiStyle.fontBody
      }
    }
  }

  // --- location -----------------------------------------------------------------------

  Ui.Separator {
    width: parent.width
  }

  Ui.SectionHeader {
    text: "LOCATION"
  }

  ItemRow {
    visible: !panel.editing
    width: parent.width
    glyph: panel.glyphPin
    text: Weather.location !== "" ? Weather.location : "Not set"
    detail: (Weather.autoLocated ? "Found by your IP address. " : "") + "Enter (or e) changes it"
    onActivated: panel.startEditing()
  }

  Ui.TextField {
    id: placeField
    visible: panel.editing
    width: parent.width
    placeholderText: "Search for a city"
    onTextChanged: searchDelay.restart()
    onAccepted: {
      if (panel.suggestions.length > 0) panel.pick(panel.suggestions[0])
      else {
        searchDelay.stop()
        panel.search()
      }
    }
    Keys.onDownPressed: (event) => {
      panel.moveCursor(1)
      event.accepted = true
    }
    Keys.onEscapePressed: (event) => {
      panel.stopEditing()
      event.accepted = false
    }
  }

  Text {
    visible: panel.editing && (panel.searching || (placeField.text.trim().length >= 2 && panel.suggestions.length === 0))
    text: panel.searching ? "Searching..." : "No places found"
    color: Theme.muted
    font.family: Theme.fontFamily
    font.pixelSize: Ui.UiStyle.fontSmall
  }

  Repeater {
    model: panel.editing ? panel.suggestions : []

    delegate: ItemRow {
      required property var modelData
      width: panel.contentArea.width
      glyph: panel.glyphPin
      text: modelData.name
      detail: modelData.description
      onActivated: panel.pick(modelData)
    }
  }

  ItemRow {
    visible: panel.editing || !Weather.autoLocated
    width: parent.width
    glyph: panel.glyphCrosshair
    text: "Use my location"
    detail: "Locate by IP address"
    onActivated: {
      Weather.clearLocation()
      Weather.relocate()
      panel.stopEditing()
    }
  }

  Ui.SectionHeader {
    text: "UNITS"
  }

  Ui.ButtonGroup {
    options: [
      { value: "", label: "Auto", tooltip: "By the place's country, then your locale" },
      { value: "metric", label: "°C, km/h" },
      { value: "imperial", label: "°F, mph" }
    ]
    value: Weather.unitsSetting === "metric" || Weather.unitsSetting === "imperial" ? Weather.unitsSetting : ""
    onChanged: (v) => {
      if (v === "") Config.unset("weather.units")
      else Config.set("weather.units", v)
    }
  }
}
