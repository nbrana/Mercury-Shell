pragma ComponentBehavior: Bound

import QtQuick
import qs.Commons
import "../Glyphs.js" as Glyphs

// Agents panel: one block per agent record (see AgentsWidget.qml): its limit windows
// as bars, its account and plan, and today's and all-time prompt counts.
// Port of omarchy/shell/plugins/agents (display only; the records are written by
// omarchy-agent-usage-update).
PanelPopup {
  id: panel

  // Parsed usage records from AgentsWidget, only the ones that are ready.
  property var records: []

  panelId: "agents"
  title: "Agents"
  implicitWidth: 380

  function resetText(iso) {
    var d = new Date(iso)
    if (isNaN(d.getTime())) return ""
    return "resets " + Qt.formatDateTime(d, "ddd HH:mm")
  }

  function tokens(n) {
    var v = Number(n) || 0
    if (v >= 1e6) return (v / 1e6).toFixed(1) + "M"
    if (v >= 1e3) return (v / 1e3).toFixed(1) + "k"
    return String(v)
  }

  Text {
    visible: panel.records.length === 0
    width: parent.width
    wrapMode: Text.WordWrap
    text: "No agent usage yet. Usage appears here once omarchy-agent-usage-update has written its records."
    color: Theme.muted
    font.family: Theme.fontFamily
    font.pixelSize: Theme.fontSize - 1
  }

  Repeater {
    model: panel.records

    delegate: Column {
      id: agent

      required property var modelData

      width: parent.width
      spacing: 4

      ItemRow {
        width: parent.width
        glyph: Glyphs.ROBOT
        text: String(agent.modelData.name || agent.modelData.id || "")
        detail: [agent.modelData.tierLabel, agent.modelData.accountName].filter(function(s) { return !!s }).join(" · ")
        trailing: agent.modelData.limitsStale === true ? "stale" : ""
      }

      Repeater {
        model: agent.modelData.limits || []

        delegate: Column {
          id: limit
          required property var modelData

          width: agent.width
          spacing: 2

          Slider {
            width: parent.width
            label: String(limit.modelData.label || "")
            value: Math.max(0, Math.min(1, (Number(limit.modelData.percent) || 0) / 100))
          }

          Text {
            visible: !!limit.modelData.resetsAt
            text: panel.resetText(limit.modelData.resetsAt)
            color: Theme.muted
            font.family: Theme.fontFamily
            font.pixelSize: Theme.fontSize - 2
            leftPadding: 8
          }
        }
      }

      Text {
        visible: (agent.modelData.limits || []).length === 0 && !!agent.modelData.usageStatusText
        width: parent.width
        leftPadding: 8
        wrapMode: Text.WordWrap
        text: String(agent.modelData.usageStatusText || "")
        color: Theme.muted
        font.family: Theme.fontFamily
        font.pixelSize: Theme.fontSize - 1
      }

      Text {
        width: parent.width
        leftPadding: 8
        text: "Today " + panel.tokens(agent.modelData.todayTotalTokens) + " tokens, "
          + (Number(agent.modelData.todayPrompts) || 0) + " prompts. All time "
          + (Number(agent.modelData.totalPrompts) || 0) + " prompts."
        color: Theme.muted
        font.family: Theme.fontFamily
        font.pixelSize: Theme.fontSize - 2
        wrapMode: Text.WordWrap
      }
    }
  }
}
