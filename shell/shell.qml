pragma ComponentBehavior: Bound

import QtQuick
import Quickshell
import qs.Services as S
import "Bar"
import "Menu"
import "Overlays"

// Mercury shell entry point. Each feature lives in its own folder; this file only
// instantiates them. Ownership and module contracts: docs/ARCHITECTURE.md.
// Run with:  qs -c mercury   (after bin/mercury-install links this folder)
ShellRoot {
  id: shell

  // Services is imported as S: Overlays/ has a Toggles type of its own.
  // Singletons start on first use. These run timers or IPC targets of their own
  // (low-battery warning, update checks, `media`, `flags`), so touch them at start.
  Component.onCompleted: {
    void S.Battery.present
    void S.Updates.count
    void S.Media.hasPlayer
    void S.Toggles.states
  }

  // True once the wallpaper is on screen: the startup cover lifts on it.
  property bool wallpaperUp: false

  Cover {
    ready: shell.wallpaperUp
  }

  Menu {
    id: menu
  }

  Clipboard {}
  Emoji {}
  ImagePicker {}
  Reminders {}
  Notifications {}
  Osd {}
  Polkit {}
  Fingerprint {}
  Lock {
    id: lockScreen
  }
  Sleep {
    lock: lockScreen
  }
  Idle {}
  Toggles {}
  Capture {}

  // One bar window per screen; Bar.qml holds the Variants, the shared state and the
  // `bar` IPC target.
  Bar {
    launcherWindow: menu
  }

  Variants {
    model: Quickshell.screens

    delegate: Dock {}
  }

  Variants {
    model: Quickshell.screens

    delegate: Background {
      onDisplayedChanged: if (primary && displayed !== "") shell.wallpaperUp = true
    }
  }
}
