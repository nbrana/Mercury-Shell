pragma Singleton

import QtQuick
import Quickshell
import Quickshell.Io

// Shared helpers. Stateless apart from captures in flight.
Singleton {
  id: root

  // Fire and forget. `command` is an argv list, never a shell string.
  function run(command) {
    Quickshell.execDetached(command)
  }

  // Run `command` and call done(stdout, exitCode) once it has exited.
  function capture(command, done) {
    captureComponent.createObject(root, { command: command, done: done })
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

      function settle() {
        if (!proc.outputDone || !proc.exited) return
        if (proc.done) proc.done(proc.output, proc.code)
        if (typeof proc.destroy === "function") proc.destroy()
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
    }
  }
}
