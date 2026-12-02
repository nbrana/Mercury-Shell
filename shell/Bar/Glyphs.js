// Nerd Font glyphs for the bar and its panels, written as escapes so the file is
// ASCII. Most are copied from Omarchy's shell (the codepoint is in each comment).
// Material Design glyphs above U+FFFF are surrogate pairs. The menu, CPU, RAM, VPN
// and robot glyphs were chosen here, not copied: check them on the real font.
.pragma library

var MENU = "\uDB80\uDF5C"  // U+F035C menu (not from Omarchy)
var CPU = "\uDB81\uDE1A"  // U+F061A chip (not from Omarchy)
var RAM = "\uDB80\uDF5B"  // U+F035B memory (not from Omarchy)
var VPN = "\uDB81\uDD82"  // U+F0582 vpn (not from Omarchy)
var ROBOT = "\uDB81\uDEA9"  // U+F06A9 robot (agents; not from Omarchy)

var DND = "\uDB80\uDC9B"  // U+F009B bell off, Omarchy Dnd indicator
var NIGHT_LIGHT = "\uDB81\uDD0E"  // U+F050E Omarchy NightLight indicator
var STAY_AWAKE = "\uEF59"  // U+EF59 coffee mug, Omarchy StayAwake indicator
var REMINDER = "\uDB82\uDC8C"  // U+F088C Omarchy Reminder indicator
var RECORDING = "\uDB83\uDEC2"  // U+F0EC2 Omarchy ScreenRecording indicator

var BT_ON = "\uDB80\uDCAF"  // U+F00AF bluetooth
var BT_CONNECTED = "\uDB80\uDCB1"  // U+F00B1 bluetooth connected
var BT_OFF = "\uDB80\uDCB2"  // U+F00B2 bluetooth off

var MIC_ON = "\uDB80\uDF6C"  // U+F036C microphone
var MIC_OFF = "\uDB80\uDF6D"  // U+F036D microphone off

var VOL_HEADPHONES = "\uDB80\uDECB"  // U+F02CB headphones
var VOL_MUTED = "\uEEE8"
var VOL_HIGH = "\uF028"
var VOL_MID = "\uF027"
var VOL_LOW = "\uF026"

var WIFI = ["\uDB82\uDD2F", "\uDB82\uDD1F", "\uDB82\uDD22", "\uDB82\uDD25", "\uDB82\uDD28"]
var WIFI_LOCKED = "\uDB82\uDD29"  // U+F0929 wifi, needs a password
var WIFI_OFF = "\uDB82\uDD2E"  // U+F092E wifi, not connected
var ETHERNET = "\uDB80\uDE00"  // U+F0200 ethernet

var BATTERY_FULL = "\uDB80\uDC85"  // U+F0085
var BATTERY_CHARGING = [
  "\uDB82\uDC9C", "\uDB80\uDC86", "\uDB80\uDC87", "\uDB80\uDC88", "\uDB82\uDC9D",
  "\uDB80\uDC89", "\uDB82\uDC9E", "\uDB80\uDC8A", "\uDB80\uDC8B", "\uDB80\uDC85"
]
var BATTERY = [
  "\uDB80\uDC7A", "\uDB80\uDC7B", "\uDB80\uDC7C", "\uDB80\uDC7D", "\uDB80\uDC7E",
  "\uDB80\uDC7F", "\uDB80\uDC80", "\uDB80\uDC81", "\uDB80\uDC82", "\uDB80\uDC79"
]

var PROFILE = {
  "power-saver": "\uDB80\uDF2A",     // U+F032A
  "balanced": "\uDB80\uDE9A",        // U+F029A
  "performance": "\uDB81\uDCC5"      // U+F04C5
}

// Speaker glyph for the output: headphones, muted, or the level.
function volume(hasSink, level, muted, headphones) {
  if (!hasSink) return VOL_MUTED
  if (headphones) return VOL_HEADPHONES
  if (muted) return VOL_MUTED
  if (level >= 0.67) return VOL_HIGH
  if (level >= 0.34) return VOL_MID
  if (level > 0) return VOL_LOW
  return VOL_MUTED
}

// Wi-Fi bars for a 0 to 100 strength.
function wifi(strength) {
  var s = Number(strength) || 0
  var index = s >= 60 ? 4 : s >= 50 ? 3 : s >= 40 ? 2 : s >= 15 ? 1 : 0
  return WIFI[index]
}

// Battery glyph for a 0 to 100 percentage.
function battery(percent, charging, fullyCharged) {
  if (fullyCharged) return BATTERY_FULL
  var index = Math.max(0, Math.min(9, Math.floor((Number(percent) || 0) / 10)))
  return charging ? BATTERY_CHARGING[index] : BATTERY[index]
}

// Weather glyph for a wttr.in weatherCode, day or night (Omarchy's iconForCode).
function weather(code, night) {
  var c = Number(code)
  switch (c) {
    case 113: return night ? "\uE32B" : "\uE30D"
    case 116: return night ? "\uE32E" : "\uE302"
    case 143: case 248: case 260: return night ? "\uE346" : "\uE313"
    case 176: case 263: case 353: return night ? "\uE333" : "\uE308"
    case 179: case 227: case 230: case 323: case 326: case 368:
      return night ? "\uE327" : "\uE30A"
    case 182: case 185: case 281: case 284: case 311: case 314: case 317: case 320:
    case 350: case 362: case 365: case 374: case 377:
      return "\uE3AD"
    case 200: case 386: case 389: case 392: case 395: return "\uE31D"
    case 266: case 293: case 296: case 299: case 302: case 305: case 308: case 356: case 359:
      return "\uE318"
    case 329: case 332: case 335: case 338: case 371: return "\uE31A"
    default: return "\uE33D"
  }
}
