pragma Singleton

import QtQuick
import Quickshell
import Quickshell.Io
import qs.Commons

// Night light. niri has no colour filter, so this runs wlsunset while `active`.
// Config keys (nightlight.*): temperature (warm K, default 4000), dayTemperature
// (default 6500), latitude and longitude (default null). With a location, wlsunset
// follows the sun between the two temperatures. Without one, the warm temperature holds
// all day. State persists in ~/.local/state/mercury/night-light ("on" or "off").
// IPC target `nightlight`: status (JSON {active, running, temperature, dayTemperature,
// location, installed}), enable, disable, toggle (each returns "on" or "off").
// Without wlsunset the night light cannot turn on; status says installed:false.
Singleton {
  id: root

  property bool active: false
  readonly property string stateDir: Quickshell.env("HOME") + "/.local/state/mercury"
  property bool stateDirReady: false

  readonly property int warmTemp: root.kelvin(Config.get("nightlight.temperature", 4000), 4000)
  readonly property int dayTemp: root.kelvin(Config.get("nightlight.dayTemperature", 6500), 6500)
  readonly property real latitude: root.finiteOr(Config.get("nightlight.latitude", null), NaN)
  readonly property real longitude: root.finiteOr(Config.get("nightlight.longitude", null), NaN)
  readonly property bool hasLocation: isFinite(root.latitude) && isFinite(root.longitude)

  function toggle() {
    root.setActive(!root.active)
  }

  function setActive(value) {
    // Known to be missing: say what to install instead of starting a process that fails.
    if (value && Util.commands["wlsunset"] === false) {
      Util.run(["notify-send", "-a", "Mercury", "Night light", "Install wlsunset to use the night light."])
      value = false
    }
    root.active = !!value
    root.persist()
    root.apply()
  }

  // Start or stop wlsunset to match `active`. A stop is SIGTERM, which lets wlsunset
  // restore the gamma ramps before it exits.
  function apply() {
    if (root.active && !sunset.running) {
      sunset.command = root.command()
      sunset.running = true
    } else if (!root.active && sunset.running) {
      sunset.signal(15)
    }
  }

  function command() {
    if (root.hasLocation) {
      return ["wlsunset",
        "-l", String(root.latitude), "-L", String(root.longitude),
        "-t", String(root.warmTemp), "-T", String(root.dayTemp)]
    }
    // Equal low and high temperatures hold the warm value all day. wlsunset still needs
    // sunrise and sunset times, but they do not change the result here.
    return ["wlsunset",
      "-t", String(root.warmTemp), "-T", String(root.warmTemp),
      "-S", "06:00", "-s", "18:00"]
  }

  function kelvin(value, fallback) {
    var n = root.finiteOr(value, fallback)
    return Math.max(1000, Math.min(10000, Math.round(n)))
  }

  function finiteOr(value, fallback) {
    if (value === null || value === undefined || value === "") return fallback
    var n = Number(value)
    return isFinite(n) ? n : fallback
  }

  function persist() {
    var text = root.active ? "on\n" : "off\n"
    if (root.stateDirReady) {
      store.setText(text)
      return
    }
    Util.capture(["mkdir", "-p", root.stateDir], function() {
      root.stateDirReady = true
      store.setText(text)
    })
  }

  Component.onCompleted: Util.which("wlsunset", null)

  FileView {
    id: store
    path: root.stateDir + "/night-light"
    printErrors: false
    onLoaded: root.setActive(text().trim() === "on")
  }

  // wlsunset exiting while the night light is wanted means it failed (often: not
  // installed). Report it and clear the state rather than retry in a loop.
  Process {
    id: sunset
    onExited: function(exitCode, exitStatus) {
      if (!root.active) return
      root.active = false
      root.persist()
      Util.run(["notify-send", "-a", "Mercury", "-u", "critical", "Night light stopped",
        "wlsunset exited with code " + exitCode + ". Is wlsunset installed?"])
    }
  }

  IpcHandler {
    target: "nightlight"

    function status(): string {
      return JSON.stringify({
        active: root.active,
        running: sunset.running,
        temperature: root.warmTemp,
        dayTemperature: root.dayTemp,
        location: root.hasLocation ? [root.latitude, root.longitude] : null,
        installed: Util.has("wlsunset")
      })
    }

    function enable(): string {
      root.setActive(true)
      return root.active ? "on" : "off"
    }

    function disable(): string {
      root.setActive(false)
      return "off"
    }

    function toggle(): string {
      root.toggle()
      return root.active ? "on" : "off"
    }
  }
}
