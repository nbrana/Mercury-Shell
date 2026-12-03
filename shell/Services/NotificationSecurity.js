// Notification safety policy for Services/Notifier.qml: the one rule for links a
// card may open, the parsers for Mercury's exec/action hints, and the local-path
// rule for sender images. Ported from omarchy/shell/plugins/notifications/Security.js.
// QML JS has no WHATWG URL constructor, so this accepts a deliberately narrow ASCII
// grammar, not every URL a browser would.
.pragma library

var MAX_APP_NAME = 256, MAX_SUMMARY = 2048, MAX_BODY = 32768
var MAX_ACTIONS = 16, MAX_ACTION_LABEL = 256, MAX_ACTION_ID = 256, MAX_SOURCE = 253
var MAX_URL = 4096, MAX_CODES = 8

function bounded(value, max) { return typeof value === "string" ? value.slice(0, max) : "" }

function containsControlChars(s) { return /[\x00-\x20\x7f-\x9f\\]/.test(s) }

function canonicalHostname(raw) {
  if (typeof raw !== "string" || raw.length > MAX_SOURCE) return ""
  var h = raw.toLowerCase().replace(/\.$/, "")
  if (!/^[a-z0-9](?:[a-z0-9-]{0,61}[a-z0-9])?(?:\.[a-z0-9](?:[a-z0-9-]{0,61}[a-z0-9])?)+$/.test(h)) return ""
  // A numeric-looking last label (decimal, octal, 0x hex) parses as an IPv4
  // address, so "0x7f.0x0.0x0.0x1" would reach 127.0.0.1.
  if (/^(?:0x[0-9a-f]*|[0-9]+)$/i.test(h.split(".").pop())) return ""
  return h
}

