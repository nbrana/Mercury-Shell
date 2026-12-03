pragma Singleton

import QtQuick
import Quickshell

// Tells every WallClock to re-read the time now: after resume from sleep (Overlays/Sleep)
// or when the system clock was stepped. API: resync(), signal resynced().
Singleton {
  id: root

  signal resynced()

  function resync() {
    root.resynced()
  }
}
