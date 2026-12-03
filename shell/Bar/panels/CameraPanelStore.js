// Shared state for the camera panels (one per bar), so only one of them polls for a
// streaming webcam and they all agree on it. The first panel to register leads: it runs the
// probe and calls applySnapshot(); every panel gets sync(state, isLeader). Also holds the
// control labels and helpers for CameraPanel.qml.
.pragma library

var listeners = []
var leader = null

var state = {
  available: false,   // v4l2-ctl is installed and a capture device exists
  active: null,       // { device, name, key } of the camera an app has open, or null
  devices: []         // [{ device, name, key, active }]
}

function register(panel) {
  if (listeners.indexOf(panel) < 0) listeners.push(panel)
  if (!leader) leader = panel
  broadcast()
}

function unregister(panel) {
  listeners = listeners.filter(function(p) { return p !== panel })
  if (leader === panel) leader = listeners.length > 0 ? listeners[0] : null
  broadcast()
}

function broadcast() {
  for (var i = 0; i < listeners.length; i++) listeners[i].sync(state, listeners[i] === leader)
}

function setDevices(list) {
  state.devices = Array.isArray(list) ? list : []
  state.available = state.devices.length > 0
  broadcast()
}

// The probe's JSON ({} or { device, name, key }). Returns true when a camera just started.
function setActive(raw) {
  var data = null
  try {
    data = JSON.parse(String(raw || "{}"))
  } catch (e) {
    return false
  }
  var next = data && data.device ? data : null
  var started = !!next && (!state.active || state.active.device !== next.device)
  var changed = started || (!next && !!state.active)
  state.active = next
  if (changed) broadcast()
  return started
}

var LABELS = {
  brightness: "Brightness",
  contrast: "Contrast",
  saturation: "Saturation",
  gamma: "Gamma",
  hue: "Tint",
  sharpness: "Sharpness",
  white_balance_automatic: "Auto white balance",
  white_balance_temperature: "Warmth",
  auto_exposure: "Exposure",
  exposure_time_absolute: "Exposure time",
  exposure_dynamic_framerate: "Dynamic frame rate",
  gain: "Gain",
  backlight_compensation: "Backlight compensation",
  power_line_frequency: "Anti-flicker",
  focus_automatic_continuous: "Autofocus",
  focus_absolute: "Focus",
  zoom_absolute: "Zoom",
  pan_absolute: "Pan",
  tilt_absolute: "Tilt"
}

function label(name) {
  if (LABELS[name]) return LABELS[name]
  var text = String(name || "").replace(/_/g, " ")
  return text.charAt(0).toUpperCase() + text.slice(1)
}

// Short menu labels ("Aperture Priority Mode" -> "Auto").
function menuLabel(name, label) {
  if (name === "auto_exposure") {
    if (/manual/i.test(label)) return "Manual"
    if (/aperture/i.test(label)) return "Auto"
    if (/shutter/i.test(label)) return "Shutter priority"
    if (/auto/i.test(label)) return "Auto"
  }
  return String(label)
}

// A wheel / h-l step: the control's own step, or about 1/40 of the range when that is finer.
function adjustStep(control) {
  var range = Math.max(1, Number(control.max) - Number(control.min))
  var step = Math.max(1, Number(control.step) || 1)
  var coarse = Math.max(step, Math.round(range / 40 / step) * step)
  return coarse
}

function isModified(controls) {
  for (var i = 0; controls && i < controls.length; i++) {
    var c = controls[i]
    if (!c.readOnly && c.value !== c.default) return true
  }
  return false
}
