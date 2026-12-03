import QtQuick
import Quickshell
import qs.Commons
import "panels"
import "Glyphs.js" as Glyphs

// Agents chip: a robot glyph, lit urgent when a usage limit is nearly used up.
// Left click opens the agents panel; right click starts the default agent in a terminal
// (or opens the panel when there is none); middle click refreshes the status.
// Accounts, the default agent and local models come from bin/mercury-agent (status).
// The usage records are the JSON files omarchy-agent-usage-update writes to
// $XDG_STATE_HOME/omarchy/agents/usage/; this shell reads them and does not write them.
StatusButton {
  id: root

  readonly property string agentTool: Quickshell.shellDir + "/../bin/mercury-agent"

  // The usage directory, read by the one script below.
  readonly property string usageDir: (Quickshell.env("XDG_STATE_HOME") || Quickshell.env("HOME") + "/.local/state")
    + "/omarchy/agents/usage"

  // mercury-agent status: { default, agents: [{id, label, installed, accounts}], ollama, models }.
  property var status: ({ default: "", agents: [], ollama: false, models: [] })
  // Ready usage records, parsed. Each is one agent: name, tierLabel, accountName, limits
  // [{ label, percent, resetsAt }], usageStatusText, todayTotalTokens, totalPrompts...
  property var records: []
  readonly property bool nearLimit: root.records.some(function(r) {
    return (r.limits || []).some(function(l) { return (Number(l.percent) || 0) >= 95 })
  })

  panelId: "agents"
  glyph: Glyphs.ROBOT
  glyphColor: root.nearLimit ? Theme.urgent : Theme.foreground
  tooltipText: root.status.default
    ? "Start " + root.defaultLabel() + " (right click)"
    : "Agents (no default agent yet)"

  function defaultLabel() {
    var d = String(root.status.default || "")
    if (d.indexOf("local:") === 0) return d.slice(6)
    for (let i = 0; i < root.status.agents.length; i++) {
      if (root.status.agents[i].id === d) return root.status.agents[i].label
    }
    return d
  }

  // Re-reads the agent status (accounts, default, local models) and the usage records.
  function refresh() {
    Util.capture([root.agentTool, "status"], function(out, code) {
      if (code !== 0) return
      try {
        root.status = JSON.parse(String(out).trim())
      } catch (e) {
        // A status line that did not parse is ignored until the next refresh.
      }
    })
    root.readUsage()
  }

  // Starts the default agent. With no default, the panel opens instead, so the user can choose one.
  function launchDefault() {
    if (!root.status.default) {
      root.openPanel()
      return
    }
    Util.run([root.agentTool, "launch"])
  }

  // Prints each *.json in the directory on one line (JSON strings hold no raw newlines).
  function readUsage() {
    Util.capture(["sh", "-c",
      "for f in \"$1\"/*.json; do [ -f \"$f\" ] && tr -d '\\n' < \"$f\" && echo; done; true",
      "sh", root.usageDir], function(out) {
      root.records = root.parseUsage(out)
    })
  }

  function parseUsage(out) {
    var list = []
    var lines = String(out).split("\n")
    for (let i = 0; i < lines.length; i++) {
      let line = lines[i].trim()
      if (line === "") continue
      try {
        let r = JSON.parse(line)
        if (r && r.ready === true) list.push(r)
      } catch (e) {
        // A record half-written by the updater is skipped until the next read.
      }
    }
    return list
  }

  Component.onCompleted: root.refresh()

  onSecondaryClicked: root.launchDefault()
  onMiddleClicked: root.refresh()
  onPanelOpenChanged: {
    if (root.panelOpen) root.refresh()
  }

  // Accounts and the default agent change only through the panel, which refreshes when it
  // opens; this catches usage records written from outside. It was every minute, two
  // subprocesses per bar each time.
  Timer {
    interval: 300000
    running: true
    repeat: true
    onTriggered: root.refresh()
  }

  AgentsPanel {
    bar: root.bar
    anchorItem: root
    records: root.records
    status: root.status
    agentTool: root.agentTool
    onRefreshRequested: root.refresh()
  }
}
