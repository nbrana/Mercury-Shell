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
//   tree    menu.json (Omarchy's menu ported to Mercury), with the user's
//           ~/.config/mercury/menu.json merged over it         menu toggle, menu open <id|alias>
//   apps    desktop applications as a list                   launcher toggle
//   grid    desktop applications as icons                    menu grid
//   keys    niri keybindings (config.kdl and mercury.kdl)    Learn > Keybindings; with a
//           `list` argv, the "keys<TAB>description" lines it prints (Learn > Tmux, Herdr)
//   list    the choices a command prints, applied by a second command
//   pick    choices from a script (bin/mercury-pick), single or multi-select
//   input   a line of text for a script (bin/mercury-pick --input)
//
// Tree rows honour `when` (hide), `checked` (✓) and `disabled` (dim, ✓, not selectable).
// Every condition that needs a process runs in one batch the first time a tree view shows
// in an opening of the menu, plus one `pacman -Qq` for package conditions and one PATH
// lookup for `cmd` conditions; config, flag and service-state conditions are
// answered in QML. Holding Alt swaps a row for its `alt` stand-in (Reboot -> Reboot to
// BIOS). `op` rows run a built-in action (Config.set, flag and service toggles, ...).
// IPC: see docs/ARCHITECTURE.md (`launcher`, `menu`).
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

  readonly property string home: Quickshell.env("HOME")
  readonly property string configDir: Quickshell.env("XDG_CONFIG_HOME") || (root.home + "/.config")
  readonly property string userMenuPath: root.configDir + "/mercury/menu.json"
  readonly property int itemCount: view.kind === "grid" ? entries.length : rows.length

  // Parsed menu.json: { nodes, root, aliases, altTargets, error }. Replaced when a file loads.
  property var tree: ({ nodes: {}, root: [], aliases: {}, altTargets: {}, error: "menu.json not loaded yet" })
  property string baseText: ""
  property string userText: ""
  // The view on screen, and the views under it (oldest first).
  property var view: ({ kind: "apps" })
  property var stack: []
  // Rows of the list-like views after the query filter. `entries` feeds the grid.
  property var rows: []
  property var baseRows: []
  property var entries: []
  property int selected: 0
  // Result file of the pick or input in progress, or "" when no script is waiting.
  property string pickFile: ""
  // Values marked in a multi-select pick (value -> true).
  property var marked: ({})
  // Alt held: rows with an `alt` show their stand-in.
  property bool altHeld: false

  // Condition answers for this opening of the menu.
  property int condGen: 0
  property var procResults: ({})
  property var pkgResults: ({})
  property bool pkgsKnown: false
  property var cmdResults: ({})
  property bool cmdsKnown: false
  // Whether this opening of the menu has run the condition batch. Only tree views need it,
  // so the app launcher opens without starting any process.
  property bool condsRun: false
  // List rows already fetched while the menu is open (node id -> rows), for non-volatile lists.
  property var listCache: ({})

  onTreeChanged: if (root.visible && root.condsRun) root.evaluateConditions()
  onAltHeldChanged: if (root.view.kind === "tree") root.refreshRows(true)

  FileView {
    path: Quickshell.shellPath("Menu/menu.json")
    watchChanges: true
    printErrors: false
    onFileChanged: reload()
    onLoaded: {
      root.baseText = text()
      root.reparse()
    }
  }

  // The user's additions and overrides. A missing file is normal.
  FileView {
    path: root.userMenuPath
    watchChanges: true
    printErrors: false
    onFileChanged: reload()
    onLoaded: {
      root.userText = text()
      root.reparse()
    }
    onLoadFailed: {
      root.userText = ""
      root.reparse()
    }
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
      root.pick(prompt, itemsFile, resultFile, false)
    }

    // dmenu-style choice for scripts. `multi` allows marking several rows (Tab).
    function select(prompt: string, itemsFile: string, resultFile: string, multi: bool): void {
      root.pick(prompt, itemsFile, resultFile, multi)
    }

    // A line of text for scripts. `password` hides what is typed.
    function input(prompt: string, placeholder: string, resultFile: string, password: bool): void {
      root.askInput(prompt, placeholder, resultFile, password)
    }

    // Re-runs the when/checked/disabled batch (for scripts that changed state).
    function refresh(): void {
      root.evaluateConditions()
    }
  }

  function reparse() {
    if (root.baseText === "") return
    root.tree = Tree.parse(root.baseText, root.userText)
    if (root.tree.error !== "") console.warn("Menu:", root.tree.error)
    if (root.visible) root.refreshRows(true)
  }

  // Entry points -------------------------------------------------------------

  function show() {
    present({ kind: "apps" }, [])
  }

  function hide() {
    finishPick(false, [])
    visible = false
    altHeld = false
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

  // Opens the tree at `id` (or an alias), with its ancestors below it so Esc walks back
  // up. A leaf runs its action (or opens its view) right away.
  function open(name) {
    var id = Tree.resolve(tree, name)
    var node = id ? tree.nodes[id] : null
    if (!node) {
      present({ kind: "tree", id: "" }, [])
      return
    }
    if (Tree.isLeafAction(node)) {
      hide()
      runNode(node)
      return
    }
    var chain = [{ kind: "tree", id: "" }]
    Tree.ancestors(tree, node.id).forEach(function(a) { chain.push({ kind: "tree", id: a }) })
    if (Tree.kind(node) === "menu") {
      chain.push({ kind: "tree", id: node.id })
      present(chain.pop(), chain)
    } else {
      present(chain.pop(), chain)
      openNode(node)
    }
  }

  // Shows a pick from a script. The result goes to `resultFile` when the user chooses or cancels.
  function pick(prompt, itemsFile, resultFile, multi) {
    finishPick(false, [])
    pickFile = resultFile
    present({ kind: "pick", title: prompt, path: itemsFile, multi: multi === true }, [])
  }

  function askInput(prompt, placeholder, resultFile, password) {
    finishPick(false, [])
    pickFile = resultFile
    present({ kind: "input", title: prompt, placeholder: placeholder, password: password === true }, [])
  }

  function present(v, below) {
    if (!visible) {
      listCache = ({})
      condsRun = false
    }
    stack = below
    enter(v)
    visible = true
    query.forceActiveFocus()
  }

  // Makes `v` the current view and loads its data.
  function enter(v) {
    if (v.kind === "tree" && !condsRun) evaluateConditions()
    view = v
    selected = 0
    baseRows = []
    marked = ({})
    query.text = ""
    refreshRows(false)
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

  // Conditions -------------------------------------------------------------------

  // Runs every process condition of the tree in one bash, in parallel, and every package
  // condition in one pacman call. Answers land in procResults/pkgResults; until then a
  // `when` counts as true and `checked`/`disabled` as false.
  function evaluateConditions() {
    var gen = condGen + 1
    condGen = gen
    condsRun = true
    procResults = ({})
    pkgResults = ({})
    cmdResults = ({})
    var leaves = Tree.collectLeaves(tree, home)
    var pkgs = leaves.pkgs.concat(Tree.collectAnyPkgs(tree).filter(function(p) { return leaves.pkgs.indexOf(p) < 0 }))
    pkgsKnown = pkgs.length === 0
    cmdsKnown = leaves.cmds.length === 0

    if (leaves.cmds.length > 0) {
      // One shell looks every command up on PATH and prints the ones it finds.
      Util.capture(["sh", "-c", 'for c do command -v -- "$c" >/dev/null 2>&1 && printf "%s\\n" "$c"; done; exit 0', "sh"].concat(leaves.cmds), function(out) {
        if (gen !== root.condGen) return
        var next = {}
        String(out).split("\n").forEach(function(name) {
          if (name.trim() !== "") next[name.trim()] = true
        })
        root.cmdResults = next
        root.cmdsKnown = true
        root.refreshRows(true)
      })
    }

    if (leaves.procs.length > 0) {
      var args = []
      leaves.procs.forEach(function(p, i) {
        args.push(String(i), String(p.argv.length))
        args = args.concat(p.argv)
      })
      // Each leaf: an index, its argv length, then its argv. Prints "index<TAB>0|1".
      var script = 'while (($#)); do i=$1; n=$2; shift 2; argv=("${@:1:n}"); shift "$n"; '
        + '( if timeout 3 "${argv[@]}" >/dev/null 2>&1 </dev/null; then printf "%s\\t1\\n" "$i"; '
        + 'else printf "%s\\t0\\n" "$i"; fi ) & done; wait'
      Util.capture(["bash", "-c", script, "bash"].concat(args), function(out) {
        if (gen !== root.condGen) return
        var next = {}
        String(out).split("\n").forEach(function(line) {
          var parts = line.split("\t")
          var leaf = leaves.procs[Number(parts[0])]
          if (parts.length === 2 && leaf) next[leaf.key] = parts[1] === "1"
        })
        root.procResults = next
        root.refreshRows(true)
      })
    }

    if (pkgs.length > 0) {
      Util.capture(["pacman", "-Qq", "--"].concat(pkgs), function(out) {
        if (gen !== root.condGen) return
        var next = {}
        String(out).split("\n").forEach(function(name) {
          if (name.trim() !== "") next[name.trim()] = true
        })
        root.pkgResults = next
        root.pkgsKnown = true
        root.refreshRows(true)
      })
    }
  }

  // Answers the conditions QML can answer itself. Returns null for any other leaf.
  function nativeLeaf(c) {
    if (typeof c.config === "string") {
      var fallback = c["default"] !== undefined ? c["default"] : null
      return Tree.compare(Config.get(c.config, fallback), c)
    }
    if (typeof c.bar === "string") return Tree.compare(barSetting(c.bar, c["default"]), c)
    if (typeof c.flag === "string") return Toggles.isOn(c.flag) === true
    if (typeof c.state === "string") {
      switch (c.state) {
        case "nightlight": return NightLight.active === true
        case "stayawake": return StayAwake.active === true
        case "dnd": return Notifier.dnd === true
        case "reminders": return ReminderStore.count > 0
        case "bar-vertical": {
          var pos = Config.get("bar.position", "top")
          return pos === "left" || pos === "right"
        }
        default: return false
      }
    }
    return null
  }

  // A widget setting from bar.layout: "clock.format" is the `format` key of the first
  // entry with id `clock`. Bare-string entries have no settings.
  function barSetting(path, fallback) {
    var dot = String(path).indexOf(".")
    if (dot < 0) return fallback === undefined ? null : fallback
    var id = path.slice(0, dot)
    var key = path.slice(dot + 1)
    var layout = Config.get("bar.layout", {})
    for (var section in layout) {
      var list = layout[section]
      if (!Array.isArray(list)) continue
      for (var i = 0; i < list.length; i++) {
        var e = list[i]
        if (e && typeof e === "object" && e.id === id && e[key] !== undefined) return e[key]
      }
    }
    return fallback === undefined ? null : fallback
  }

  function condContext() {
    return { procs: procResults, pkgs: pkgResults, pkgsKnown: pkgsKnown, cmds: cmdResults, cmdsKnown: cmdsKnown, native: nativeLeaf }
  }

  function isShown(node, ctx) {
    if (Tree.evaluate(node.when, ctx) === false) return false
    // A plain submenu whose rows are all hidden is hidden too.
    if (Tree.kind(node) === "menu") return visibleChildren(node.id, ctx).length > 0
    return true
  }

  function visibleChildren(id, ctx) {
    return Tree.children(tree, id).filter(function(x) { return root.isShown(tree.nodes[x], ctx) })
  }

  function visibleDescendants(id, ctx) {
    var out = []
    visibleChildren(id, ctx).forEach(function(x) {
      out.push(x)
      out = out.concat(root.visibleDescendants(x, ctx))
    })
    return out
  }

  // The node a row stands for while Alt is held, or the node itself.
  function effectiveNode(node, ctx) {
    if (altHeld && node.alt && tree.nodes[node.alt]) {
      var alt = tree.nodes[node.alt]
      if (Tree.evaluate(alt.when, ctx) !== false) return alt
    }
    return node
  }

  // Data -----------------------------------------------------------------------

  // Re-filters the current view. Called on every query change, view change and when
  // condition answers arrive (keepSelection: true).
  function refreshRows(keepSelection) {
    var q = query.text.trim().toLowerCase()
    var v = view
    var keep = keepSelection === true ? selected : 0
    if (v.kind === "grid") {
      entries = Apps.search(q)
    } else if (v.kind === "apps") {
      rows = Apps.search(q).map(appRow)
    } else if (v.kind === "tree") {
      rows = treeRows(v.id, q)
    } else if (v.kind === "input") {
      rows = []
    } else {
      rows = filterRows(baseRows, q).map(function(r) {
        if (v.kind !== "pick" || !v.multi) return r
        var copy = {}
        for (var k in r) copy[k] = r[k]
        copy.marked = root.marked[r.value] === true
        return copy
      })
    }
    selected = Math.max(0, Math.min(keep, itemCount - 1))
    if (rows[selected] && rows[selected].disabled) moveTo(selected, 1)
  }

  // Starts the asynchronous reads a view needs. Results are ignored if the view changed.
  function load() {
    var v = view
    if (v.kind === "keys" && v.node && v.node.list) {
      // Keybindings another program reports: one "keys<TAB>description" per line.
      Util.capture(v.node.list, function(out) {
        if (view !== v) return
        baseRows = lines(out).map(function(l) {
          var tab = l.indexOf("\t")
          var key = tab < 0 ? "" : l.slice(0, tab)
          var desc = tab < 0 ? l : l.slice(tab + 1)
          return { label: desc, key: key, text: (key + " " + desc).toLowerCase() }
        })
        if (baseRows.length === 0) baseRows = [{ label: "Nothing to show", sub: "Is the program installed and configured?", text: "", disabled: true }]
        refreshRows(false)
      })
    } else if (v.kind === "keys") {
      Util.capture(["cat", "--", configDir + "/niri/config.kdl", configDir + "/niri/mercury.kdl"], function(out) {
        if (view !== v) return
        baseRows = Keybinds.parse(Tree.stripComments(out)).map(keybindRow)
        refreshRows(false)
      })
    } else if (v.kind === "list") {
      var node = v.node
      var cached = listCache[node.id]
      if (cached && !node.volatile) {
        baseRows = cached
        refreshRows(false)
        return
      }
      var listed = null
      var current = node.current ? null : ""
      var finish = function() {
        if (view !== v || listed === null || current === null) return
        var rowsOut = lines(listed).map(function(l) { return root.choiceRow(l, current) })
        var cache = root.listCache
        cache[node.id] = rowsOut
        root.listCache = cache
        baseRows = rowsOut
        refreshRows(false)
      }
      Util.capture(node.list, function(out) {
        listed = out
        finish()
      })
      if (node.current) {
        Util.capture(node.current, function(out) {
          current = String(out).trim()
          finish()
        })
      }
    } else if (v.kind === "pick") {
      Util.capture(["cat", "--", v.path], function(out, code) {
        if (view !== v) return
        if (code !== 0) {
          // No items: release the script rather than leave it waiting.
          finishPick(false, [])
          hide()
          return
        }
        baseRows = lines(out).map(pickRow)
        refreshRows(false)
      })
    }
  }

  function treeRows(id, q) {
    if (Object.keys(tree.nodes).length === 0) {
      return [{ label: "menu.json could not be read", sub: tree.error, icon: "", text: "" }]
    }
    var ctx = condContext()
    // Empty query: the children of `id`. With a query: every node under it, by path.
    var ids = q === "" ? visibleChildren(id, ctx) : visibleDescendants(id, ctx)
    var out = ids.map(function(x) {
      var base = tree.nodes[x]
      var n = root.effectiveNode(base, ctx)
      var path = Tree.pathLabel(tree, x)
      var disabled = Tree.evaluate(n.disabled, ctx) === true
      var checked = disabled || Tree.evaluate(n.checked, ctx) === true
      return {
        label: n.label,
        sub: q === "" ? n.description : path,
        icon: n.icon,
        hint: Tree.isLeafAction(n) ? "" : "›",
        check: checked,
        disabled: disabled,
        node: n.id,
        text: (path + " " + base.aliases.join(" ") + " " + n.description).toLowerCase()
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

  // A list line is "label<TAB>value", or just a value. A row whose value matches the
  // node's `current` output gets a ✓.
  function choiceRow(line, current) {
    var tab = line.indexOf("\t")
    var label = tab < 0 ? line : line.slice(0, tab)
    var value = tab < 0 ? line : line.slice(tab + 1)
    return {
      label: label,
      value: value,
      sub: tab < 0 ? "" : value,
      check: current !== "" && (value === current || label === current),
      text: label.toLowerCase()
    }
  }

  function lines(out) {
    return String(out).split("\n").filter(function(l) { return l.trim() !== "" })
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
    if (v.kind === "tree") {
      if (v.id === "") return "Menu"
      var n = tree.nodes[v.id]
      return n && n.title ? n.title : Tree.pathLabel(tree, v.id)
    }
    if (v.kind === "apps" || v.kind === "grid") return "Apps"
    if (v.kind === "keys") return v.node ? (v.node.title || Tree.pathLabel(tree, v.node.id)) : "Keybindings"
    if (v.kind === "list") return v.node.title || Tree.pathLabel(tree, v.node.id)
    if (v.kind === "pick" || v.kind === "input") return v.title
    return ""
  }

  function footerText() {
    var v = view
    if (v.kind === "pick" && v.multi) return "Tab: mark    Enter: done    Esc: cancel"
    if (v.kind === "input") return "Enter: done    Esc: cancel"
    if (v.kind === "tree") return "Enter: open    Alt: alternatives    Esc: back"
    return "Enter: open    Esc: back"
  }

  // Actions --------------------------------------------------------------------

  // Moves the cursor from `from` in direction `dir` to the nearest row that is not disabled.
  function moveTo(from, dir) {
    var i = from
    while (i >= 0 && i < itemCount) {
      if (!(rows[i] && rows[i].disabled)) {
        selected = i
        return
      }
      i += dir
    }
  }

  function move(step) {
    if (itemCount === 0) return
    var target = Math.max(0, Math.min(itemCount - 1, selected + step))
    if (view.kind === "grid") {
      selected = target
      return
    }
    var dir = step > 0 ? 1 : -1
    var before = selected
    moveTo(target, dir)
    if (rows[selected] && rows[selected].disabled) selected = before
  }

  function activateSelected() {
    if (view.kind === "input") {
      finishPick(true, [query.text])
      hide()
    } else if (view.kind === "grid") {
      const entry = entries[selected]
      if (entry) activateRow({ entry: entry })
    } else if (rows[selected]) {
      activateRow(rows[selected])
    } else if (view.kind === "pick" && !view.multi && query.text.trim() !== "") {
      // dmenu-style: with no match, the typed text is the answer.
      finishPick(true, [query.text.trim()])
      hide()
    }
  }

  function activateRow(row) {
    if (row.disabled) return
    if (row.entry) {
      hide()
      Apps.launch(row.entry)
    } else if (view.kind === "pick") {
      if (view.multi) {
        var chosen = Object.keys(marked)
        finishPick(true, chosen.length > 0 ? chosen : [row.value])
      } else {
        finishPick(true, [row.value])
      }
      hide()
    } else if (view.kind === "list") {
      chooseListValue(row.value)
    } else if (row.node) {
      openNode(tree.nodes[row.node])
    }
  }

  // Tab in a multi-select pick: marks or unmarks the row under the cursor.
  function toggleMark() {
    if (view.kind !== "pick" || !view.multi) return
    var row = rows[selected]
    if (!row) return
    var next = {}
    for (var k in marked) next[k] = true
    if (next[row.value]) delete next[row.value]
    else next[row.value] = true
    marked = next
    refreshRows(true)
    move(1)
  }

  function openNode(node) {
    var k = Tree.kind(node)
    if (k === "menu") push({ kind: "tree", id: node.id })
    else if (k === "mode" && node.mode === "keybindings") push({ kind: "keys", node: node.list ? node : null })
    else if (k === "provider" && node.provider === "apps") push({ kind: "apps" })
    else if (k === "list") push({ kind: "list", node: node })
    else if (k === "action" || k === "op") {
      hide()
      runNode(node)
    }
  }

  function runNode(node) {
    if (node.action) runArgv(node.action, node.terminal, node.label)
    else if (node.op) runOp(node.op, node.args)
  }

  // Built-in actions for `op` rows.
  function runOp(op, args) {
    var a = args || []
    switch (op) {
      case "config.set": Config.set(String(a[0]), a[1]); break
      case "config.unset": Config.unset(String(a[0])); break
      case "flag.toggle": Toggles.toggle(String(a[0])); break
      case "flag.set": Toggles.set(String(a[0]), a[1] === true); break
      case "nightlight.toggle": NightLight.toggle(); break
      case "stayawake.toggle": StayAwake.toggle(); break
      case "dnd.toggle": Notifier.toggleDnd(); break
      case "reminders.clear":
        ReminderStore.clear()
        Util.run(["notify-send", "-a", "Mercury", "Reminders", "All reminders cleared"])
        break
      case "reminders.show": showReminders(); break
      case "menu.open": Qt.callLater(function() { root.open(String(a[0] || "")) }); break
      case "launcher": Qt.callLater(root.show); break
      default: console.warn("Menu: unknown op", op)
    }
  }

  function showReminders() {
    var items = ReminderStore.items
    var body = items.length === 0 ? "No reminders set" : items.map(function(r) {
      return Qt.formatDateTime(new Date(r.at), "ddd d MMM HH:mm") + "  " + r.text
    }).join("\n")
    Util.run(["notify-send", "-a", "Mercury", "Reminders", body])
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
  // never reads half of it. Line 1 is "ok" or "cancel"; each following line is one value.
  function finishPick(ok, values) {
    if (pickFile === "") return
    var file = pickFile
    pickFile = ""
    Util.run(["sh", "-c", 'f=$1; s=$2; shift 2; { printf "%s\\n" "$s"; [ $# -gt 0 ] && printf "%s\\n" "$@"; } > "$f.tmp" && mv -f "$f.tmp" "$f"',
      "sh", file, ok ? "ok" : "cancel"].concat(ok ? values.map(String) : []))
  }

  function columns() {
    return appGrid.columns
  }

  // Keys -----------------------------------------------------------------------

  function handleKey(event) {
    var key = event.key
    if (key === Qt.Key_Alt) {
      altHeld = true
      return
    }
    altHeld = (event.modifiers & Qt.AltModifier) !== 0
    if (key === Qt.Key_Escape) back()
    else if (key === Qt.Key_Backspace && query.text === "" && stack.length > 0) back()
    else if (key === Qt.Key_Tab && view.kind === "pick" && view.multi) toggleMark()
    else if (key === Qt.Key_Down) move(view.kind === "grid" ? columns() : 1)
    else if (key === Qt.Key_Up) move(view.kind === "grid" ? -columns() : -1)
    else if (key === Qt.Key_Right && view.kind === "grid" && query.text === "") move(1)
    else if (key === Qt.Key_Left && view.kind === "grid" && query.text === "") move(-1)
    else if (key === Qt.Key_Return || key === Qt.Key_Enter) activateSelected()
    else return
    event.accepted = true
  }

  function handleKeyRelease(event) {
    if (event.key === Qt.Key_Alt) altHeld = false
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
          echoMode: root.view.kind === "input" && root.view.password ? TextInput.Password : TextInput.Normal
          onTextChanged: root.refreshRows(false)
          Keys.onPressed: (event) => root.handleKey(event)
          Keys.onReleased: (event) => root.handleKeyRelease(event)
        }

        Text {
          anchors.fill: parent
          visible: query.text === ""
          text: root.view.kind === "input" ? (root.view.placeholder || "Type, then Enter") : "Type to filter"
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
        visible: root.view.kind !== "grid" && root.view.kind !== "input"
        rows: root.rows
        selected: root.selected
        onHovered: (index) => {
          if (!(root.rows[index] && root.rows[index].disabled)) root.selected = index
        }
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
        visible: root.itemCount === 0 && query.text !== "" && root.view.kind !== "input"
        text: root.view.kind === "pick" && !root.view.multi ? "No matches. Enter uses what you typed" : "No matches"
        color: Theme.muted
        font.family: Theme.fontFamily
        font.pixelSize: Theme.fontSize
        horizontalAlignment: Text.AlignHCenter
      }

      Text {
        width: parent.width
        text: root.footerText()
        color: Theme.muted
        font.family: Theme.fontFamily
        font.pixelSize: Theme.fontSize - 2
      }
    }
  }
}
