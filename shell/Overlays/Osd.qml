import QtQuick
import Quickshell
import Quickshell.Io
import Quickshell.Wayland
import qs.Commons
import qs.Services
import qs.Ui

// On-screen display for volume and brightness, on the focused output. Port of
// omarchy/shell/plugins/osd. Each IPC call makes the change, then shows the OSD.
// Volume steps are 5% through Services/Audio. Brightness goes through brightnessctl,
// with Omarchy's steps: 1% at or below 5%, otherwise 5%, never under 1%.
// IPC target `osd`:
//   osd volume up|down|mute
//   osd brightness up|down
Item {
  id: root

  readonly property int volumeStep: 5
  readonly property int hideMs: 1200
  readonly property string glyphMuted: ""
  readonly property string glyphLow: ""
  readonly property string glyphMedium: ""
  readonly property string glyphHigh: ""
  readonly property string glyphBrightness: "\u{f0379}"

  property bool opened: false
  property string glyph: ""
  property int percent: 0

  // Shows the OSD with a glyph and a percentage bar.
  function showProgress(newGlyph, value) {
    root.glyph = newGlyph
    root.percent = Math.max(0, Math.min(100, Math.round(value)))
    root.opened = true
    hide.restart()
  }

  function volumeGlyph(value, muted) {
    if (muted || value <= 0) return root.glyphMuted
    if (value <= 33) return root.glyphLow
    if (value <= 66) return root.glyphMedium
    return root.glyphHigh
  }

  // Services/Audio: `volume` is 0 to 1; `muted`, `setVolume(v)`, `toggleMute()`.
  function changeVolume(action) {
    var current = Math.round(Number(Audio.volume) * 100)
    var willMute = false
    if (!isFinite(current)) current = 0
    if (action === "mute") {
      willMute = Audio.muted !== true
      Audio.toggleMute()
      root.showProgress(root.volumeGlyph(current, willMute), current)
      return "ok"
    }
    if (action !== "up" && action !== "down") return "invalid"
    var next = Math.max(0, Math.min(100, current + (action === "up" ? root.volumeStep : -root.volumeStep)))
    // Raising or lowering the volume also unmutes, as Omarchy's volume keys do.
    if (Audio.muted === true) Audio.toggleMute()
    Audio.setVolume(next / 100)
    root.showProgress(root.volumeGlyph(next, false), next)
    return "ok"
  }

  // The percentage from brightnessctl -m: device,class,current,percent,max.
  function percentOf(output) {
    var fields = String(output || "").split("\n")[0].split(",")
    if (fields.length < 4) return -1
    var value = parseInt(fields[3], 10)
    return isNaN(value) ? -1 : value
  }

  function stepBrightness(current, action) {
    var target
    if (action === "up") target = current < 5 ? current + 1 : current + 5
    else target = current <= 5 ? current - 1 : current - 5
    return Math.max(1, Math.min(100, target))
  }

  function changeBrightness(action) {
    if (action !== "up" && action !== "down") return "invalid"
    Util.capture(["brightnessctl", "-m"], function(output) {
      var current = root.percentOf(output)
      if (current < 0) return
      var target = root.stepBrightness(current, action)
      Util.capture(["brightnessctl", "-m", "set", target + "%"], function(setOutput) {
        var shown = root.percentOf(setOutput)
        root.showProgress(root.glyphBrightness, shown < 0 ? target : shown)
      })
    })
    return "ok"
  }

  IpcHandler {
    target: "osd"

    function volume(action: string): string {
      return root.changeVolume(action)
    }

    function brightness(action: string): string {
      return root.changeBrightness(action)
    }
  }

  Timer {
    id: hide
    interval: root.hideMs
    onTriggered: root.opened = false
  }

  PanelWindow {
    id: panel
    screen: Niri.focusedScreen || Quickshell.screens[0]
    visible: root.opened
    color: "transparent"
    anchors.bottom: true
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
      width: row.width + 2 * Theme.radius * 2
      height: row.height + 2 * Theme.radius * 2

      Row {
        id: row
        x: Theme.radius * 2
        y: Theme.radius * 2
        spacing: Theme.radius * 2

        Item {
          width: Theme.barHeight
          height: Theme.barHeight

          Text {
            anchors.centerIn: parent
            text: root.glyph
            color: Theme.foreground
            font.family: Theme.iconFamily
            font.pixelSize: Theme.barHeight * 0.75
          }
        }

        Item {
          width: Theme.barHeight * 4
          height: Theme.barHeight

          Rectangle {
            anchors.verticalCenter: parent.verticalCenter
            width: parent.width
            height: Theme.radius / 2
            color: Theme.overlay

            Rectangle {
              anchors.left: parent.left
              anchors.top: parent.top
              anchors.bottom: parent.bottom
              width: parent.width * root.percent / 100
              color: Theme.accent

              Behavior on width {
                NumberAnimation { duration: 140; easing.type: Easing.OutCubic }
              }
            }
          }
        }

        Item {
          width: Theme.barHeight * 1.5
          height: Theme.barHeight

          Text {
            anchors.right: parent.right
            anchors.verticalCenter: parent.verticalCenter
            text: root.percent + "%"
            color: Theme.foreground
            font.family: Theme.fontFamily
            font.pixelSize: Theme.fontSize
            font.bold: true
          }
        }
      }
    }
  }
}
