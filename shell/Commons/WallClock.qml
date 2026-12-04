import QtQuick

// A clock that ticks on the minute (or second), standing in for Quickshell's SystemClock.
// SystemClock schedules its next tick from local wall time; in the hour repeated when
// daylight saving ends, that target resolves to the first pass through the hour, the
// delay comes out negative, QTimer rearms at 1 ms, and the log floods for the whole hour.
// Epoch milliseconds never repeat, so every delay here stays within one step. Ported from
// Omarchy's clock panel (WallClock.qml).
// A timer started before suspend keeps counting down its old interval, so every
// WallClock re-reads the time when WallClockSync.resync() is called (Sleep does it on
// resume).
// API: step (ms between ticks: 1000 for seconds, 60000 for minutes, the default), date,
//      resync().
Timer {
  id: root

  property int step: 60000
  property date date: new Date()

  function arm() {
    // A little past the boundary: a coarse timer may fire a few ms early, which would
    // read the time before the minute changed.
    root.interval = Math.max(1, root.step - Date.now() % root.step + 15)
    root.restart()
  }

  function resync() {
    root.date = new Date()
    root.arm()
  }

  onStepChanged: root.arm()
  onTriggered: {
    root.date = new Date()
    root.arm()
  }
  Component.onCompleted: root.arm()

  property Connections syncHook: Connections {
    target: WallClockSync
    function onResynced() { root.resync() }
  }
}
