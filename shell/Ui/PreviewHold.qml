import QtQuick

// Decides when a picker keeps its decoded previews, ported from Omarchy's image picker.
// Each card's preview is a full-card bitmap, several megabytes, and a dozen are decoded at
// a time. They are held while the picker is open and for `grace` after it closes, so a
// quick reopen shows at once, then released instead of being held for the life of the
// shell. Bind an Image's source to "" while `held` is false.
// API: active (the picker is open), grace (ms, 60000), held (read-only), warm() (hold for a
//      grace period without opening, as a preload does).
Item {
  id: root

  property bool active: false
  property int grace: 60000
  // Set apart from the timer: restarting a running Timer stops it first, and a held that
  // blinked off would unload every preview just to reload it.
  property bool lingering: false
  readonly property bool held: root.active || root.lingering

  function warm() {
    if (!root.active) root.linger()
  }

  function linger() {
    root.lingering = true
    graceTimer.restart()
  }

  onActiveChanged: {
    if (root.active) {
      graceTimer.stop()
      root.lingering = false
    } else {
      root.linger()
    }
  }

  Timer {
    id: graceTimer
    interval: root.grace
    onTriggered: root.lingering = false
  }
}
