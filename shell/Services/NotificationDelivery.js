// Delivery rules for Services/Notifier.qml: whether a notification reaches the
// screen (Do Not Disturb, fullscreen quieting), the buttons a card offers in the
// order the number keys count them, and where the deck hangs. Pure functions over a
// row from NotificationStore.snapshot. Ported from Omarchy's Delivery.js.
.pragma library
.import "NotificationSecurity.js" as Security
.import "NotificationMarkup.js" as Markup

var CRITICAL = 2

// Mercury's own action toasts get through Do Not Disturb, but only when the sender
// presented the trust token: the name alone is free to anyone. Bare notify-send
// critical alerts also get through: that name is forgeable too, a residual risk kept
// from Omarchy, since plain notify-send is how scripts raise an alarm. Critical alone
// is not enough for other apps: chat apps send critical under their own name to force
// visibility.
function bypassesQuiet(row) {
  var app = String((row && row.app) || "")
  if (app === "mercury-action") return row.trusted === true
  return app === "notify-send" && Number(row.urgency) === CRITICAL
}

// The buttons a card offers, in draw order: copy each code found, then the
// sender's --action buttons, then the sender's own D-Bus actions.
function deeds(row, senderActions) {
  var out = []
  var codes = String((row && (row.codes || row.code)) || "").split(" ")
  for (var c = 0; c < codes.length; c++)
    if (codes[c]) out.push({ kind: "code", value: codes[c], label: "" })
  var exec = Security.parseExecActions(row && row.execActions) || []
  for (var e = 0; e < exec.length; e++)
    out.push({ kind: "exec", value: e, label: exec[e].label })
  var actions = senderActions || []
  for (var i = 0; i < actions.length; i++)
    out.push({ kind: "action", value: String(actions[i].id), label: String(actions[i].text || "") })
  return out
}

// Nobody looks back at these (the transient hint, or an unnamed sender), so quiet
// drops them instead of keeping them in history.
function isEphemeral(row) {
  if (row && row.transient === true) return true
  return Markup.isAnonymous((row && row.app) || "")
}

// "silenced" (Do Not Disturb), "fullscreen" (a fullscreen window on the deck's
// output), or "" when the row shows. A verification code always passes: it was
// asked for a moment ago and expires in minutes.
function quietReason(row, doNotDisturb, fullscreen) {
  if (!doNotDisturb && !fullscreen) return ""
  if (bypassesQuiet(row)) return ""
  if (String((row && row.code) || "")) return ""
  return doNotDisturb ? "silenced" : "fullscreen"
}

// A summary that opens with its own glyph ("󰂚  Silenced": one code point, two
// spaces) already carries its mark, so the card drops the icon slot.
function summaryStartsWithGlyph(summary) {
  var text = String(summary || "").replace(/^\s+/, "")
  if (!text) return false
  var offset = 1
  var first = text.charCodeAt(0)
  if (first >= 0xd800 && first <= 0xdbff && text.length > 1) offset = 2
  var spaces = 0
  while (offset < text.length && text.charAt(offset) === " ") {
    spaces++
    offset++
  }
  return spaces >= 2
}

// The deck hangs from the top-right corner, so it clears the bar only on the two
// edges it touches. thickness is 0 when the bar is hidden.
function deckMargins(barPosition, thickness, gap) {
  var position = String(barPosition || "top")
  var edge = Number(gap)
  if (!isFinite(edge)) edge = 0
  var bar = Number(thickness)
  if (!isFinite(bar)) bar = 0
  return {
    top: (position === "top" ? bar : 0) + edge,
    right: (position === "right" ? bar : 0) + edge
  }
}

// Whether a niri window (`niri msg -j focused-window`) fills its output. niri 26.04
// has no fullscreen flag in its IPC, so a window whose size reaches the output's
// logical size counts. A later niri's is_fullscreen wins when present.
function fillsOutput(win, output) {
  if (!win || typeof win !== "object") return false
  if (win.is_fullscreen !== undefined) return win.is_fullscreen === true
  var layout = win.layout || {}
  var size = layout.window_size || layout.tile_size
  if (!output || !Array.isArray(size) || size.length < 2) return false
  var w = Number(output.width), h = Number(output.height)
  if (!(w > 0) || !(h > 0)) return false
  return Number(size[0]) >= w - 1 && Number(size[1]) >= h - 1
}
