import QtQuick
import Quickshell
import qs.Commons
import "panels"
import "Glyphs.js" as Glyphs

// Agents chip: a robot glyph, lit urgent when a limit is nearly used up. Its records
// are the JSON files omarchy-agent-usage-update writes to
// $XDG_STATE_HOME/omarchy/agents/usage/ (one per agent). This shell reads them and
// does not write them: without Omarchy's collectors (omarchy/bin/omarchy-agent-usage-*)
// the directory stays empty and the panel says so. Read every 60 seconds.
StatusButton {
  id: root

  // The usage directory, read by the one script below.
  readonly property string usageDir: (Quickshell.env("XDG_STATE_HOME") || Quickshell.env("HOME") + "/.local/state")
    + "/omarchy/agents/usage"

  // Ready records, parsed. Each is one agent: name, tierLabel, accountName, limits
  // [{ label, percent, resetsAt }], usageStatusText, todayTotalTokens, totalPrompts...
  property var records: []
  readonly property bool nearLimit: root.records.some(function(r) {
    return (r.limits || []).some(function(l) { return (Number(l.percent) || 0) >= 95 })
  })

  panelId: "agents"
  glyph: Glyphs.ROBOT
  glyphColor: root.nearLimit ? Theme.urgent : Theme.foreground

  // Prints each *.json in the directory on one line (JSON strings hold no raw newlines).
  function read() {
    Util.capture(["sh", "-c",
      "for f in \"$1\"/*.json; do [ -f \"$f\" ] && tr -d '\\n' < \"$f\" && echo; done; true",
      "sh", root.usageDir], function(out) {
      root.records = root.parse(out)
    })
  }

  function parse(out) {
    var list = []
    var lines = String(out).split("\n")
    for (var i = 0; i < lines.length; i++) {
      var line = lines[i].trim()
      if (line === "") continue
      try {
        var r = JSON.parse(line)
        if (r && r.ready === true) list.push(r)
      } catch (e) {
        // A record half-written by the updater is skipped until the next read.
      }
    }
    return list
  }

  Timer {
    interval: 60000
    running: true
    repeat: true
    triggeredOnStart: true
    onTriggered: root.read()
  }

  AgentsPanel {
    bar: root.bar
    anchorItem: root
    records: root.records
  }
}
