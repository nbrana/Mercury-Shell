pragma ComponentBehavior: Bound

import QtQuick
import Quickshell
import Quickshell.Io
import Quickshell.Wayland
import qs.Commons
import qs.Services
import qs.Ui
import "Tree.js" as Tree
import "Keybinds.js" as Keybinds

// Full-screen menu. It shows one view at a time and keeps a stack, so Esc goes back:
//   tree    menu.json, Omarchy's menu ported to Mercury      menu toggle, menu open <id>
//   apps    desktop applications as a list                   launcher toggle
//   grid    desktop applications as icons                    menu grid
//   keys    niri keybindings (config.kdl and mercury.kdl)    Learn > Keybindings
//   list    the choices a command prints, applied by a second command
//   pick    choices from a script, via bin/mercury-pick      menu pick
// The bar calls toggle(). The IPC calls are listed in docs/ARCHITECTURE.md.
PanelWindow {
  id: root

  visible: false
  color: "transparent"
  screen: Niri.focusedScreen || Quickshell.screens[0]
  anchors {
    top: true
    bottom: true
    left: true
    right: true
  }

  WlrLayershell.namespace: "mercury-menu"
  WlrLayershell.layer: WlrLayer.Overlay
  WlrLayershell.keyboardFocus: WlrKeyboardFocus.Exclusive

  readonly property string configDir: Quickshell.env("XDG_CONFIG_HOME") || (Quickshell.env("HOME") + "/.config")
  readonly property int itemCount: view.kind === "grid" ? entries.length : rows.length

  // Parsed menu.json: { nodes, root, error }. Replaced when the file loads.
  property var tree: ({ nodes: {}, root: [], error: "menu.json not loaded yet" })
  // The view on screen, and the views under it (oldest first).
  property var view: ({ kind: "apps" })
  property var stack: []
  // Rows of the list-like views after the query filter. `entries` feeds the grid.
  property var rows: []
  property var baseRows: []
  property var entries: []
  property int selected: 0
  // Result file of the pick in progress, or "" when no script is waiting.
  property string pickFile: ""

  FileView {
    path: Quickshell.shellPath("Menu/menu.json")
    watchChanges: true
    printErrors: false
    onFileChanged: reload()
    onLoaded: root.tree = Tree.parse(text())
  }

  IpcHandler {
    target: "launcher"

    function toggle(): void {
      root.toggle()
    }
  }

  IpcHandler {
    target: "menu"

    function open(id: string): void {
      root.open(id)
    }

    function toggle(): void {
      root.toggleTree()
    }

    function grid(): void {
      root.toggleGrid()
    }

    function pick(prompt: string, itemsFile: string, resultFile: string): void {
      root.pick(prompt, itemsFile, resultFile)
    }
  }

  // Entry points -------------------------------------------------------------

  function show() {
    present({ kind: "apps" }, [])
  }

  function hide() {
    finishPick(false, "")
    visible = false
    stack = []
  }

  function toggle() {
    if (visible) hide()
    else show()
  }

  function toggleTree() {
    if (visible) hide()
    else present({ kind: "tree", id: "" }, [])
  }

  function toggleGrid() {
    if (visible) hide()
    else present({ kind: "grid" }, [])
  }

  // Opens the tree at `id`, with its ancestors below it so Esc walks back up. A leaf
  // runs its action (or opens its view) right away.
  function open(id) {
    var node = id ? tree.nodes[id] : null
    if (!node) {
      present({ kind: "tree", id: "" }, [])
      return
    }
    var kind = Tree.kind(node)
    if (kind === "action") {
      runArgv(node.action, node.terminal, node.label)
      return
    }
    var chain = [{ kind: "tree", id: "" }]
    Tree.ancestors(tree, node.id).forEach(function(a) { chain.push({ kind: "tree", id: a }) })
    if (kind === "menu") {
      chain.push({ kind: "tree", id: node.id })
      present(chain.pop(), chain)
    } else {
      present(chain.pop(), chain)
      openNode(node)
    }
  }

  // Shows a pick from a script. The result goes to `resultFile` when the user chooses or cancels.
  function pick(prompt, itemsFile, resultFile) {
    finishPick(false, "")
    pickFile = resultFile
    present({ kind: "pick", title: prompt, path: itemsFile }, [])
  }

  function present(v, below) {
    stack = below
    enter(v)
    visible = true
    query.forceActiveFocus()
  }

  // Makes `v` the current view and loads its data.
  function enter(v) {
    view = v
    selected = 0
    baseRows = []
    query.text = ""
    refreshRows()
    load()
  }

  function push(v) {
    stack = stack.concat([view])
    enter(v)
  }

  // Esc: clear the query first, then step back, and close from the top view.
  function back() {
    if (query.text !== "") {
      query.text = ""
      return
    }
    if (stack.length === 0) {
      hide()
      return
    }
    var prev = stack[stack.length - 1]
    stack = stack.slice(0, -1)
    enter(prev)
  }

  // Data -----------------------------------------------------------------------

  // Re-filters the current view. Called on every query change and view change.
  function refreshRows() {
    var q = query.text.trim().toLowerCase()
    var v = view
    if (v.kind === "grid") {
      entries = Apps.search(q)
    } else if (v.kind === "apps") {
      rows = Apps.search(q).map(appRow)
    } else if (v.kind === "tree") {
      rows = treeRows(v.id, q)
    } else {
      rows = filterRows(baseRows, q)
    }
    selected = 0
  }

  // Starts the asynchronous reads a view needs. Results are ignored if the view changed.
  function load() {
    var v = view
    if (v.kind === "keys") {
      Util.capture(["cat", "--", configDir + "/niri/config.kdl", configDir + "/niri/mercury.kdl"], function(out) {
        if (view !== v) return
        baseRows = Keybinds.parse(Tree.stripComments(out)).map(keybindRow)
        refreshRows()
      })
    } else if (v.kind === "list") {
      Util.capture(v.node.list, function(out) {
        if (view !== v) return
        baseRows = lines(out).map(choiceRow)
        refreshRows()
      })
    } else if (v.kind === "pick") {
      Util.capture(["cat", "--", v.path], function(out, code) {
        if (view !== v) return
        if (code !== 0) {
          // No items: release the script rather than leave it waiting.
          finishPick(false, "")
          hide()
          return
        }
        baseRows = lines(out).map(pickRow)
        refreshRows()
      })
    }
  }

  function treeRows(id, q) {
    if (Object.keys(tree.nodes).length === 0) {
      return [{ label: "menu.json could not be read", sub: tree.error, icon: "", text: "" }]
    }
    // Empty query: the children of `id`. With a query: every node under it, by path.
    var ids = q === "" ? Tree.children(tree, id) : Tree.descendants(tree, id)
    var out = ids.map(function(x) {
      var n = tree.nodes[x]
      var path = Tree.pathLabel(tree, x)
      return {
        label: n.label,
        sub: q === "" ? "" : path,
        icon: n.icon,
        hint: Tree.kind(n) === "action" ? "" : "›",
        node: x,
        text: path.toLowerCase()
      }
    })
    return filterRows(out, q)
  }

  function appRow(entry) {
    return { label: entry.name, sub: entry.genericName || "", image: Apps.iconSource(entry), entry: entry, text: "" }
  }

  function keybindRow(b) {
    return {
      label: b.title || b.action,
      sub: b.title ? b.action : "",
      key: b.key,
      text: (b.key + " " + b.title + " " + b.action).toLowerCase()
    }
  }

  function pickRow(line) {
    return { label: line, value: line, text: line.toLowerCase() }
  }

  // A list line is "label<TAB>value", or just a value.
  function choiceRow(line) {
    var tab = line.indexOf("\t")
    var label = tab < 0 ? line : line.slice(0, tab)
    var value = tab < 0 ? line : line.slice(tab + 1)
    return { label: label, value: value, sub: tab < 0 ? "" : value, text: label.toLowerCase() }
  }

  function lines(out) {
    return out.split("\n").filter(function(l) { return l.trim() !== "" })
  }

  // Keeps the rows whose text contains every word of `q`.
  function filterRows(list, q) {
    var words = q.split(/\s+/).filter(function(w) { return w !== "" })
    if (words.length === 0) return list
    return list.filter(function(r) {
      return words.every(function(w) { return (r.text || "").indexOf(w) >= 0 })
    })
  }

  function headerText() {
    var v = view
    if (v.kind === "tree") return v.id === "" ? "Menu" : Tree.pathLabel(tree, v.id)
    if (v.kind === "apps" || v.kind === "grid") return "Apps"
    if (v.kind === "keys") return "Keybindings"
    if (v.kind === "list") return Tree.pathLabel(tree, v.node.id)
    if (v.kind === "pick") return v.title
    return ""
  }

  // Actions --------------------------------------------------------------------

  function move(step) {
    if (itemCount === 0) return
    selected = Math.max(0, Math.min(itemCount - 1, selected + step))
  }

  function activateSelected() {
    if (view.kind === "grid") {
      const entry = entries[selected]
      if (entry) activateRow({ entry: entry })
    } else if (rows[selected]) {
      activateRow(rows[selected])
    }
  }

  function activateRow(row) {
    if (row.entry) {
      hide()
      Apps.launch(row.entry)
    } else if (view.kind === "pick") {
      finishPick(true, row.value)
      hide()
    } else if (view.kind === "list") {
      chooseListValue(row.value)
    } else if (row.node) {
      openNode(tree.nodes[row.node])
    }
  }

  function openNode(node) {
    var k = Tree.kind(node)
    if (k === "menu") push({ kind: "tree", id: node.id })
    else if (k === "mode" && node.mode === "keybindings") push({ kind: "keys" })
    else if (k === "provider" && node.provider === "apps") push({ kind: "apps" })
    else if (k === "list") push({ kind: "list", node: node })
    else if (k === "action") {
      hide()
      runArgv(node.action, node.terminal, node.label)
    }
  }

  // Applies the chosen value of a list node: its `apply` argv plus the value.
  function chooseListValue(value) {
    var node = view.node
    hide()
    if (node.apply) runArgv(node.apply.concat([value]), node.terminal, node.label)
  }

  // Runs an argv list. `terminal` opens it in a terminal that stays open until Enter.
  function runArgv(argv, terminal, title) {
    if (terminal) {
      Util.run(["xdg-terminal-exec", "--title=" + title, "-e", "bash", "-c",
        '"$@"; echo; read -r -p "Press Enter to close " _', "bash"].concat(argv))
    } else {
      Util.run(argv)
    }
  }

  // Writes the pick result. The file is written to a temp name and renamed, so bin/mercury-pick
  // never reads half of it. Line 1 is "ok" or "cancel"; line 2 is the chosen item.
  function finishPick(ok, value) {
    if (pickFile === "") return
    var file = pickFile
    pickFile = ""
    Util.run(["sh", "-c", 'printf "%s\\n%s\\n" "$2" "$3" > "$1.tmp" && mv -f "$1.tmp" "$1"',
      "sh", file, ok ? "ok" : "cancel", value])
  }

  function columns() {
    return appGrid.columns
  }

  // Keys -----------------------------------------------------------------------

  function handleKey(event) {
    var key = event.key
    if (key === Qt.Key_Escape) back()
    else if (key === Qt.Key_Backspace && query.text === "" && stack.length > 0) back()
    else if (key === Qt.Key_Down) move(view.kind === "grid" ? columns() : 1)
    else if (key === Qt.Key_Up) move(view.kind === "grid" ? -columns() : -1)
    else if (key === Qt.Key_Right && view.kind === "grid" && query.text === "") move(1)
    else if (key === Qt.Key_Left && view.kind === "grid" && query.text === "") move(-1)
    else if (key === Qt.Key_Return || key === Qt.Key_Enter) activateSelected()
    else return
    event.accepted = true
  }

  // Dimmed backdrop. A click outside the card closes the menu.
  Rectangle {
    anchors.fill: parent
    color: Qt.alpha(Theme.background, 0.6)
  }

  MouseArea {
    anchors.fill: parent
    onClicked: root.hide()
  }

  Card {
    id: card

    anchors.horizontalCenter: parent.horizontalCenter
    anchors.top: parent.top
    anchors.topMargin: 120
    width: 600
    height: content.implicitHeight + 24

    // Swallow clicks on the card so they do not reach the backdrop.
    MouseArea {
      anchors.fill: parent
    }

    Column {
      id: content

      x: 12
      y: 12
      width: card.width - 24
      spacing: 8

      Text {
        width: parent.width
        text: root.headerText()
        color: Theme.muted
        font.family: Theme.fontFamily
        font.pixelSize: Theme.fontSize - 2
        elide: Text.ElideLeft
      }

      Item {
        width: parent.width
        height: query.implicitHeight

        TextInput {
          id: query

          anchors.fill: parent
          color: Theme.foreground
          font.family: Theme.fontFamily
          font.pixelSize: Theme.fontSize + 3
          focus: true
          onTextChanged: root.refreshRows()
          Keys.onPressed: (event) => root.handleKey(event)
        }

        Text {
          anchors.fill: parent
          visible: query.text === ""
          text: "Type to filter"
          color: Theme.muted
          font: query.font
        }
      }

      Rectangle {
        width: parent.width
        height: 1
        color: Theme.surface
      }

      Rows {
        id: rowList

        width: parent.width
        visible: root.view.kind !== "grid"
        rows: root.rows
        selected: root.selected
        onHovered: (index) => root.selected = index
        onActivated: (index) => root.activateRow(root.rows[index])
      }

      AppGrid {
        id: appGrid

        width: parent.width
        visible: root.view.kind === "grid"
        entries: root.entries
        selected: root.selected
        onHovered: (index) => root.selected = index
        onActivated: (index) => {
          root.selected = index
          root.activateSelected()
        }
      }

      Text {
        width: parent.width
        visible: root.itemCount === 0 && query.text !== ""
        text: "No matches"
        color: Theme.muted
        font.family: Theme.fontFamily
        font.pixelSize: Theme.fontSize
        horizontalAlignment: Text.AlignHCenter
      }

      Text {
        width: parent.width
        text: "Enter: open    Esc: back"
        color: Theme.muted
        font.family: Theme.fontFamily
        font.pixelSize: Theme.fontSize - 2
      }
    }
  }
}
