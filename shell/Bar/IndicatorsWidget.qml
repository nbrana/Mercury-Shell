// Status glyphs for modes that are on (port of omarchy/shell/plugins/bar/widgets/
// Indicators.qml and plugins/bar/indicators/*). An active indicator shows; the
// inactive ones stay hidden until the pointer is over the widget or just beside it,
// where they would sit, and then show dimmed. Clicking an indicator toggles its mode.
//   Dnd                do not disturb (Notifier)              click: toggle
//   NightLight         night light (NightLight)               click: toggle
//   StayAwake          idle inhibit (StayAwake)               click: toggle
//   Reminder           pending reminders (ReminderStore)      click: reminders overlay
//   ScreenRecording    a recording runs (Recording, or gpu-screen-recorder / wf-recorder
//                      started elsewhere)                     click: stop; inactive: the
//                      capture menu. While recording, a glow follows the level of the
//                      microphone linked into the recorder (none without a microphone).
//   PasswordlessSudo   `mercury-security-sudo active` exits 0 click: `mercury-security-sudo
//                      off` in a terminal. Only shown while on, in the urgent colour.
//   PasswordlessLogin  `mercury-security-login active` exits 0; click: `... off` in a
//                      terminal. Only shown while on, in the urgent colour.
//   RemoteSession      a remote desktop server runs (wayvnc, gnome-remote-desktop, krdp,
//                      krfb). Status only; urgent colour.
// The security and remote probes poll (sudo 30 s, login 5 min, remote 10 s) and re-run
// whenever a Toggles flag changes, so a script can nudge them with
// `qs -c mercury ipc call flags sync`. A probe whose command is missing reads as off.
// Settings (on the bar entry): items (ids above, in order; default all of them),
// alwaysShow (true shows the inactive ones dimmed all the time).
// Vertical bars stack the glyphs.

pragma ComponentBehavior: Bound

import QtQuick
import Quickshell
import Quickshell.Services.Pipewire
import qs.Commons
import qs.Services
import qs.Ui
import "Glyphs.js" as Glyphs

