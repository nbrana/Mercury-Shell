pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Controls.Basic as T
import qs.Commons

// Searchable multi-select dropdown: the popup has a filter field, an optional refresh
// button and a checkbox list; clicking a row (or Space/Enter on it) toggles it.
// API: label, values (string[]: the selection), options (string[] or
//   [{ value, label?, description? }]), optionsCommand (argv list; stdout is a JSON
//   array when it starts with "[", else one option per non-empty line; re-run on every
//   open and by the refresh button), optionsCommandCwd, placeholderText, emptyText,
//   noSelectionText, triggerLabel, showLabel, rowHeight, popupRowHeight, maxRows (8),
//   hasCursor, popupOpen, resolvedOptions / loadingOptions / optionsError (read-only),
//   open(), close(), toggle(), refreshOptions(), panelFocusable (true), ownerPanel.
// Signals: changed(var values) whenever the selection changes; hovered(bool).
Item {
  id: root

  property string label: ""
  property var values: []
  property var options: []
  property var optionsCommand: []
  property string optionsCommandCwd: ""
  property string placeholderText: "Search"
  property string emptyText: "No options"
  property string noSelectionText: "None selected"
  property string triggerLabel: ""
  property bool showLabel: true
  property int rowHeight: UiStyle.controlHeight
  property int popupRowHeight: UiStyle.popupRowHeight
  property int maxRows: 8
  property bool hasCursor: false
  property bool panelFocusable: true
  property var ownerPanel: null

  property var resolvedOptions: []
  property var commandOptions: []
  property bool loadingOptions: false
  property string optionsError: ""
  property var filtered: []

  readonly property bool popupOpen: popup.opened
  function open() { popup.open() }
  function close() { popup.close() }
  function toggle() { popup.opened ? popup.close() : popup.open() }
  function panelActivate(modifiers) { root.open() }

  signal changed(var values)
  signal hovered(bool isHovered)

  function arrayFrom(v) {
    if (!v || typeof v === "string" || typeof v.length !== "number") return []
    var out = []
    for (let i = 0; i < v.length; i++) out.push(v[i])
    return out
  }
  function normalize(o) {
    if (o && typeof o === "object") {
      return {
        value: String(o.value),
        label: String(o.label !== undefined ? o.label : o.value),
        description: o.description ? String(o.description) : ""
      }
    }
    return { value: String(o), label: String(o), description: "" }
  }
  function rebuild() {
    var out = []
    var seen = {}
    var all = root.arrayFrom(root.options).concat(root.commandOptions)
    for (let i = 0; i < all.length; i++) {
      let o = root.normalize(all[i])
      if (seen[o.value]) continue
      seen[o.value] = true
      out.push(o)
    }
    // Selected values the source no longer lists stay visible so they can be removed.
    var sel = root.arrayFrom(root.values)
    for (let j = 0; j < sel.length; j++) {
      if (!seen[String(sel[j])]) out.push({ value: String(sel[j]), label: String(sel[j]), description: "" })
    }
    root.resolvedOptions = out
    root.refilter()
  }
  function refilter() {
    var q = search.text.toLowerCase()
    if (!q) {
      root.filtered = root.resolvedOptions
      return
    }
    root.filtered = root.resolvedOptions.filter(function(o) {
      return o.label.toLowerCase().indexOf(q) >= 0 || o.description.toLowerCase().indexOf(q) >= 0
    })
  }
  function parseOutput(text) {
    var t = String(text || "").trim()
    if (t === "") return []
    if (t.charAt(0) === "[") {
      try {
        return root.arrayFrom(JSON.parse(t))
      } catch (e) {
        root.optionsError = "Could not parse the option list"
        return []
      }
    }
    return t.split("\n").map(function(l) { return l.trim() }).filter(function(l) { return l !== "" })
  }
  function refreshOptions() {
    var cmd = root.arrayFrom(root.optionsCommand)
    if (cmd.length === 0) {
      root.rebuild()
      return
    }
    root.loadingOptions = true
    root.optionsError = ""
    Util.capture(cmd, function(out, code) {
      root.loadingOptions = false
      if (code !== 0) root.optionsError = "Command failed (exit " + code + ")"
      root.commandOptions = code === 0 ? root.parseOutput(out) : []
      root.rebuild()
    }, root.optionsCommandCwd !== "" ? { cwd: root.optionsCommandCwd } : null)
  }
  function isSelected(v) {
    return root.arrayFrom(root.values).indexOf(v) >= 0
  }
  function toggleValue(v) {
    var next = root.arrayFrom(root.values).map(String)
    var i = next.indexOf(v)
    if (i >= 0) next.splice(i, 1)
    else next.push(v)
    root.values = next
    root.changed(next)
  }
  function summary() {
    var sel = root.arrayFrom(root.values)
    if (sel.length === 0) return ""
    var labels = sel.map(function(v) {
      for (let i = 0; i < root.resolvedOptions.length; i++) {
        if (root.resolvedOptions[i].value === String(v)) return root.resolvedOptions[i].label
      }
      return String(v)
    })
    return labels.join(", ")
  }

  onOptionsChanged: root.rebuild()
  onValuesChanged: root.rebuild()

  implicitWidth: UiStyle.space(260)
  implicitHeight: (root.showLabel && root.label !== "" ? caption.implicitHeight + UiStyle.gapSm : 0) + root.rowHeight

  PointerMoveGate {
    id: pointerGate
    referenceItem: list
  }

  Text {
    id: caption
    visible: root.showLabel && root.label !== ""
    text: root.label
    textFormat: Text.PlainText
    color: Theme.muted
    font.family: Theme.fontFamily
    font.pixelSize: UiStyle.fontSmall
    font.bold: true
  }

  Rectangle {
    id: trigger

    readonly property bool hot: hover.hovered || root.hasCursor
    readonly property string shown: root.summary() || root.triggerLabel

    anchors.bottom: parent.bottom
    width: parent.width
    height: root.rowHeight
    radius: Theme.radius - 2
    activeFocusOnTab: true
    color: trigger.activeFocus ? UiStyle.focusFill : (trigger.hot ? UiStyle.hoverFill : UiStyle.normalFill)
    border.width: UiStyle.borderWidth
    border.color: trigger.activeFocus ? UiStyle.focusBorder : (trigger.hot ? UiStyle.hoverBorder : UiStyle.normalBorder)

    HoverHandler {
      id: hover
      onHoveredChanged: root.hovered(hovered)
    }

    Keys.onPressed: (event) => {
      if (event.key === Qt.Key_Return || event.key === Qt.Key_Enter || event.key === Qt.Key_Space
          || event.key === Qt.Key_Down || event.text === "j") {
        root.toggle()
        event.accepted = true
      }
    }

    Text {
      anchors.left: parent.left
      anchors.right: chevron.left
      anchors.leftMargin: UiStyle.space(10)
      anchors.rightMargin: UiStyle.gapMd
      anchors.verticalCenter: parent.verticalCenter
      text: trigger.shown || root.noSelectionText
      textFormat: Text.PlainText
      color: trigger.shown ? Theme.foreground : Theme.muted
      font.family: Theme.fontFamily
      font.pixelSize: UiStyle.fontBody
      elide: Text.ElideRight
    }

    Text {
      id: chevron
      anchors.right: parent.right
      anchors.rightMargin: UiStyle.gapMd
      anchors.verticalCenter: parent.verticalCenter
      text: "\u{f0140}"
      color: Theme.muted
      font.family: Theme.iconFamily
      font.pixelSize: UiStyle.fontBody
    }

    MouseArea {
      anchors.fill: parent
      cursorShape: Qt.PointingHandCursor
      onPositionChanged: (mouse) => {
        if (root.ownerPanel) root.ownerPanel.hoverRow(root, mouse)
      }
      onClicked: {
        trigger.forceActiveFocus()
        root.toggle()
      }
    }

    T.Popup {
      id: popup
      y: trigger.height + 2
      width: trigger.width
      padding: 4
      closePolicy: T.Popup.CloseOnPressOutsideParent | T.Popup.CloseOnEscape
      focus: true

      background: Rectangle {
        color: Theme.background
        border.color: Theme.overlay
        border.width: UiStyle.borderWidth
        radius: Theme.radius - 2
      }

      onOpened: {
        pointerGate.reset()
        list.currentIndex = -1
        root.refreshOptions()
        search.forceActiveFocus()
      }
      onClosed: {
        search.text = ""
        if (root.ownerPanel) trigger.forceActiveFocus()
      }

      contentItem: Column {
        spacing: 4

        Row {
          width: parent.width
          spacing: 4

          TextField {
            id: search
            width: parent.width - (refresh.visible ? refresh.width + parent.spacing : 0)
            panelFocusable: false
            placeholderText: root.placeholderText
            verticalPadding: UiStyle.space(4)
            onTextChanged: {
              root.refilter()
              list.currentIndex = -1
            }
            Keys.onPressed: (event) => {
              if (event.key === Qt.Key_Down) {
                if (root.filtered.length > 0) {
                  list.currentIndex = 0
                  list.forceActiveFocus()
                }
                event.accepted = true
              } else if (event.key === Qt.Key_Escape) {
                popup.close()
                event.accepted = true
              }
            }
          }

          PanelActionButton {
            id: refresh
            visible: root.arrayFrom(root.optionsCommand).length > 0
            anchors.verticalCenter: search.verticalCenter
            iconText: "\u{f0450}"
            tooltipText: "Refresh"
            spinning: root.loadingOptions
            onClicked: root.refreshOptions()
          }
        }

        Text {
          visible: root.filtered.length === 0 || root.optionsError !== ""
          width: parent.width
          height: root.popupRowHeight
          verticalAlignment: Text.AlignVCenter
          horizontalAlignment: Text.AlignHCenter
          text: root.optionsError !== "" ? root.optionsError : (root.loadingOptions ? "Loading…" : root.emptyText)
          textFormat: Text.PlainText
          color: root.optionsError !== "" ? Theme.urgent : Theme.muted
          font.family: Theme.fontFamily
          font.pixelSize: UiStyle.fontBody
          elide: Text.ElideRight
        }

        ListView {
          id: list
          visible: root.filtered.length > 0
          width: parent.width
          height: Math.min(root.filtered.length, root.maxRows) * root.popupRowHeight
          clip: true
          boundsBehavior: Flickable.StopAtBounds
          model: root.filtered
          currentIndex: -1

          Keys.onPressed: (event) => {
            if (event.key === Qt.Key_Escape) popup.close()
            else if (event.key === Qt.Key_Down || event.text === "j") {
              pointerGate.reset()
              list.currentIndex = Math.min(root.filtered.length - 1, list.currentIndex + 1)
            } else if (event.key === Qt.Key_Up || event.text === "k") {
              pointerGate.reset()
              if (list.currentIndex <= 0) {
                list.currentIndex = -1
                search.forceActiveFocus()
              } else {
                list.currentIndex = list.currentIndex - 1
              }
            } else if (event.key === Qt.Key_Return || event.key === Qt.Key_Enter || event.key === Qt.Key_Space) {
              if (list.currentIndex >= 0) root.toggleValue(root.filtered[list.currentIndex].value)
            } else return
            event.accepted = true
          }

          WheelScroll {
            flickable: list
            stepHeight: root.popupRowHeight
            gate: pointerGate
          }

          delegate: Rectangle {
            id: option
            required property var modelData
            required property int index
            readonly property bool checked: root.isSelected(option.modelData.value)

            width: list.width
            height: root.popupRowHeight
            radius: Theme.radius - 3
            color: option.index === list.currentIndex ? UiStyle.hoverFill : "transparent"

            Rectangle {
              id: box
              anchors.left: parent.left
              anchors.leftMargin: UiStyle.gapMd
              anchors.verticalCenter: parent.verticalCenter
              width: UiStyle.space(14)
              height: width
              radius: 3
              color: option.checked ? Theme.accent : "transparent"
              border.width: UiStyle.borderWidth
              border.color: option.checked ? Theme.accent : UiStyle.normalBorder

              Text {
                anchors.centerIn: parent
                visible: option.checked
                text: "✓"
                color: Theme.background
                font.family: Theme.fontFamily
                font.pixelSize: UiStyle.fontSmall
                font.bold: true
              }
            }

            Text {
              id: optionLabel
              anchors.left: box.right
              anchors.leftMargin: UiStyle.gapMd
              anchors.verticalCenter: parent.verticalCenter
              width: Math.min(implicitWidth, parent.width - box.width - UiStyle.space(24))
              text: option.modelData.label
              textFormat: Text.PlainText
              color: Theme.foreground
              font.family: Theme.fontFamily
              font.pixelSize: UiStyle.fontBody
              elide: Text.ElideRight
            }

            Text {
              anchors.left: optionLabel.right
              anchors.leftMargin: UiStyle.gapMd
              anchors.right: parent.right
              anchors.rightMargin: UiStyle.gapMd
              anchors.verticalCenter: parent.verticalCenter
              text: option.modelData.description
              textFormat: Text.PlainText
              color: Theme.muted
              font.family: Theme.fontFamily
              font.pixelSize: UiStyle.fontSmall
              elide: Text.ElideRight
            }

            MouseArea {
              anchors.fill: parent
              hoverEnabled: true
              cursorShape: Qt.PointingHandCursor
              onPositionChanged: (mouse) => {
                if (pointerGate.moved(option, mouse)) list.currentIndex = option.index
              }
              onClicked: root.toggleValue(option.modelData.value)
            }
          }
        }
      }
    }
  }

  Component.onCompleted: {
    if (!root.ownerPanel) root.ownerPanel = PanelRegistry.panelFor(root)
    root.rebuild()
  }
}
