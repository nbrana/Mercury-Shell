pragma Singleton

import QtQuick
import Quickshell

// Desktop applications for the menu's apps list and app grid. `entries` holds every
// entry that should show (NoDisplay removed), sorted by name. `search(text)` returns the
// entries where every word of `text` appears in the name, generic name, keywords or id;
// names that start with the first word sort first. `launch(entry)` runs the entry.
Singleton {
  id: root

  // Visible DesktopEntry objects, sorted by name.
  property var entries: []

  Component.onCompleted: refresh()

  Connections {
    target: DesktopEntries

    function onApplicationsChanged() {
      root.refresh()
    }
  }

  function refresh() {
    var all = DesktopEntries.applications.values
    var shown = []
    for (let i = 0; i < all.length; i++) {
      if (!all[i].noDisplay) shown.push(all[i])
    }
    shown.sort(function(a, b) { return String(a.name).localeCompare(String(b.name)) })
    root.entries = shown
  }

  function haystack(entry) {
    var keywords = [].concat(entry.keywords || []).join(" ")
    return [entry.name, entry.genericName, keywords, entry.id].join(" ").toLowerCase()
  }

  function search(text) {
    var words = String(text || "").trim().toLowerCase().split(/\s+/).filter(function(w) { return w !== "" })
    if (words.length === 0) return root.entries

    var hits = []
    root.entries.forEach(function(entry) {
      var fields = haystack(entry)
      var matches = words.every(function(w) { return fields.indexOf(w) >= 0 })
      if (!matches) return
      var name = String(entry.name).toLowerCase()
      var rank = name.indexOf(words[0]) === 0 ? 0 : (name.indexOf(words[0]) >= 0 ? 1 : 2)
      hits.push({ entry: entry, rank: rank })
    })
    hits.sort(function(a, b) { return a.rank - b.rank })
    return hits.map(function(h) { return h.entry })
  }

  // Icon file for an entry, with a generic icon when the entry has none.
  function iconSource(entry) {
    return Quickshell.iconPath(entry.icon || "", "application-x-executable")
  }

  function launch(entry) {
    if (entry) entry.execute()
  }
}
