import QtQuick
import QtTest
import "../../shell/Menu/Tree.js" as Tree
import "../../shell/Menu/Keybinds.js" as Keybinds

// The menu tree (Menu/menu.json and the user's overrides), its condition language, and the
// keybindings list read from niri's config. Also parses the real menu.json and
// niri/mercury.kdl (tools/check sets QML_XHR_ALLOW_FILE_READ=1 for that).
TestCase {
  name: "Menu"

  function readRepoFile(path) {
    let xhr = new XMLHttpRequest()
    xhr.open("GET", Qt.resolvedUrl("../../" + path), false)
    xhr.send()
    return xhr.responseText
  }

  // JSONC ------------------------------------------------------------------------------

  function test_parseJsonc() {
    let text = "{\n  // a comment\n  \"a\": \"http://x // not a comment\", /* block */\n  \"b\": [1, 2,],\n  \"c\": \"q\\\"uote\",\n}"
    compare(Tree.parseJsonc(text), { a: "http://x // not a comment", b: [1, 2], c: "q\"uote" })
  }

  // Tree -------------------------------------------------------------------------------

  readonly property string base: JSON.stringify({
    "a": { label: "A", aliases: ["alpha"] },
    "a.b": { label: "B", action: ["mercury-x", "1"] },
    "a.h": { label: "Hidden", action: ["true"], hidden: true },
    "a.alt": { label: "Alt", action: ["true"] },
    "a.main": { label: "Main", action: ["true"], alt: "a.alt" },
    "c": { label: "C", op: "toggle" },
    "c.d": { label: "D" },
    "e": { label: "E", mode: "emoji" },
    "f": "not an object"
  })

  function test_parse() {
    let tree = Tree.parse(base, "")
    compare(tree.error, "")
    compare(tree.root, ["a", "c", "e"])
    compare(tree.nodes["a"].children, ["a.b", "a.h", "a.alt", "a.main"])
    compare(tree.nodes["a.b"].parent, "a")
    compare(tree.nodes["a.b"].action, ["mercury-x", "1"])
    compare(tree.nodes["c.d"].label, "D")
    verify(tree.altTargets["a.alt"])
    compare(Tree.children(tree, "a"), ["a.b", "a.main"])
    compare(Tree.children(tree, ""), ["a", "c", "e"])
  }

  function test_userOverrides() {
    let user = "{ \"c\": null, \"a\": { \"label\": \"A2\" }, \"a.z\": { \"label\": \"Z\", \"action\": [\"true\"] }, }"
    let tree = Tree.parse(base, user)
    compare(tree.error, "")
    compare(tree.root, ["a", "e"])
    verify(tree.nodes["c.d"] === undefined)
    compare(tree.nodes["a"].label, "A2")
    compare(tree.nodes["a"].aliases, ["alpha"])  // fields not overridden stay
    compare(tree.nodes["a"].children[tree.nodes["a"].children.length - 1], "a.z")
  }

  function test_parseErrors() {
    let broken = Tree.parse("{ nope", "")
    verify(broken.error.indexOf("menu.json: ") === 0)
    compare(broken.root, [])
    let badUser = Tree.parse(base, "{ nope")
    verify(badUser.error.indexOf("~/.config/mercury/menu.json: ") === 0)
    compare(badUser.root, ["a", "c", "e"])
  }

  function test_navigation() {
    let tree = Tree.parse(base, "")
    compare(Tree.resolve(tree, "alpha"), "a")
    compare(Tree.resolve(tree, "a.b"), "a.b")
    compare(Tree.resolve(tree, "nothing"), "")
    compare(Tree.ancestors(tree, "a.b"), ["a"])
    compare(Tree.pathLabel(tree, "a.b"), "A › B")
    compare(Tree.descendants(tree, ""), ["a", "a.b", "a.main", "c", "c.d", "e"])
    compare(Tree.kind(tree.nodes["a"]), "menu")
    compare(Tree.kind(tree.nodes["a.b"]), "action")
    compare(Tree.kind(tree.nodes["c"]), "menu")
    compare(Tree.kind(tree.nodes["c.d"]), "empty")
    compare(Tree.kind(tree.nodes["e"]), "mode")
    verify(Tree.isLeafAction(tree.nodes["a.b"]))
    verify(!Tree.isLeafAction(tree.nodes["e"]))
  }

  // Conditions -------------------------------------------------------------------------

  function test_leafArgv() {
    compare(Tree.leafArgv(["test", "-x", "/y"], "/home/u"), ["test", "-x", "/y"])
    compare(Tree.leafArgv({ run: ["a", "b"] }, "/home/u"), ["a", "b"])
    compare(Tree.leafArgv({ file: "~/x" }, "/home/u"), ["test", "-f", "/home/u/x"])
    compare(Tree.leafArgv({ dir: "$HOME/d" }, "/home/u"), ["test", "-d", "/home/u/d"])
    compare(Tree.leafArgv({ hw: "fingerprint" }, "/home/u"), ["mercury-system-hw", "fingerprint"])
    let cmd = Tree.leafArgv({ cmd: "foo; rm -rf /" }, "/home/u")
    compare(cmd[cmd.length - 1], "foo; rm -rf /")  // a value, never part of the script
    compare(Tree.leafArgv({ eq: 1 }, "/home/u"), null)
    compare(Tree.expandHome("~", "/h"), "/h")
    compare(Tree.expandHome("/a/~/b", "/h"), "/a/~/b")
    compare(Tree.expandHome("$HOMEX", "/h"), "$HOMEX")
  }

  function ctx(procs) {
    return { procs: procs || {}, pkgs: { git: true }, pkgsKnown: true, cmds: { ls: true }, cmdsKnown: true,
             native: function() { return null } }
  }

  function test_evaluate() {
    let c = ctx({ "[\"yes\"]": true, "[\"no\"]": false })
    compare(Tree.evaluate(null, c), true)
    compare(Tree.evaluate(["yes"], c), true)
    compare(Tree.evaluate({ not: ["yes"] }, c), false)
    compare(Tree.evaluate({ all: [["yes"], ["no"]] }, c), false)
    compare(Tree.evaluate({ any: [["no"], ["yes"]] }, c), true)
    compare(Tree.evaluate({ cmd: "ls" }, c), true)
    compare(Tree.evaluate({ cmd: "nope" }, c), false)
    compare(Tree.evaluate({ pkg: ["git", "vim"] }, c), false)
    compare(Tree.evaluate({ anyPkg: ["git", "vim"] }, c), true)
  }

  function test_evaluateUnknownIsThreeValued() {
    let c = ctx({ "[\"no\"]": false, "[\"yes\"]": true })
    compare(Tree.evaluate(["pending"], c), undefined)
    compare(Tree.evaluate({ not: ["pending"] }, c), undefined)
    compare(Tree.evaluate({ all: [["pending"], ["yes"]] }, c), undefined)
    compare(Tree.evaluate({ all: [["pending"], ["no"]] }, c), false)
    compare(Tree.evaluate({ any: [["pending"], ["no"]] }, c), undefined)
    compare(Tree.evaluate({ any: [["pending"], ["yes"]] }, c), true)
    c.pkgsKnown = false
    compare(Tree.evaluate({ pkg: "git" }, c), undefined)
  }

  function test_compare() {
    verify(Tree.compare("a", { eq: "a" }))
    verify(!Tree.compare("a", { ne: "a" }))
    verify(Tree.compare(2, { "in": [1, 2] }))
    verify(!Tree.compare(0, {}))
  }

  function test_collectLeaves() {
    let spec = JSON.stringify({
      "x": { label: "X", when: { all: [{ pkg: ["git"] }, { cmd: "ls" }, ["true"], { file: "~/f" }] } },
      "y": { label: "Y", checked: ["true"], disabled: { anyPkg: "vim" } }
    })
    let found = Tree.collectLeaves(Tree.parse(spec, ""), "/h")
    compare(found.pkgs, ["git"])
    compare(found.cmds, ["ls"])
    compare(found.procs.map(function(p) { return p.argv }), [["true"], ["test", "-f", "/h/f"]])
    compare(Tree.collectAnyPkgs(Tree.parse(spec, "")), ["vim"])
  }

  // Keybinds ---------------------------------------------------------------------------

  function test_keybinds() {
    let kdl = "input { keyboard { } }\n"
      + "binds {\n"
      + "  Mod+T hotkey-overlay-title=\"Open a \\\"Terminal\\\"\" { spawn \"ghostty\"; }\n"
      + "  Mod+Q { close-window; }\n"
      + "  Mod+X repeat=false { spawn \"sh\" \"-c\" \"a; b { c }\"; }\n"
      + "}\n"
      + "binds { Mod+1 { focus-workspace 1; } }\n"
    let binds = Keybinds.parse(Tree.stripComments(kdl))
    compare(binds.length, 4)
    compare(binds[0], { key: "Mod+T", title: "Open a \"Terminal\"", action: "spawn \"ghostty\"" })
    compare(binds[1], { key: "Mod+Q", title: "", action: "close-window" })
    compare(binds[2].action, "spawn \"sh\" \"-c\" \"a; b { c }\"")
    compare(binds[3].key, "Mod+1")
  }

  // The real files ---------------------------------------------------------------------

  function test_realMenu() {
    let text = readRepoFile("shell/Menu/menu.json")
    verify(text.length > 0, "could not read shell/Menu/menu.json (QML_XHR_ALLOW_FILE_READ=1?)")
    let tree = Tree.parse(text, "")
    compare(tree.error, "")
    let ids = Object.keys(tree.nodes)
    verify(ids.length > 50, ids.length)
    for (let i = 0; i < ids.length; i++) {
      let node = tree.nodes[ids[i]]
      // A dotted id whose parent is missing would silently show up at the top level.
      verify(node.parent === "" || tree.nodes[node.parent] !== undefined, ids[i] + ": no parent " + node.parent)
      if (node.alt) verify(tree.nodes[node.alt] !== undefined, ids[i] + ": alt " + node.alt + " is not a row")
    }
    let aliasTargets = Object.keys(tree.aliases)
    for (let j = 0; j < aliasTargets.length; j++)
      verify(tree.nodes[tree.aliases[aliasTargets[j]]] !== undefined)
  }

  function test_realKeybinds() {
    let text = readRepoFile("niri/mercury.kdl")
    verify(text.length > 0, "could not read niri/mercury.kdl")
    let binds = Keybinds.parse(Tree.stripComments(text))
    verify(binds.length > 20, binds.length)
    let seen = {}
    for (let i = 0; i < binds.length; i++) {
      verify(binds[i].action !== "", binds[i].key + " has no action")
      verify(!seen[binds[i].key], binds[i].key + " is bound twice")
      seen[binds[i].key] = true
    }
  }
}