Item {
  id: root

  property var bar: null
  property var settings: ({})
  property int orientation: Qt.Horizontal
  property string section: ""

  readonly property bool vertical: root.orientation === Qt.Vertical || (!!root.bar && root.bar.vertical === true)
  readonly property int thickness: root.bar && root.bar.thickness ? root.bar.thickness : Theme.barHeight
  readonly property int slot: UiStyle.space(22)
  readonly property string binDir: Quickshell.shellDir + "/../bin"
  // Process probes and the recorder stop only ever touch this user's processes; with no
  // USER in the environment they are skipped (the indicators read as off).
  readonly property string user: Quickshell.env("USER") || ""

  readonly property var knownIds: ["PasswordlessSudo", "PasswordlessLogin", "ScreenRecording", "RemoteSession", "Reminder", "NightLight", "Dnd", "StayAwake"]
  readonly property var ids: {
    var src = Array.isArray(root.settings.items) && root.settings.items.length > 0 ? root.settings.items
      : Array.isArray(root.settings.indicators) && root.settings.indicators.length > 0 ? root.settings.indicators
      : root.knownIds
    var out = []
    for (let i = 0; i < src.length; i++) {
      let raw = typeof src[i] === "string" ? src[i] : (src[i] && src[i].id ? String(src[i].id) : "")
      let id = root.canonical(raw)
      if (id !== "" && out.indexOf(id) === -1) out.push(id)
    }
    return out
  }
  readonly property bool alwaysShow: root.settings.alwaysShow === true
  // In the tray's drawer the widget only shows on hover anyway.
  readonly property bool reveal: root.alwaysShow || root.section === "tray" || root.revealHeld
  readonly property bool fixedAtStart: root.section === "left"

  // --- state ------------------------------------------------------------------
  property bool sudoOn: false
  property bool loginOn: false
  property var remoteServers: []
  property bool externalRecorder: false
  readonly property bool recording: Recording.active === true || root.externalRecorder
  property real micLevel: 0

  property bool zoneHovered: false
  property int itemsHovered: 0
  property bool revealHeld: false

  function canonical(id) {
    var t = String(id || "").replace(/^omarchy\./, "").toLowerCase()
    for (let i = 0; i < root.knownIds.length; i++) {
      if (root.knownIds[i].toLowerCase() === t) return root.knownIds[i]
    }
    return ""
  }

  function reminderTip() {
    var list = Array.isArray(ReminderStore.items) ? ReminderStore.items : []
    if (list.length === 0) return "No reminders (click to add one)"
    var next = list[0]
    var when = Number(next.at) > 0 ? Qt.formatDateTime(new Date(Number(next.at)), "ddd HH:mm") : ""
    return (list.length === 1 ? "1 reminder" : list.length + " reminders") + "\nNext: " + String(next.text || "") + (when !== "" ? " (" + when + ")" : "")
  }

  // { id, glyph, active, revealWhenInactive, tip, color, pressable } for one indicator.
  function info(id) {
    switch (id) {
    case "Dnd":
      return { id: id, glyph: Glyphs.DND, active: Notifier.dnd === true, revealWhenInactive: true,
        tip: Notifier.dnd === true ? "Allow notifications" : "Silence notifications", color: Theme.foreground, pressable: true }
    case "NightLight":
      return { id: id, glyph: Glyphs.NIGHT_LIGHT, active: NightLight.active === true, revealWhenInactive: true,
        tip: NightLight.active === true ? "Turn off night light" : "Turn on night light", color: Theme.foreground, pressable: true }
    case "StayAwake":
      return { id: id, glyph: Glyphs.STAY_AWAKE, active: StayAwake.active === true, revealWhenInactive: true,
        tip: StayAwake.active === true ? "Let the screen sleep" : "Stay awake", color: Theme.foreground, pressable: true }
    case "Reminder":
      return { id: id, glyph: Glyphs.REMINDER, active: (Number(ReminderStore.count) || 0) > 0, revealWhenInactive: true,
        tip: root.reminderTip(), color: Theme.warning, pressable: true }
    case "ScreenRecording":
      return { id: id, glyph: Glyphs.RECORDING, active: root.recording, revealWhenInactive: true,
        tip: root.recording ? "Stop recording" : "Screen recording", color: Theme.urgent, pressable: true }
    case "PasswordlessSudo":
      return { id: id, glyph: Glyphs.SUDO, active: root.sudoOn, revealWhenInactive: false,
        tip: "Passwordless sudo is on (click to turn it off)", color: Theme.urgent, pressable: true }
    case "PasswordlessLogin":
      return { id: id, glyph: Glyphs.UNLOCKED, active: root.loginOn, revealWhenInactive: false,
        tip: "Passwordless login is on (click to turn it off)", color: Theme.urgent, pressable: true }
    case "RemoteSession":
      return { id: id, glyph: Glyphs.REMOTE, active: root.remoteServers.length > 0, revealWhenInactive: false,
        tip: "Remote desktop server running: " + root.remoteServers.join(", "), color: Theme.urgent, pressable: false }
    }
    return null
  }

  readonly property var model: {
    var out = []
    for (let i = 0; i < root.ids.length; i++) {
      let x = root.info(root.ids[i])
      if (x) out.push(x)
    }
    return out
  }
  readonly property var activeList: root.model.filter(function(x) { return x.active })
  readonly property var inactiveList: root.model.filter(function(x) { return !x.active && x.revealWhenInactive })

  function terminal(title, argv) {
    Util.run(["xdg-terminal-exec", "--title=" + title, "-e", "bash", "-c",
      '"$@"; echo; read -r -p "Press Enter to close " _', "bash"].concat(argv))
  }

  function press(id) {
    switch (id) {
    case "Dnd":
      if (typeof Notifier.toggleDnd === "function") Notifier.toggleDnd()
      break
    case "NightLight":
      if (typeof NightLight.toggle === "function") NightLight.toggle()
      break
    case "StayAwake":
      if (typeof StayAwake.toggle === "function") StayAwake.toggle()
      break
    case "Reminder":
      Util.run(["qs", "-c", "mercury", "ipc", "call", "reminders", "toggle"])
      break
    case "ScreenRecording":
      if (Recording.active === true && typeof Recording.stop === "function") Recording.stop()
      else if (root.externalRecorder) {
        if (root.user !== "") Util.capture(["pkill", "-INT", "-x", "-u", root.user, "gpu-screen-reco|wf-recorder"], function() { root.probeRecorder() })
      }
      else Util.run(["qs", "-c", "mercury", "ipc", "call", "capture", "openMenu"])
      break
    case "PasswordlessSudo":
      root.terminal("Passwordless sudo", [root.binDir + "/mercury-security-sudo", "off"])
      break
    case "PasswordlessLogin":
      root.terminal("Passwordless login", [root.binDir + "/mercury-security-login", "off"])
      break
    }
  }

  // --- probes -----------------------------------------------------------------

  function probeSudo() {
    Util.capture([root.binDir + "/mercury-security-sudo", "active"], function(out, code) { root.sudoOn = code === 0 })
  }

  function probeLogin() {
    Util.capture([root.binDir + "/mercury-security-login", "active"], function(out, code) { root.loginOn = code === 0 })
  }

  // Remote desktop servers owned by this user (process names are cut to 15 characters).
  function probeRemote() {
    if (!Util.has("pgrep") || root.user === "") return
    Util.capture(["pgrep", "-l", "-u", root.user, "^(wayvnc|gnome-remote-de|krdpserver|krfb)$"], function(out, code) {
      var names = []
      var lines = String(out || "").split("\n")
      for (let i = 0; i < lines.length; i++) {
        let name = lines[i].trim().split(/\s+/)[1] || ""
        if (name === "gnome-remote-de") name = "gnome-remote-desktop"
        if (name !== "" && names.indexOf(name) === -1) names.push(name)
      }
      if (JSON.stringify(names) !== JSON.stringify(root.remoteServers)) root.remoteServers = names
    })
  }

  function probeRecorder() {
    if (!Util.has("pgrep") || root.user === "") return
    Util.capture(["pgrep", "-x", "-u", root.user, "gpu-screen-reco|wf-recorder"], function(out, code) {
      root.externalRecorder = code === 0 && Recording.active !== true
    })
  }

  function probeAll() {
    if (root.ids.indexOf("PasswordlessSudo") !== -1) root.probeSudo()
    if (root.ids.indexOf("PasswordlessLogin") !== -1) root.probeLogin()
    if (root.ids.indexOf("RemoteSession") !== -1) root.probeRemote()
    if (root.ids.indexOf("ScreenRecording") !== -1) root.probeRecorder()
  }

  Component.onCompleted: Qt.callLater(root.probeAll)

  Connections {
    target: Toggles
    function onFlagChanged(name, on) { root.probeAll() }
  }

  Timer {
    interval: 10000
    running: root.ids.indexOf("RemoteSession") !== -1 || root.ids.indexOf("ScreenRecording") !== -1
    repeat: true
    onTriggered: {
      if (root.ids.indexOf("RemoteSession") !== -1) root.probeRemote()
      if (root.ids.indexOf("ScreenRecording") !== -1) root.probeRecorder()
    }
  }

  Timer {
    interval: 30000
    running: root.ids.indexOf("PasswordlessSudo") !== -1
    repeat: true
    onTriggered: root.probeSudo()
  }

  Timer {
    interval: 300000
    running: root.ids.indexOf("PasswordlessLogin") !== -1
    repeat: true
    onTriggered: root.probeLogin()
  }

  // --- recording microphone glow ------------------------------------------------
  // The microphone is the source linked into the recorder's own capture stream, not
  // whatever the default input is now; desktop audio comes from a sink and is left out.
  readonly property bool listening: root.recording && root.ids.indexOf("ScreenRecording") !== -1
  readonly property var captureStreams: {
    if (!root.listening || !Pipewire.nodes) return []
    var nodes = Pipewire.nodes.values
    var out = []
    for (let i = 0; i < nodes.length; i++) {
      if (nodes[i] && nodes[i].isStream && !nodes[i].isSink) out.push(nodes[i])
    }
    return out
  }
  readonly property var recordedMicrophone: {
    if (!root.listening || !Pipewire.linkGroups) return null
    var groups = Pipewire.linkGroups.values
    for (let i = 0; i < groups.length; i++) {
      let source = groups[i].source
      let stream = groups[i].target
      if (!source || !stream || !root.isRecorder(stream)) continue
      if (source.isSink || source.isStream || !source.audio) continue
      return source
    }
    return null
  }

  function isRecorder(node) {
    var binary = node.properties ? String(node.properties["application.process.binary"] || "") : ""
    return binary === "gpu-screen-recorder" || binary === "wf-recorder"
  }

  // The peak is on PipeWire's cubic scale: 60 * log10 is dBFS. -45 (a quiet room) to
  // -15 (speech near the microphone) spans the glow; it rises at once and falls slowly.
  function followPeak(peak) {
    var level = peak > 0 ? Util.clamp((60 * Math.log(peak) / Math.LN10 + 45) / 30, 0, 1) : 0
    root.micLevel = level > root.micLevel ? level : root.micLevel + (level - root.micLevel) * 0.15
  }

  onRecordedMicrophoneChanged: if (!root.recordedMicrophone) root.micLevel = 0

  PwObjectTracker {
    objects: root.captureStreams
  }

  PwNodePeakMonitor {
    node: root.recordedMicrophone
    enabled: !!root.recordedMicrophone
    onPeakChanged: root.followPeak(peak)
  }

  // --- hover reveal -------------------------------------------------------------

  function syncReveal() {
    if (root.zoneHovered || root.itemsHovered > 0) {
      hideTimer.stop()
      root.revealHeld = true
    } else {
      hideTimer.restart()
    }
  }

  Timer {
    id: hideTimer
    interval: 160
    onTriggered: if (!root.zoneHovered && root.itemsHovered === 0) root.revealHeld = false
  }

  // --- layout -------------------------------------------------------------------
  //   fixedAtStart:  [active][inactive ->]     otherwise: [<- inactive][active]
  readonly property real activeLength: root.activeList.length * root.slot
  readonly property real inactiveFull: root.inactiveList.length * root.slot
  readonly property real inactiveLength: root.reveal ? root.inactiveFull : 0
  readonly property real totalLength: root.activeLength + root.inactiveLength

  // Keeps one slot of room when nothing shows, so there is a real target left of the
  // clock to hover (as Omarchy does). Without it the zone had no solid edge to start from.
  readonly property real minLength: root.slot
  implicitWidth: root.vertical ? root.thickness : Math.max(root.totalLength, root.minLength)
  implicitHeight: root.vertical ? Math.max(root.totalLength, root.minLength) : Math.min(root.thickness, UiStyle.space(26))

  // Where the hidden ones would show: hovering there reveals them. It reaches past the
  // widget on the side they grow toward (half as far once revealed, since a centred
  // box shifts by half the growth).
  Item {
    id: zone
    z: -1
    readonly property real reach: root.inactiveFull * (root.reveal ? 0.5 : 1)
    readonly property real start: root.fixedAtStart ? 0 : -reach
    readonly property real length: Math.max(root.totalLength, root.minLength) + reach
    x: root.vertical ? 0 : start
    y: root.vertical ? start : 0
    width: root.vertical ? root.width : Math.max(length, root.slot)
    height: root.vertical ? Math.max(length, root.slot) : root.height

    HoverHandler {
      onHoveredChanged: {
        root.zoneHovered = hovered
        root.syncReveal()
      }
    }
  }

  Grid {
    id: activeGrid
    readonly property real at: root.fixedAtStart ? 0 : root.inactiveLength
    x: root.vertical ? 0 : at
    y: root.vertical ? at : 0
    columns: root.vertical ? 1 : Math.max(1, root.activeList.length)

    Repeater {
      model: root.activeList
      IndicatorGlyph {
        dimmed: false
      }
    }
  }

  Item {
    id: inactiveArea
    readonly property real at: root.fixedAtStart ? root.activeLength : 0
    x: root.vertical ? 0 : at
    y: root.vertical ? at : 0
    width: root.vertical ? root.width : root.inactiveLength
    height: root.vertical ? root.inactiveLength : root.height
    clip: true

    Grid {
      // Reads outward from the active block.
      readonly property real offset: root.fixedAtStart ? 0 : root.inactiveLength - root.inactiveFull
      x: root.vertical ? 0 : offset
      y: root.vertical ? offset : 0
      columns: root.vertical ? 1 : Math.max(1, root.inactiveList.length)
      layoutDirection: root.fixedAtStart ? Qt.LeftToRight : Qt.RightToLeft

      Repeater {
        model: root.reveal ? root.inactiveList : []
        IndicatorGlyph {
          dimmed: true
        }
      }
    }
  }

  component IndicatorGlyph: Item {
    id: glyph

    required property var modelData
    property bool dimmed: false
    readonly property bool isRecording: glyph.modelData.id === "ScreenRecording" && !glyph.dimmed

    width: root.vertical ? root.thickness : root.slot
    height: root.vertical ? root.slot : root.height

    // Recording: a glow behind the glyph follows the recorded microphone.
    Rectangle {
      readonly property real size: label.paintedHeight * (1 + 0.6 * root.micLevel)
      visible: glyph.isRecording && root.micLevel > 0.02
      anchors.centerIn: parent
      width: size
      height: size
      radius: size / 2
      color: glyph.modelData.color
      opacity: 0.45 * root.micLevel
    }

    Text {
      id: label
      anchors.centerIn: parent
      text: glyph.modelData.glyph
      color: glyph.dimmed ? Theme.foreground : glyph.modelData.color
      opacity: glyph.dimmed ? 0.45 : 1
      font.family: Theme.iconFamily
      font.pixelSize: Theme.fontSize
    }

    MouseArea {
      id: glyphMouse
      anchors.fill: parent
      hoverEnabled: true
      enabled: true
      cursorShape: glyph.modelData.pressable ? Qt.PointingHandCursor : Qt.ArrowCursor
      onContainsMouseChanged: {
        root.itemsHovered = Math.max(0, root.itemsHovered + (containsMouse ? 1 : -1))
        root.syncReveal()
      }
      Component.onDestruction: if (glyphMouse.containsMouse) root.itemsHovered = Math.max(0, root.itemsHovered - 1)
      onClicked: if (glyph.modelData.pressable) root.press(glyph.modelData.id)
    }

    BarTooltip {
      target: glyph
      bar: root.bar
      text: glyph.modelData.tip
      shown: glyphMouse.containsMouse
    }
  }
}
