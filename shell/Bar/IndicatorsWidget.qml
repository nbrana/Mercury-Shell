import QtQuick
import qs.Commons
import qs.Services
import "Glyphs.js" as Glyphs

// Glyphs for the states that are on: do not disturb, night light, stay awake,
// screen recording, and pending reminders. Each shows only while its state is on.
// Port of omarchy/shell/plugins/bar/widgets/Indicators.qml, without its hover-reveal
// and without the inactive icons. The services belong to other owners, so every
// read is defensive. Clicks call the service, or the reminders overlay over IPC.
Row {
  id: root

  // The owning PanelWindow (Bar.qml). Set by WidgetSlot.
  property var bar: null

  readonly property bool dnd: Notifier.dnd === true
  readonly property bool nightLight: NightLight.active === true
  readonly property bool stayAwake: StayAwake.active === true
  readonly property bool recording: Recording.active === true
  readonly property int reminders: Number(ReminderStore.count) || 0

  spacing: 8

  component Indicator: Text {
    id: indicator
    property var onPress: null
    color: Theme.foreground
    font.family: Theme.iconFamily
    font.pixelSize: Theme.fontSize

    MouseArea {
      anchors.fill: parent
      cursorShape: Qt.PointingHandCursor
      onClicked: if (indicator.onPress) indicator.onPress()
    }
  }

  Indicator {
    visible: root.dnd
    text: Glyphs.DND
    onPress: function() { if (typeof Notifier.toggleDnd === "function") Notifier.toggleDnd() }
  }

  Indicator {
    visible: root.nightLight
    text: Glyphs.NIGHT_LIGHT
    onPress: function() { if (typeof NightLight.toggle === "function") NightLight.toggle() }
  }

  Indicator {
    visible: root.stayAwake
    text: Glyphs.STAY_AWAKE
    onPress: function() { if (typeof StayAwake.toggle === "function") StayAwake.toggle() }
  }

  Indicator {
    visible: root.recording
    text: Glyphs.RECORDING
    color: Theme.urgent
    onPress: function() { if (typeof Recording.stop === "function") Recording.stop() }
  }

  Indicator {
    visible: root.reminders > 0
    text: Glyphs.REMINDER
    color: Theme.warning
    onPress: function() { Util.run(["qs", "-c", "mercury", "ipc", "call", "reminders", "toggle"]) }
  }
}
