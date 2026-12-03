pragma ComponentBehavior: Bound

import QtQuick
import qs.Commons
import qs.Ui as Ui
import "../Glyphs.js" as Glyphs

// Agents panel: the agents and their accounts, local ollama models, and the usage records.
// Rows: click an agent to make it the default, right click to start it; click an account to
// use it. Right click or Shift+Enter on an account shows its Rename, Remove and Close buttons
// (Remove asks first); middle click renames it. Every button is keyboard reachable. The field
// at the bottom adds an account to the chosen agent (or renames the one being renamed).
// The state comes from bin/mercury-agent (AgentsWidget.qml's status); every action runs
// through it and then asks the widget to refresh.
// Usage records (Omarchy's omarchy-agent-usage-update, read-only) are still shown when present.
PanelPopup {
  id: panel

  // mercury-agent status (from AgentsWidget) and the usage records (only the ready ones).
  property var status: ({ default: "", agents: [], ollama: false, models: [] })
  property var records: []
  property string agentTool: ""

  // Panel-local state: the last action's output, the account awaiting removal ("agent/name"),
  // the account being renamed, and the agent a new account is added to.
  property string message: ""
  property string pendingRemove: ""
  property string renaming: ""
  property string addAgent: "claude"
  // The account whose action buttons (Rename, Remove, Close) are showing, as "agent/name".
  property string actionKey: ""

  signal refreshRequested()

  panelId: "agents"
  title: "Agents"
  implicitWidth: 380

  readonly property var agentOptions: (panel.status.agents || []).map(function(a) {
    return { value: a.id, label: a.label }
  })

  function keyOf(agent, name) { return agent + "/" + name }

  // Runs mercury-agent with args; its output (stderr too) becomes the message, then the widget refreshes.
  function run(args) {
    panel.message = ""
    Util.capture(["sh", "-c", "out=$(\"$@\" 2>&1); rc=$?; printf '%s' \"$out\"; exit $rc",
      "sh", panel.agentTool].concat(args), function(out, code) {
      var text = String(out).trim()
      panel.message = text !== "" ? text : (code === 0 ? "Done" : "Failed")
      if (code === 0) {
        panel.pendingRemove = ""
        panel.renaming = ""
        nameField.text = ""
      }
      panel.refreshRequested()
    })
  }

  function beginRename(key, name) {
    panel.pendingRemove = ""
    panel.actionKey = ""
    panel.renaming = key
    nameField.text = name
    nameField.forceActiveFocus()
  }

  function cancelRename() {
    panel.renaming = ""
    nameField.text = ""
  }

  function submitName() {
    var name = nameField.text.trim()
    if (name === "") return
    if (panel.renaming !== "") {
      const parts = panel.renaming.split("/")
      panel.run(["account", "rename", parts[0], parts[1], name])
    } else {
      panel.run(["account", "add", panel.addAgent, name])
    }
  }

  // Agents

  Ui.SectionHeader {
    text: "Agents"
    width: parent.width
  }

  Text {
    visible: panel.status.agents.length === 0
    width: parent.width
    wrapMode: Text.WordWrap
    text: "Agents are not set up yet."
    color: Theme.muted
    font.family: Theme.fontFamily
    font.pixelSize: Theme.fontSize - 1
  }

  Repeater {
    model: panel.status.agents

    delegate: Column {
      id: agentBlock

      required property var modelData
      readonly property bool isDefault: panel.status.default === agentBlock.modelData.id

      width: parent.width
      spacing: 2

      ItemRow {
        width: parent.width
        glyph: Glyphs.ROBOT
        text: String(agentBlock.modelData.label || "")
        detail: agentBlock.modelData.installed ? "click: make default · right click: start" : "not installed"
        selected: agentBlock.isDefault
        trailing: agentBlock.isDefault ? "default" : ""
        onActivated: panel.run(["default", agentBlock.modelData.id])
        onSecondaryActivated: {
          if (agentBlock.modelData.installed) Util.run([panel.agentTool, "launch", agentBlock.modelData.id])
        }
      }

      Repeater {
        model: agentBlock.modelData.accounts || []

        delegate: Column {
          id: accountBlock

          required property var modelData
          readonly property string key: panel.keyOf(agentBlock.modelData.id, accountBlock.modelData.name)

          width: agentBlock.width
          spacing: 2

          ItemRow {
            width: parent.width
            glyph: accountBlock.modelData.active ? Glyphs.CHECK : ""
            text: String(accountBlock.modelData.name || "")
            detail: accountBlock.modelData.active ? "in use" : ""
            selected: accountBlock.modelData.active
            onActivated: panel.run(["account", "use", agentBlock.modelData.id, accountBlock.modelData.name])
            // Shift+Enter (keyboard) or right click: show the account's action buttons.
            onSecondaryActivated: {
              panel.pendingRemove = ""
              panel.actionKey = panel.actionKey === accountBlock.key ? "" : accountBlock.key
            }
            // Middle click: rename straight away (the keyboard path is the Rename button below).
            onMiddleActivated: panel.beginRename(accountBlock.key, accountBlock.modelData.name)
          }

          // Action buttons for this account (keyboard path for rename and remove).
          Row {
            visible: panel.actionKey === accountBlock.key && panel.pendingRemove !== accountBlock.key
            width: parent.width
            spacing: 6

            Ui.Button {
              text: "Rename"
              bordered: true
              panelFocusable: true
              onClicked: panel.beginRename(accountBlock.key, accountBlock.modelData.name)
            }

            Ui.Button {
              text: "Remove"
              accent: Theme.urgent
              bordered: true
              panelFocusable: true
              onClicked: {
                panel.actionKey = ""
                panel.pendingRemove = accountBlock.key
              }
            }

            Ui.Button {
              text: "Close"
              bordered: true
              panelFocusable: true
              onClicked: panel.actionKey = ""
            }
          }

          // Inline confirmation for removing this account (the home directory stays on disk).
          Row {
            visible: panel.pendingRemove === accountBlock.key
            width: parent.width
            spacing: 6

            Text {
              text: "Remove " + accountBlock.modelData.name + "?"
              color: Theme.foreground
              font.family: Theme.fontFamily
              font.pixelSize: Theme.fontSize - 1
            }

            Ui.Button {
              text: "Remove"
              accent: Theme.urgent
              bordered: true
              panelFocusable: true
              onClicked: panel.run(["account", "remove", agentBlock.modelData.id, accountBlock.modelData.name])
            }

            Ui.Button {
              text: "Cancel"
              bordered: true
              panelFocusable: true
              onClicked: panel.pendingRemove = ""
            }
          }
        }
      }
    }
  }

  Ui.SectionHeader {
    text: panel.renaming !== "" ? "Rename account" : "Add an account"
    width: parent.width
  }

  Ui.ButtonGroup {
    visible: panel.renaming === "" && panel.agentOptions.length > 0
    width: parent.width
    options: panel.agentOptions
    value: panel.addAgent
    onChanged: panel.addAgent = value
  }

  Ui.TextField {
    id: nameField
    width: parent.width
    placeholderText: panel.renaming !== "" ? "New name for " + panel.renaming.split("/")[1] : "New account name, Enter adds"
    maximumLength: 40
    onAccepted: panel.submitName()
  }

  Row {
    width: parent.width
    spacing: 6

    Ui.Button {
      text: panel.renaming !== "" ? "Rename" : "Add"
      bordered: true
      panelFocusable: true
      onClicked: panel.submitName()
    }

    Ui.Button {
      visible: panel.renaming !== ""
      text: "Cancel"
      bordered: true
      panelFocusable: true
      onClicked: panel.cancelRename()
    }
  }

  // Local models

  Ui.SectionHeader {
    text: "Local models"
    width: parent.width
  }

  Text {
    visible: !panel.status.ollama
    width: parent.width
    wrapMode: Text.WordWrap
    text: "Install ollama to run local models here."
    color: Theme.muted
    font.family: Theme.fontFamily
    font.pixelSize: Theme.fontSize - 1
  }

  Text {
    visible: panel.status.ollama && panel.status.models.length === 0
    width: parent.width
    wrapMode: Text.WordWrap
    text: "No models yet. Pull one with ollama pull, then it appears here."
    color: Theme.muted
    font.family: Theme.fontFamily
    font.pixelSize: Theme.fontSize - 1
  }

  Repeater {
    model: panel.status.models

    delegate: ItemRow {
      id: modelRow

      required property var modelData
      readonly property string localId: "local:" + modelRow.modelData.name

      width: parent.width
      glyph: modelRow.modelData.running ? Glyphs.MEDIA_PAUSE : Glyphs.MEDIA_PLAY
      text: String(modelRow.modelData.name || "")
      detail: modelRow.modelData.running ? "in memory · click to stop" : "stopped · click to start"
      selected: panel.status.default === modelRow.localId
      trailing: panel.status.default === modelRow.localId ? "default" : ""
      onActivated: panel.run(["model", modelRow.modelData.running ? "stop" : "start", modelRow.modelData.name])
      onSecondaryActivated: panel.run(["default", modelRow.localId])
    }
  }

  // The result of the last action, or why it failed.
  Text {
    visible: panel.message !== ""
    width: parent.width
    wrapMode: Text.WordWrap
    text: panel.message
    color: Theme.muted
    font.family: Theme.fontFamily
    font.pixelSize: Theme.fontSize - 2
  }

  // Usage records (read-only, from Omarchy's collectors when present).

  Repeater {
    model: panel.records

    delegate: Column {
      id: usageAgent

      required property var modelData

      width: parent.width
      spacing: 4

      Ui.SectionHeader {
        width: parent.width
        text: "Usage · " + String(usageAgent.modelData.name || usageAgent.modelData.id || "")
      }

      Repeater {
        model: usageAgent.modelData.limits || []

        delegate: Column {
          id: limit

          required property var modelData

          width: usageAgent.width
          spacing: 2

          Ui.Slider {
            width: parent.width
            label: String(limit.modelData.label || "")
            showValue: true
            value: Math.max(0, Math.min(1, (Number(limit.modelData.percent) || 0) / 100))
          }
        }
      }

      Text {
        width: parent.width
        wrapMode: Text.WordWrap
        text: "Today " + (Number(usageAgent.modelData.todayTotalTokens) || 0) + " tokens, "
          + (Number(usageAgent.modelData.todayPrompts) || 0) + " prompts. All time "
          + (Number(usageAgent.modelData.totalPrompts) || 0) + " prompts."
        color: Theme.muted
        font.family: Theme.fontFamily
        font.pixelSize: Theme.fontSize - 2
      }
    }
  }
}
