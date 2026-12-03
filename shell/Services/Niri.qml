pragma Singleton

import QtQuick
import Quickshell
import Quickshell.Io
import qs.Commons

// niri state and actions. State comes from `niri msg --json event-stream` (one JSON
// object per line, starting with the current state). One-off reads use
// `niri msg -j <request>`. Field names follow niri's IPC (snake_case in JSON).
Singleton {
  id: root

  // [{ id, idx, name, output, isActive, isFocused, isUrgent, activeWindowId }]
  property var workspaces: []
  // [{ id, title, appId, pid, workspaceId, isFocused, isFloating, isUrgent }]
  property var windows: []
  // output name -> { name, make, model, width, height, scale, x, y }
  property var outputs: ({})
  property var keyboardLayouts: []
  property int keyboardLayoutIndex: 0
  // Name of the active keyboard layout ("English (US)"), "" until known.
  readonly property string keyboardLayout: root.keyboardLayouts[root.keyboardLayoutIndex] || ""
  property bool overviewOpen: false
  // Output holding the focused workspace; "" until the first event arrives.
  property string focusedOutput: ""
  // The focused window object, or null.
  property var focusedWindow: null
  // ShellScreen for focusedOutput, or null. Use this to place overlays.
  readonly property var focusedScreen: screenNamed(focusedOutput)

  function screenNamed(name) {
    if (!name) return null
    var screens = Quickshell.screens
    for (let i = 0; i < screens.length; i++) {
      if (screens[i].name === name) return screens[i]
    }
    return null
  }

  function mapWorkspace(w) {
    return {
      id: w.id,
      idx: w.idx,
      name: w.name || "",
      output: w.output || "",
      isActive: !!w.is_active,
      isFocused: !!w.is_focused,
      isUrgent: !!w.is_urgent,
      activeWindowId: w.active_window_id === undefined ? null : w.active_window_id
    }
  }

  function mapWindow(w) {
    return {
      id: w.id,
      title: w.title || "",
      appId: w.app_id || "",
      pid: w.pid || 0,
      workspaceId: w.workspace_id === undefined ? null : w.workspace_id,
      isFocused: !!w.is_focused,
      isFloating: !!w.is_floating,
      isUrgent: !!w.is_urgent
    }
  }

  function refreshFocus() {
    var output = ""
    var i
    for (i = 0; i < root.workspaces.length; i++) {
      if (root.workspaces[i].isFocused) output = root.workspaces[i].output
    }
    if (output === "") {
      for (i = 0; i < root.workspaces.length; i++) {
        if (root.workspaces[i].isActive) output = root.workspaces[i].output
      }
    }
    root.focusedOutput = output

    var focused = null
    for (i = 0; i < root.windows.length; i++) {
      if (root.windows[i].isFocused) focused = root.windows[i]
    }
    root.focusedWindow = focused
  }

  function handleEvent(line) {
    var event = null
    try {
      event = JSON.parse(line)
    } catch (e) {
      return
    }
    if (!event || typeof event !== "object") return

    var name = Object.keys(event)[0]
    var data = event[name]

    if (name === "WorkspacesChanged") {
      root.workspaces = data.workspaces.map(root.mapWorkspace)
      root.refreshFocus()
    } else if (name === "WorkspaceActivated") {
      let activatedOutput = ""
      for (let i = 0; i < root.workspaces.length; i++) {
        if (root.workspaces[i].id === data.id) activatedOutput = root.workspaces[i].output
      }
      root.workspaces = root.workspaces.map(function(ws) {
        return Object.assign({}, ws, {
          isActive: ws.output === activatedOutput ? ws.id === data.id : ws.isActive,
          isFocused: data.focused ? ws.id === data.id : ws.isFocused
        })
      })
      root.refreshFocus()
    } else if (name === "WorkspaceActiveWindowChanged") {
      root.workspaces = root.workspaces.map(function(ws) {
        return ws.id === data.workspace_id ? Object.assign({}, ws, { activeWindowId: data.active_window_id }) : ws
      })
    } else if (name === "WorkspaceUrgencyChanged") {
      root.workspaces = root.workspaces.map(function(ws) {
        return ws.id === data.id ? Object.assign({}, ws, { isUrgent: !!data.urgent }) : ws
      })
    } else if (name === "WindowsChanged") {
      root.windows = data.windows.map(root.mapWindow)
      root.refreshFocus()
    } else if (name === "WindowOpenedOrChanged") {
      let incoming = root.mapWindow(data.window)
      let next = root.windows.filter(function(w) { return w.id !== incoming.id })
      if (incoming.isFocused) {
        next = next.map(function(w) { return Object.assign({}, w, { isFocused: false }) })
      }
      next.push(incoming)
      root.windows = next
      root.refreshFocus()
    } else if (name === "WindowClosed") {
      root.windows = root.windows.filter(function(w) { return w.id !== data.id })
      root.refreshFocus()
    } else if (name === "WindowFocusChanged") {
      root.windows = root.windows.map(function(w) {
        return Object.assign({}, w, { isFocused: w.id === data.id })
      })
      root.refreshFocus()
    } else if (name === "WindowUrgencyChanged") {
      root.windows = root.windows.map(function(w) {
        return w.id === data.id ? Object.assign({}, w, { isUrgent: !!data.urgent }) : w
      })
    } else if (name === "KeyboardLayoutsChanged") {
      root.keyboardLayouts = data.keyboard_layouts.names
      root.keyboardLayoutIndex = data.keyboard_layouts.current_idx
    } else if (name === "KeyboardLayoutSwitched") {
      root.keyboardLayoutIndex = data.idx
    } else if (name === "OverviewOpenedOrClosed") {
      root.overviewOpen = !!data.is_open
    } else if (name === "OutputsChanged") {
      root.refreshOutputs()
    }
  }

  // One-off JSON request, e.g. root.request(["outputs"], function(data) { ... }).
  function request(args, done) {
    Util.capture(["niri", "msg", "-j"].concat(args), function(text) {
      var value = null
      try {
        value = JSON.parse(text)
      } catch (e) {
        value = null
      }
      if (done) done(value)
    })
  }

  function refreshOutputs() {
    root.request(["outputs"], function(data) {
      if (!data || typeof data !== "object") return
      var map = {}
      for (let name in data) {
        let o = data[name]
        let l = o.logical || {}
        map[name] = {
          name: name,
          make: o.make || "",
          model: o.model || "",
          width: l.width || 0,
          height: l.height || 0,
          scale: l.scale || 1,
          x: l.x || 0,
          y: l.y || 0
        }
      }
      root.outputs = map
    })
  }

  // Run `niri msg action <args...>`, e.g. action(["fullscreen-window"]).
  function action(args) {
    Util.run(["niri", "msg", "action"].concat(args))
  }

  // Focus a workspace from its object: moves to its monitor, then focuses its index.
  function focusWorkspace(ws) {
    Util.run(["sh", "-c",
      "niri msg action focus-monitor \"$1\" && niri msg action focus-workspace \"$2\"",
      "sh", ws.output, String(ws.idx)])
  }

  // Keyboard layout: "next", "prev" or a layout index (niri's switch-layout).
  function switchLayout(target) {
    action(["switch-layout", String(target)])
  }

  function focusWindow(id) {
    action(["focus-window", "--id", String(id)])
  }

  function closeWindow(id) {
    action(["close-window", "--id", String(id)])
  }

  Component.onCompleted: refreshOutputs()

  Process {
    id: stream
    command: ["niri", "msg", "--json", "event-stream"]
    running: true

    stdout: SplitParser {
      onRead: (line) => root.handleEvent(line)
    }
  }
}