function urlHasUserInfo(s) { return /^[a-z]+:\/\/[^/?#]*@/i.test(s) }

function safeHttpUrl(raw) {
  if (typeof raw !== "string" || raw.length > MAX_URL || containsControlChars(raw)) return ""
  // Nested escapes and encoded controls are refused; nothing is decoded and re-checked.
  if (/%(?:0[0-9a-f]|1[0-9a-f]|7f|25|5c)/i.test(raw) || /[<>"']/.test(raw)) return ""
  var m = raw.match(/^(https?):\/\/([^/?#]+)([^]*)$/i)
  if (!m || urlHasUserInfo(raw)) return ""
  var a = m[2].match(/^([^:%@]+)(?::([0-9]{1,5}))?$/)
  if (!a) return ""
  var h = canonicalHostname(a[1])
  if (!h || (a[2] && (+a[2] < 1 || +a[2] > 65535))) return ""
  // An invalid escape can mean different things to different URL handlers.
  if (/%(?![0-9a-f]{2})/i.test(m[3])) return ""
  return m[1].toLowerCase() + "://" + h + (a[2] ? ":" + String(+a[2]) : "") + (m[3] || "/")
}

function safeMailtoUrl(raw) {
  if (typeof raw !== "string" || raw.length > MAX_URL || containsControlChars(raw)) return ""
  // One address only: no headers, attachments, percent encoding or queries.
  var m = raw.match(/^mailto:([a-z0-9.!#$&'*+\/=?^_`{|}~-]{1,64})@([^?\/#]+)$/i)
  if (!m || /[?#]/.test(m[1])) return ""
  var h = canonicalHostname(m[2])
  return h ? "mailto:" + m[1] + "@" + h : ""
}

function safeExternalUrl(raw) { return /^mailto:/i.test(raw) ? safeMailtoUrl(raw) : safeHttpUrl(raw) }

function hostOf(raw) {
  var u = safeHttpUrl(raw), m = u.match(/^https?:\/\/([^/:?#]+)/)
  return m ? m[1] : ""
}

function openExternalUrl(raw) {
  var safe = safeExternalUrl(raw)
  return safe ? Qt.openUrlExternally(safe) : false
}

// The mercury-exec-argv hint (mercury-notify --exec): a JSON argv list. Structural
// only: it fails closed on a malformed or oversized argv or a program that starts
// with "-", but does not judge intent. Any session-bus sender can set it; it is
// always run as an argv list, never re-parsed as a shell string.
function parseExecArgv(value) {
  if (Array.isArray(value)) {
    try { value = JSON.stringify(value) } catch (e) { return null }
  }
  var text = String(value || "")
  if (!text || text.length > MAX_BODY) return null
  var parsed
  try { parsed = JSON.parse(text) } catch (e) { return null }
  if (!Array.isArray(parsed) || parsed.length === 0 || parsed.length > 32) return null
  for (var i = 0; i < parsed.length; i++) {
    // A NUL cannot travel in an argv: Qt would cut the argument short there.
    if (typeof parsed[i] !== "string" || parsed[i].length > MAX_URL || parsed[i].indexOf("\u0000") >= 0) return null
  }
  if (!parsed[0] || parsed[0].charAt(0) === "-") return null
  return parsed
}

// The mercury-actions hint (mercury-notify --action): up to three buttons, each
// a label and an argv held to the same rules as the click command.
var MAX_EXEC_ACTIONS = 3
function parseExecActions(value) {
  var text = String(value || "")
  if (!text || text.length > MAX_BODY) return null
  var parsed
  try { parsed = JSON.parse(text) } catch (e) { return null }
  if (!Array.isArray(parsed) || parsed.length === 0 || parsed.length > MAX_EXEC_ACTIONS) return null
  var out = []
  for (var i = 0; i < parsed.length; i++) {
    var entry = parsed[i]
    if (!entry || typeof entry !== "object" || typeof entry.label !== "string") return null
    var label = entry.label.slice(0, MAX_ACTION_LABEL)
    var argv = parseExecArgv(entry.argv)
    if (!label.trim() || !argv) return null
    out.push({ label: label, argv: argv })
  }
  return out
}

// The mercury-glyph hint: a few code points for the icon slot.
function safeGlyph(value) {
  var text = typeof value === "string" ? value : ""
  if (!text || text.length > 16 || /[\x00-\x1f\x7f-\x9f]/.test(text)) return ""
  return text
}

// A sender's picture as a local file: the image-path hint (image://icon//path) or a
// file:// URL. Kernel interfaces and service state are refused by spelling, as a
// read there can block (/dev/tty), never end (/dev/zero) or expose secrets
// (/proc/self/environ). Only a per-user runtime dir is allowed under /run.
var MAX_IMAGE_PATH = 1024
var KERNEL_PATHS = /^\/(?:proc|sys|dev)(?:\/|$)/
var RUN_PATHS = /^\/(?:var\/)?run(?:\/|$)/
function localImagePath(raw) {
  var text = typeof raw === "string" && raw.length <= MAX_IMAGE_PATH * 3 ? raw : ""
  if (text.indexOf("image://icon/") === 0) text = text.slice("image://icon/".length)
  if (/^file:\/\//i.test(text)) {
    if (!/^file:\/\/\//i.test(text) || /[?#]/.test(text)) return ""
    try { text = decodeURIComponent(text.slice("file://".length)) } catch (e) { return "" }
  }
  if (!text || text.length > MAX_IMAGE_PATH || text.charAt(0) !== "/" || /[\x00-\x1f\x7f-\x9f]/.test(text)) return ""
  // One spelling per file: no empty, "." or ".." segment.
  var parts = text.slice(1).split("/")
  for (var i = 0; i < parts.length; i++)
    if (parts[i] === "" || parts[i] === "." || parts[i] === "..") return ""
  if (KERNEL_PATHS.test(text)) return ""
  if (RUN_PATHS.test(text) && !/^\/run\/user\/[0-9]+\/./.test(text)) return ""
  return text
}

// The file:// URL Qt loads a local image path from, each segment escaped.
function localImageUrl(path) {
  var text = localImagePath(path)
  return text ? "file://" + text.split("/").map(encodeURIComponent).join("/") : ""
}

// Trust. Any session-bus client can send a notification, so the hints that run
// something (mercury-exec-argv, mercury-actions) and the Do Not Disturb bypass for
// Mercury's own toasts are honoured only with a token. bin/mercury-notify sends
// mercury-trust = the token from ~/.local/state/mercury/notifications/trust (mode
// 0600). A browser or a sandboxed app cannot read that file, so it cannot present
// the token. Residual risk: any process running as the same user can read the file,
// so this is a guard against spoofing by apps, not against code already running as you.
var TRUST_HINT = "mercury-trust"
var TRUST_TOKEN = /^[0-9a-f]{32}$/

function trustToken(text) {
  var t = String(text === undefined || text === null ? "" : text).trim()
  return TRUST_TOKEN.test(t) ? t : ""
}

function trusted(hints, token) {
  if (!hints || !token) return false
  var presented = hints[TRUST_HINT]
  return presented !== undefined && String(presented) === token
}

// A hint from Mercury's sender, or the same hint under Omarchy's prefix so that
// scripts written for omarchy-notification-send keep their glyph and sticky hints.
// Exec hints need trust (see trusted()); Omarchy senders do not carry the token.
function hint(hints, name) {
  if (!hints) return undefined
  var own = hints["mercury-" + name]
  return own !== undefined ? own : hints["omarchy-" + name]
}
