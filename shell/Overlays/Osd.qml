pragma ComponentBehavior: Bound

import QtQuick
import Quickshell
import Quickshell.Io
import Quickshell.Wayland
import qs.Commons
import qs.Services
import qs.Ui

// On-screen display on the focused output. Port of omarchy/shell/plugins/osd. Two kinds:
//   progress  an icon, a bar and a readout (volume, brightness, keyboard backlight)
//   message   an icon and a line of text (media track changes, script notices)
// Volume goes through Services/Audio, brightness and the keyboard backlight through
// brightnessctl. Brightness steps follow Omarchy: 1% at or below 5%, otherwise 5%, never
// under 1%. The keyboard backlight (the first *kbd_backlight* LED) steps by a tenth of its
// range; `cycle` wraps from full to off. A missing brightnessctl, or a machine with no
// such device, shows a message instead of failing silently.
// Media: every Media action (play, pause, next, source switch) shows the track it lands
// on, through Media.feedback. Config `osd.media` false turns that off.
// IPC target `osd` (each change returns "ok", or "invalid" for an unknown action):
//   osd show <payloadJson>   {icon, message, value, max, progressText, duration}; with a
//                            value and no message it is a progress OSD. icon is a name
//                            (volume, volume-muted, brightness, keyboard, microphone,
//                            microphone-muted, media, media-play, media-pause, media-next,
//                            media-previous, media-source, touchpad, power, ...) or a glyph.
//                            duration is in ms (default 1200; 0 keeps it up until close).
//   osd close | state
//   osd volume <up|down|mute|N+|N-|N|max|min>        N in percent; 1+ and 1- are the
//                                                    precise keys (+N and -N work too)
//   osd brightness <up|down|N+|N-|N|max|min>         max is 100%, min 1%
//   osd keyboard <up|down|cycle|off>
//   osd microphone <mute|up|down|N+|N-|N>
// bin/mercury-osd wraps these for scripts.
Item {
  id: root

  readonly property int volumeStep: 5
  readonly property int defaultDuration: 1200
  readonly property string kbdDevice: "*kbd_backlight*"

  property bool opened: false
  property string icon: ""
  property string iconKey: ""
  property string message: ""
  property bool hasProgress: true
  property int value: 0
  property int maxValue: 100
  property int duration: root.defaultDuration
  readonly property int percent: root.hasProgress ? Math.round(root.value * 100 / Math.max(1, root.maxValue)) : 0
  readonly property bool mediaOsd: root.iconKey.indexOf("media") === 0 || root.iconKey.indexOf("player") === 0

  // Icon name -> Nerd Font glyph. Anything else non-empty is used as given (a glyph).
  function iconFor(name, pct) {
    var n = String(name || "").toLowerCase()
    var glyphs = {
      "volume-muted": "\u{eee8}", "volume-mute": "\u{eee8}", "muted": "\u{eee8}", "mute": "\u{eee8}",
      "volume-low": "\u{f026}", "volume-medium": "\u{f027}", "volume-high": "\u{f028}", "volume": "\u{f028}",
      "microphone-muted": "\u{f036d}", "microphone-off": "\u{f036d}", "mic-muted": "\u{f036d}", "mic-off": "\u{f036d}",
      "microphone": "\u{f036c}", "mic": "\u{f036c}",
      "keyboard": "\u{f030c}", "keyboard-off": "\u{f030c}",
      "brightness": "\u{f0379}", "display": "\u{f0379}",
      "touchpad": "\u{f07f8}", "touch": "\u{f0741}", "touchscreen": "\u{f0741}",
      "reboot": "\u{f0709}", "restart": "\u{f0709}",
      "shutdown": "\u{f0425}", "power": "\u{f0425}", "poweroff": "\u{f0425}",
      "logout": "\u{f0343}", "leave": "\u{f0343}",
      "media": "\u{f075a}", "player": "\u{f075a}", "media-source": "\u{f075a}", "player-source": "\u{f075a}",
      "media-play": "\u{f040a}", "player-play": "\u{f040a}",
      "media-pause": "\u{f03e4}", "player-pause": "\u{f03e4}",
      "media-next": "\u{f04ad}", "player-next": "\u{f04ad}",
      "media-previous": "\u{f04ae}", "player-previous": "\u{f04ae}",
      "info": "\u{f02fc}", "warning": "\u{f0026}", "error": "\u{f0159}"
    }
    if (glyphs[n] !== undefined) return glyphs[n]
    if (n.length > 0) return String(name)
    return root.volumeGlyph(pct, false)
  }

  function volumeGlyph(pct, muted) {
    if (muted || pct <= 0) return root.iconFor("volume-muted", 0)
    if (pct <= 33) return root.iconFor("volume-low", pct)
    if (pct <= 66) return root.iconFor("volume-medium", pct)
    return root.iconFor("volume-high", pct)
  }

  // The one entry point every OSD goes through.
  function showState(iconName, text, val, max, progressText, ms) {
    var maxNum = Math.max(1, parseInt(max === undefined || max === "" ? "100" : String(max), 10) || 100)
    var parsed = parseInt(val === undefined || val === null ? "" : String(val), 10)
    var progress = String(text || "") === "" && !isNaN(parsed)
    root.hasProgress = progress
    root.maxValue = maxNum
    root.value = progress ? Util.clamp(parsed, 0, maxNum) : 0
    var pct = progress ? Math.round(root.value * 100 / maxNum) : -1
    root.iconKey = String(iconName || "").toLowerCase()
    root.icon = root.iconFor(iconName, pct)
    root.message = String(text || (progress ? (progressText || pct + "%") : ""))
    var d = parseInt(ms === undefined || ms === "" ? String(root.defaultDuration) : String(ms), 10)
    root.duration = isNaN(d) ? root.defaultDuration : Math.max(0, d)
    root.opened = true
    if (root.duration > 0) hide.restart()
    else hide.stop()
  }

  function showPayload(payloadJson) {
    var p
    try {
      p = JSON.parse(String(payloadJson || "{}"))
    } catch (e) {
      return "invalid"
    }
    if (!p || typeof p !== "object") return "invalid"
    root.showState(p.icon || "", p.message || "", p.value, p.max, p.progressText || "", p.duration)
    return "ok"
  }

  function showProgress(iconName, pct) {
    root.showState(iconName, "", Math.round(pct), 100, "", root.defaultDuration)
  }

  function showMessage(iconName, text) {
    root.showState(iconName, text, "", 100, "", root.defaultDuration)
  }

  // "+N" or "N+" -> up N, "-N" or "N-" -> down N (brightnessctl style, which also keeps a
  // leading dash away from the qs command line), "N" -> set to N. Percent; a trailing % is
  // allowed. Returns { rel } or { abs }, or null.
  function parseAmount(action) {
    var m = String(action || "").trim().match(/^([+-]?)(\d{1,3})%?([+-]?)$/)
    if (!m || (m[1] && m[3])) return null
    var n = parseInt(m[2], 10)
    var sign = m[1] || m[3]
    if (sign === "+") return { rel: n }
    if (sign === "-") return { rel: -n }
    return { abs: n }
  }

  // Services/Audio: `volume` is 0 to 1; `muted`, `setVolume(v)`, `toggleMute()`.
  function changeVolume(action) {
    if (Audio.hasSink !== true) {
      root.showMessage("volume-muted", "No audio output")
      return "ok"
    }
    var current = Math.round(Number(Audio.volume) * 100)
    if (!isFinite(current)) current = 0
    if (action === "mute") {
      let willMute = Audio.muted !== true
      Audio.toggleMute()
      root.showState(willMute ? "volume-muted" : root.volumeKey(current), "", current, 100, "", root.defaultDuration)
      return "ok"
    }
    var next
    if (action === "up") next = current + root.volumeStep
    else if (action === "down") next = current - root.volumeStep
    else if (action === "max") next = 100
    else if (action === "min") next = 0
    else {
      let amount = root.parseAmount(action)
      if (!amount) return "invalid"
      next = amount.abs !== undefined ? amount.abs : current + amount.rel
    }
    next = Util.clamp(next, 0, 100)
    // Raising or lowering the volume also unmutes, as Omarchy's volume keys do.
    if (Audio.muted === true && next > 0) Audio.setMuted(false)
    Audio.setVolume(next / 100)
    root.showState(root.volumeKey(next), "", next, 100, "", root.defaultDuration)
    return "ok"
  }

  function volumeKey(pct) {
    if (pct <= 0) return "volume-muted"
    if (pct <= 33) return "volume-low"
    if (pct <= 66) return "volume-medium"
    return "volume-high"
  }

  function changeMicrophone(action) {
    if (Audio.hasSource !== true) {
      root.showMessage("microphone-muted", "No microphone")
      return "ok"
    }
    var current = Math.round(Number(Audio.sourceVolume) * 100)
    if (!isFinite(current)) current = 0
    if (action === "mute") {
      let willMute = Audio.sourceMuted !== true
      Audio.toggleSourceMute()
      root.showMessage(willMute ? "microphone-muted" : "microphone", willMute ? "Microphone muted" : "Microphone on")
      return "ok"
    }
    var next
    if (action === "up") next = current + root.volumeStep
    else if (action === "down") next = current - root.volumeStep
    else {
      let amount = root.parseAmount(action)
      if (!amount) return "invalid"
      next = amount.abs !== undefined ? amount.abs : current + amount.rel
    }
    next = Util.clamp(next, 0, 100)
    if (Audio.sourceMuted === true && next > 0) Audio.setSourceMuted(false)
    Audio.setSourceVolume(next / 100)
    root.showProgress(next > 0 ? "microphone" : "microphone-muted", next)
    return "ok"
  }

  // Fields of `brightnessctl -m`: device,class,current,percent,max.
  function parseMachine(output) {
    var fields = String(output || "").split("\n")[0].split(",")
    if (fields.length < 5) return null
    var cur = parseInt(fields[2], 10)
    var pct = parseInt(fields[3], 10)
    var max = parseInt(fields[4], 10)
    if (isNaN(cur) || isNaN(pct) || isNaN(max)) return null
    return { device: fields[0], current: cur, percent: pct, max: max }
  }

  function stepBrightness(current, action) {
    var target
    if (action === "up") target = current < 5 ? current + 1 : current + 5
    else if (action === "down") target = current <= 5 ? current - 1 : current - 5
    else if (action === "max") target = 100
    else if (action === "min") target = 1
    else {
      let amount = root.parseAmount(action)
      if (!amount) return -1
      target = amount.abs !== undefined ? amount.abs : current + amount.rel
    }
    return Util.clamp(target, 1, 100)
  }

  function needBrightnessctl() {
    if (Util.commands["brightnessctl"] === false) {
      root.showMessage("brightness", "Install brightnessctl")
      return true
    }
    return false
  }

  // The backlight brightnessctl picked the first time, and its maximum. Once known, a key
  // press reads the level from sysfs here and runs one brightnessctl (the write) instead of
  // two, as Omarchy's in-shell brightness keys do.
  property string backlightDevice: ""
  property int backlightMax: 0

  FileView {
    id: backlightLevel
    path: root.backlightDevice !== "" ? "/sys/class/backlight/" + root.backlightDevice + "/brightness" : ""
    blockLoading: true
    printErrors: false
  }

  function cachedBacklightPercent() {
    if (root.backlightDevice === "" || root.backlightMax <= 0) return -1
    backlightLevel.reload()
    const raw = parseInt(String(backlightLevel.text() || "").trim(), 10)
    if (isNaN(raw)) return -1
    return Math.round(raw * 100 / root.backlightMax)
  }

  function setBacklight(device, target) {
    Util.capture(["brightnessctl", "-m", "-d", device, "set", target + "%"], function(setOutput, code) {
      var after = root.parseMachine(setOutput)
      if (code !== 0) {
        // The device went away (or changed): find it again next time.
        root.backlightDevice = ""
        root.backlightMax = 0
      }
      root.showProgress("brightness", after ? after.percent : target)
    })
  }

  function changeBrightness(action) {
    if (root.stepBrightness(50, action) < 0) return "invalid"
    if (root.needBrightnessctl()) return "ok"
    const cached = root.cachedBacklightPercent()
    if (cached >= 0) {
      root.setBacklight(root.backlightDevice, root.stepBrightness(cached, action))
      return "ok"
    }
    Util.capture(["brightnessctl", "-m", "--class=backlight"], function(output, code) {
      var state = root.parseMachine(output)
      if (code !== 0 || !state) {
        root.showMessage("display", "No backlight on this display")
        return
      }
      if (/^[A-Za-z0-9_.:-]+$/.test(state.device) && state.max > 0) {
        root.backlightDevice = state.device
        root.backlightMax = state.max
      }
      root.setBacklight(state.device, root.stepBrightness(state.percent, action))
    })
    return "ok"
  }

  function changeKeyboard(action) {
    if (["up", "down", "cycle", "off"].indexOf(action) < 0) return "invalid"
    if (root.needBrightnessctl()) return "ok"
    Util.capture(["brightnessctl", "-m", "-d", root.kbdDevice], function(output, code) {
      var state = root.parseMachine(output)
      if (code !== 0 || !state || state.max <= 0) {
        root.showMessage("keyboard", "No keyboard backlight")
        return
      }
      var step = Math.max(1, Math.floor(state.max / 10))
      var next
      if (action === "cycle") next = state.current + step > state.max ? 0 : state.current + step
      else if (action === "up") next = Math.min(state.max, state.current + step)
      else if (action === "down") next = Math.max(0, state.current - step)
      else next = 0
      Util.capture(["brightnessctl", "-m", "-d", state.device, "set", String(next)], function() {
        root.showState(next > 0 ? "keyboard" : "keyboard-off", "", next, state.max, "", root.defaultDuration)
      })
    })
    return "ok"
  }

  Component.onCompleted: Util.which("brightnessctl", null)

  // Track changes from Services/Media (play, pause, next, previous, source switch).
  Connections {
    target: Media

    function onFeedback(message, icon) {
      if (Config.get("osd.media", true) === false) return
      root.showMessage(icon || "media", message)
    }
  }

  IpcHandler {
    target: "osd"

    function show(payloadJson: string): string {
      return root.showPayload(payloadJson)
    }

    function close(): string {
      root.opened = false
      return "ok"
    }

    function state(): string {
      return root.opened ? "open" : "closed"
    }

    function volume(action: string): string {
      return root.changeVolume(action)
    }

    function brightness(action: string): string {
      return root.changeBrightness(action)
    }

    function keyboard(action: string): string {
      return root.changeKeyboard(action)
    }

    function microphone(action: string): string {
      return root.changeMicrophone(action)
    }
  }

  Timer {
    id: hide
    interval: root.duration
    onTriggered: root.opened = false
  }

  PanelWindow {
    id: panel
    screen: Niri.focusedScreen || Quickshell.screens[0]
    visible: root.opened
    color: "transparent"
    anchors {
      bottom: true
    }
    margins.bottom: Theme.barHeight * 2
    exclusiveZone: 0
    implicitWidth: card.width
    implicitHeight: card.height
    WlrLayershell.namespace: "mercury-osd"
    WlrLayershell.layer: WlrLayer.Overlay
    WlrLayershell.keyboardFocus: WlrKeyboardFocus.None
    // Visual only: clicks pass through to the desktop.
    mask: Region {}

    Card {
      id: card
      readonly property int pad: Theme.radius * 2
      width: row.width + 2 * card.pad
      height: row.height + 2 * card.pad
      color: Util.alpha(Theme.background, 0.97)

      Row {
        id: row
        x: card.pad
        y: card.pad
        spacing: root.hasProgress ? card.pad : Math.round(card.pad * 2 / 3)

        Item {
          width: Theme.barHeight
          height: Theme.barHeight

          Text {
            anchors.centerIn: parent
            textFormat: Text.PlainText
            text: root.icon
            color: Theme.foreground
            font.family: Theme.iconFamily
            font.pixelSize: Theme.barHeight * 0.75
          }
        }

        Item {
          visible: root.hasProgress
          width: Theme.barHeight * 4
          height: Theme.barHeight

          Rectangle {
            anchors.verticalCenter: parent.verticalCenter
            width: parent.width
            height: Theme.radius / 2
            radius: height / 2
            color: Theme.overlay

            Rectangle {
              anchors.left: parent.left
              anchors.top: parent.top
              anchors.bottom: parent.bottom
              width: parent.width * root.percent / 100
              radius: height / 2
              color: Theme.accent

              Behavior on width {
                NumberAnimation { duration: UiStyle.duration(140); easing.type: Easing.OutCubic }
              }
            }
          }
        }

        Item {
          width: root.hasProgress ? Theme.barHeight * 1.5 : messageText.width
          height: Theme.barHeight

          Text {
            id: messageText
            anchors.right: root.hasProgress ? parent.right : undefined
            anchors.verticalCenter: parent.verticalCenter
            width: root.hasProgress ? implicitWidth : Math.min(implicitWidth, Theme.barHeight * (root.mediaOsd ? 11 : 7))
            textFormat: Text.PlainText
            text: root.message
            elide: Text.ElideRight
            maximumLineCount: 1
            color: Theme.foreground
            font.family: Theme.fontFamily
            font.pixelSize: Theme.fontSize + (root.hasProgress ? 0 : 1)
            font.bold: true
          }
        }
      }
    }
  }
}
