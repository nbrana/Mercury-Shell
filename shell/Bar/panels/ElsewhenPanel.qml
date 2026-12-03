pragma ComponentBehavior: Bound

import QtQuick
import qs.Commons
import qs.Services
import qs.Ui as Ui
import "."
import "../Glyphs.js" as Glyphs

// Elsewhen world clock panel (id "elsewhen"; port of omarchy/shell/plugins/panels/elsewhen)
// on PanelPopup (Ui.Panel) with keyboard rows.
//   Hero: this machine's time and its city.
//   CITIES: one row per city with the time, day, offset from here, weather and people, and
//     under it the city's day strip (lit hours, a tick at the current hour).
//     Enter on a row sets this machine's time zone to that city (opens a terminal, because
//     the change needs root). Shift+Enter, or a right click, twice removes the city. P edits
//     its people.
//   ADD A CITY: type a name, Enter adds the first match from the bundled catalogue.
//   GLOBE (last): spins to the city under the cursor. Drag to turn it.
// Keys besides the panel's own: a add a city (focus the field), p edit the people of the
// row under the cursor, r refresh the weather.
PanelPopup {
  id: panel

  panelId: "elsewhen"
  implicitWidth: Ui.UiStyle.space(380)

  // Elsewhen owns the data; the chip reads this to decide whether to show.
  readonly property bool available: true
  readonly property var cityRows: Elsewhen.rows
  readonly property var results: Elsewhen.search(addField.text, 8)
  readonly property var globeCities: panel.cityRows.map(function(r) {
    return { label: r.label, latitude: r.latitude, longitude: r.longitude, isLocal: r.isLocal }
  })

  readonly property var emptyRow: ({ index: -1, label: "", zone: "", latitude: 0, longitude: 0, hourNow: 0,
    daylight: [], time: "", day: "", offset: "", isLocal: false, temp: null, code: 113, night: false,
    people: [], hasWeather: false })

  property int peopleIndex: -1
  property int cursorIndex: 0
  // The city whose removal is waiting for a second press (-1 when none).
  property int pendingRemove: -1

  // Label of the city whose people are being edited ("" when none or gone).
  readonly property string peopleCity: {
    var c = Elsewhen.cities[panel.peopleIndex]
    return c ? c.label : ""
  }

  onOpenedChanged: {
    if (!panel.opened) {
      panel.peopleIndex = -1
      panel.pendingRemove = -1
      addField.text = ""
    } else {
      Elsewhen.refreshWeather()
      panel.spinToLocal()
    }
  }

  // Refresh the weather (the chip's right and middle clicks, and the r key).
  function refresh() {
    Elsewhen.refreshWeather()
  }

  function spinToLocal() {
    for (let i = 0; i < panel.cityRows.length; i++) {
      let r = panel.cityRows[i]
      if (r.isLocal) {
        globe.spinTo(r.latitude, r.longitude)
        return
      }
    }
  }

  onTextKey: (text, modifiers) => {
    if (text === "a" || text === "A") addField.forceActiveFocus()
    else if (text === "r" || text === "R") panel.refresh()
    else if (text === "p" || text === "P") panel.editPeople(panel.cursorIndex)
  }

  function editPeople(index) {
    if (index < 0 || index >= Elsewhen.cities.length) return
    panel.peopleIndex = index
    peopleField.text = (Elsewhen.cities[index].people || []).join(", ")
    Qt.callLater(function() { peopleField.forceActiveFocus() })
  }

  function stopPeople() {
    panel.peopleIndex = -1
    peopleField.text = ""
  }

  // Two presses remove a city: the first arms it, the second (on the same row) removes it.
  function requestRemove(index) {
    if (panel.pendingRemove === index) {
      panel.pendingRemove = -1
      Elsewhen.removeCity(index)
    } else {
      panel.pendingRemove = index
    }
  }

  function addFirst() {
    if (panel.results.length === 0) return
    Elsewhen.addCity(panel.results[0])
    addField.text = ""
  }

  Ui.PanelHero {
    width: parent.width
    glyph: Glyphs.WORLD
    title: Elsewhen.localLabel
    meta: Elsewhen.localZone.replace(/_/g, " ")
    detail: Elsewhen.localZone
    trailingControl: Component {
      Ui.PanelActionButton {
        iconText: ""
        tooltipText: "Refresh the weather (r)"
        spinning: Elsewhen.weatherLoading
        panelFocusable: true
        onClicked: panel.refresh()
      }
    }
  }

  Ui.SectionHeader {
    text: "CITIES"
  }

  // Delegates are keyed by position (an integer model), so the 30 s refresh of the rows
  // updates them in place and keeps the keyboard cursor where it is.
  Repeater {
    model: Elsewhen.cities.length

    delegate: Column {
      id: cityBlock
      required property int index
      readonly property var row: panel.cityRows[cityBlock.index] || panel.emptyRow
      width: panel.contentArea.width
      spacing: Ui.UiStyle.gapSm

      Ui.PanelRow {
        id: cityRow
        width: parent.width
        glyph: cityBlock.row.hasWeather
          ? Glyphs.weather(cityBlock.row.code, cityBlock.row.night)
          : Glyphs.WORLD
        text: cityBlock.row.label
        detail: panel.pendingRemove === cityBlock.row.index
          ? "Press Shift+Enter again to remove " + cityBlock.row.label
          : [cityBlock.row.day, cityBlock.row.offset, cityBlock.row.isLocal ? "this machine" : ""]
              .filter(function(s) { return s !== "" }).join("  ·  ")
            + (cityBlock.row.hasWeather ? "  ·  " + cityBlock.row.temp + "°" + Weather.unit : "")
            + (cityBlock.row.people.length > 0 ? "\nwith " + cityBlock.row.people.join(", ") : "")
        trailing: cityBlock.row.time
        onActivated: {
          panel.pendingRemove = -1
          if (cityBlock.row.isLocal) return
          Elsewhen.makeLocal(cityBlock.row.index)
        }
        onSecondaryActivated: panel.requestRemove(cityBlock.row.index)
        onHasCursorChanged: {
          if (!hasCursor) return
          panel.cursorIndex = cityBlock.row.index
          if (panel.pendingRemove !== cityBlock.row.index) panel.pendingRemove = -1
          globe.spinTo(cityBlock.row.latitude, cityBlock.row.longitude)
        }
      }

      ElsewhenDaylightStrip {
        width: parent.width
        daylight: cityBlock.row.daylight
        hourNow: cityBlock.row.hourNow
      }
    }
  }

  Text {
    visible: panel.cityRows.length === 0
    width: parent.width
    wrapMode: Text.WordWrap
    text: "No cities yet. Add one below."
    color: Theme.muted
    font.family: Theme.fontFamily
    font.pixelSize: Ui.UiStyle.fontSmall
  }

  Text {
    visible: !Util.has("xdg-terminal-exec") && panel.cityRows.length > 0
    width: parent.width
    wrapMode: Text.WordWrap
    text: "Install xdg-terminal-exec to set this machine's time zone from here."
    color: Theme.warning
    font.family: Theme.fontFamily
    font.pixelSize: Ui.UiStyle.fontSmall
  }

  // --- people ----------------------------------------------------------------------

  Ui.TextField {
    id: peopleField
    visible: panel.peopleIndex >= 0 && panel.peopleCity !== ""
    width: parent.width
    placeholderText: "People in " + panel.peopleCity + " (comma separated)"
    onAccepted: {
      Elsewhen.setPeople(panel.peopleIndex, peopleField.text)
      panel.stopPeople()
    }
    Keys.onEscapePressed: (event) => {
      panel.stopPeople()
      event.accepted = true
    }
  }

  // --- add ---------------------------------------------------------------------------

  Ui.SectionHeader {
    text: "ADD A CITY"
  }

  Ui.TextField {
    id: addField
    width: parent.width
    placeholderText: "Search for a city (a)"
    onAccepted: panel.addFirst()
    Keys.onEscapePressed: (event) => {
      addField.text = ""
      event.accepted = false
    }
  }

  Repeater {
    model: panel.results

    delegate: Ui.PanelRow {
      id: resultRow
      required property var modelData
      width: panel.contentArea.width
      glyph: Glyphs.WORLD
      text: resultRow.modelData.label
      detail: resultRow.modelData.zone.replace(/_/g, " ")
      onActivated: {
        Elsewhen.addCity(resultRow.modelData)
        addField.text = ""
      }
    }
  }

  // --- globe ---------------------------------------------------------------------------

  Ui.SectionHeader {
    text: "GLOBE"
  }

  ElsewhenGlobe {
    id: globe
    width: parent.width
    cities: panel.globeCities
    sun: Elsewhen.sun
  }
}
