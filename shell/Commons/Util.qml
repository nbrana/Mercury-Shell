pragma Singleton

import QtQuick
import Quickshell
import Quickshell.Io

// Shared helpers: argv-safe process runs (run, capture), optional-command checks
// (has, which) and colour maths for the Ui kit (alpha, mix). Stateless apart from
// captures in flight and the command-presence cache.
Singleton {
  id: root

  // name -> true/false once checked. Read through has(name), which is reactive.
  property var commands: ({})
  property var pendingCommands: ({})

  // Whether `name` is on PATH. Returns false until the first check finishes, then the
  // binding that called it re-evaluates. Use it to hide features whose command is missing.
  function has(name) {
    var known = root.commands[name]
    if (known === undefined) root.which(name, null)
    return known === true
  }

  // Checks PATH for `name` (fresh each call) and calls done(found) when known.
  function which(name, done) {
    if (root.pendingCommands[name] && !done) return
    var pending = root.pendingCommands
    pending[name] = true
    root.pendingCommands = pending
    root.capture(["sh", "-c", "command -v -- \"$1\"", "sh", String(name)], function(out, code) {
      var found = code === 0 && out.trim() !== ""
      var next = {}
      for (let key in root.commands) next[key] = root.commands[key]
      next[name] = found
      root.commands = next
      var still = root.pendingCommands
      delete still[name]
      root.pendingCommands = still
      if (done) done(found)
    })
  }

  // `c` with its alpha set to `a` (0..1).
  function alpha(c, a) {
    var col = root.toColor(c)
    return Qt.rgba(col.r, col.g, col.b, a)
  }

  // Linear blend from colour `a` to `b` by t (0 gives a, 1 gives b).
  function mix(a, b, t) {
    var x = root.toColor(a)
    var y = root.toColor(b)
    return Qt.rgba(x.r + (y.r - x.r) * t, x.g + (y.g - x.g) * t, x.b + (y.b - x.b) * t, x.a + (y.a - x.a) * t)
  }

  // Accepts a color or a colour string ("#rrggbb", "red") and returns a color value.
  function toColor(c) {
    return typeof c === "string" ? Qt.lighter(c, 1.0) : c
  }

  function clamp(v, lo, hi) {
    return Math.max(lo, Math.min(hi, v))
  }

  // Fire and forget. `command` is an argv list, never a shell string.
  function run(command) {
    Quickshell.execDetached(command)
  }

  // Run `command` and call done(stdout, exitCode) once it has exited. A command that cannot
  // start calls done("", 127).
  // options: { cwd: "/path" } runs it in that directory.
  function capture(command, done, options) {
    var props = { command: command, done: done }
    if (options && options.cwd) props.workingDirectory = String(options.cwd)
    captureComponent.createObject(root, props)
  }

  property Component captureComponent: Component {
    Process {
      id: proc

      // Starts on creation. Process.running defaults to false, so without this nothing runs.
      running: true
      property var done: null
      property string output: ""
      property bool outputDone: false
      property int code: -1
      property bool exited: false
      property bool started: false

      function settle() {
        if (!proc.outputDone || !proc.exited) return
        // A callback that throws must not keep the Process alive: free it either way.
        try {
          if (proc.done) proc.done(proc.output, proc.code)
        } finally {
          if (typeof proc.destroy === "function") proc.destroy()
        }
      }

      stdout: StdioCollector {
        onStreamFinished: {
          proc.output = text
          proc.outputDone = true
          proc.settle()
        }
      }

      onExited: (exitCode) => {
        proc.code = exitCode
        proc.exited = true
        proc.settle()
      }

      // A command that cannot start (binary not found) gets no exited or streamFinished
      // from Quickshell, only running going false without started. Report it the way a
      // shell does, exit code 127 and no output, so the caller hears back and this is freed.
      onStarted: proc.started = true
      onRunningChanged: {
        if (proc.running || proc.started || proc.exited) return
        proc.code = 127
        proc.outputDone = true
        proc.exited = true
        proc.settle()
      }
    }
  }
}
