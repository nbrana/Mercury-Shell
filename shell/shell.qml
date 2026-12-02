import Quickshell
import "Bar"
import "Menu"
import "Overlays"

// Mercury shell entry point. Each feature lives in its own folder; this file only
// instantiates them. Ownership and module contracts: docs/ARCHITECTURE.md.
// Run with:  qs -c mercury   (after bin/mercury-install links this folder)
ShellRoot {
  id: shell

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
  Lock {
    id: lockScreen
  }
  Sleep {
    lock: lockScreen
  }
  Idle {}
  Toggles {}
  Capture {}

  Variants {
    model: Quickshell.screens

    delegate: Bar {
      launcherWindow: menu
    }
  }

  Variants {
    model: Quickshell.screens

    delegate: Dock {}
  }

  Variants {
    model: Quickshell.screens

    delegate: Background {}
  }
}
