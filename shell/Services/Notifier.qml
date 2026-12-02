pragma Singleton

import QtQuick
import Quickshell
import Quickshell.Io
import Quickshell.Services.Notifications
import qs.Commons
import qs.Services

// Desktop notifications: the org.freedesktop.Notifications server, the on-screen toasts
// (`toastModel`, drawn by Overlays/Notifications.qml), the history, and Do Not Disturb,
// which survives shell reloads. Ported from omarchy/shell/plugins/notifications: urgency
// and timeouts, body markup cut down to a safe subset, safe links, DND.
// Not ported: verification-code detection, inline replies, duplicate merging, fullscreen
// quieting, Omarchy's exec and action hints, and history kept across restarts.
Singleton {
  id: root

  // Do Not Disturb: toasts are silenced, notifications still reach history.
  property bool dnd: false
  // Unread history entries.
  property int count: 0
  // Newest first. Plain row objects (see rowFor).
  property var history: []
  // On-screen toasts, oldest first. Overlays/Notifications.qml renders it.
  property ListModel toastModel: ListModel {}

  readonly property int maxToasts: Number(Config.get("notifications.max", 5))
  readonly property int maxHistory: 100
  readonly property int lowMs: 5000
  readonly property int normalMs: 8000
  readonly property int maxMs: 30000
  // Length limits, as Omarchy's Security.js sets them.
  readonly property int maxBody: 32768
  readonly property int maxSummary: 2048
  readonly property int maxName: 256
  readonly property int maxUrl: 4096
  readonly property int maxActions: 16
  readonly property int maxImagePath: 1024

  // Notification objects that have a toast on screen, keyed by id. Only tracked
  // objects survive, so every release goes through forget() or dismiss().
  property var live: ({})
  // One Connections per live object, which reports property changes and closing.
  property var watchers: ({})
  property var pending: ({})

  readonly property var entities: ({ amp: "&", lt: "<", gt: ">", quot: "\"", apos: "'", nbsp: " " })
  readonly property var allowedTags: ["b", "i", "u", "s", "em", "strong"]
  readonly property string stateDir: (Quickshell.env("XDG_STATE_HOME") || (Quickshell.env("HOME") + "/.local/state")) + "/mercury"

  // ------------------------------------------------------------------ public

  function toggleDnd() {
    root.setDnd(!root.dnd)
  }

  function setDnd(value) {
    var on = !!value
    if (on === root.dnd) return
    root.dnd = on
    // The directory may not exist yet; create it, then write the state.
    Util.capture(["mkdir", "-p", root.stateDir], function() {
      stateFile.setText(JSON.stringify({ dnd: root.dnd }) + "\n")
    })
  }

  // Dismiss every toast and empty the history.
  function clear() {
    var keys = []
    for (var i = 0; i < root.toastModel.count; i++) keys.push(root.toastModel.get(i).key)
    for (var j = 0; j < keys.length; j++) root.dismiss(keys[j], "dismissed")
    root.history = []
    root.recount()
  }

  // The user clicked a toast: run the default action, or focus the sender's window.
  function activate(key) {
    var at = root.toastIndex(key)
    var entry = at >= 0 ? root.toastModel.get(at) : null
    var n = root.live[key]
    root.markRead(key)
    var handled = false
    if (n) {
      for (var i = 0; i < n.actions.length; i++) {
        if (String(n.actions[i].identifier) === "default") {
          try { n.actions[i].invoke() } catch (e) {}
          handled = true
          break
        }
      }
    }
    if (!handled && entry) root.focusSender(entry.entry, entry.app)
    root.dismiss(key, "dismissed")
  }

  // A button on a toast: invoke the sender's action, then close the toast.
  function invokeAction(key, identifier) {
    var n = root.live[key]
    if (n) {
      for (var i = 0; i < n.actions.length; i++) {
        if (String(n.actions[i].identifier) === String(identifier)) {
          try { n.actions[i].invoke() } catch (e) {}
          break
        }
      }
    }
    root.markRead(key)
    root.dismiss(key, "dismissed")
  }

  // Close a toast. reason "expired" tells the sender it timed out; anything else is a
  // user dismissal. The entry stays in history.
  function dismiss(key, reason) {
    var n = root.live[key]
    root.dropWatcher(key)
    delete root.live[key]
    root.removeToast(key)
    if (n) {
      try {
        if (reason === "expired") n.expire()
        else n.dismiss()
      } catch (e) {}
      try { n.tracked = false } catch (e) {}
    }
  }

  function markRead(key) {
    root.history = root.history.map(function(entry) {
      if (entry.key !== key || entry.read) return entry
      return Object.assign({}, entry, { read: true })
    })
    root.recount()
  }

  // Open a link from a toast body. Only plain http(s) URLs pass.
  function openLink(url) {
    var safe = root.safeHttpUrl(url)
    if (safe) Qt.openUrlExternally(safe)
  }

  // ----------------------------------------------------------- Do Not Disturb

  FileView {
    id: stateFile
    path: root.stateDir + "/notifications.json"
    printErrors: false
    onLoaded: {
      try {
        root.dnd = JSON.parse(text()).dnd === true
      } catch (e) {
        // A damaged state file leaves Do Not Disturb off.
      }
    }
  }

  // Critical alerts from notify-send always show. Other critical senders do not: chat
  // apps send critical to force visibility under their own name.
  function bypassesDnd(row) {
    return row.app === "notify-send" && row.critical
  }

  // ------------------------------------------------------------ the server

  NotificationServer {
    id: server
    keepOnReload: false
    actionsSupported: true
    bodyMarkupSupported: true
    bodyHyperlinksSupported: true
    imageSupported: true
    persistenceSupported: true

    onNotification: function(notification) { root.receive(notification) }
  }

  function receive(n) {
    var key = String(n.id)
    var row = rowFor(n, key)
    var shown = root.live[key] !== undefined
    root.record(row)
    if (!shown && root.dnd && !root.bypassesDnd(row)) {
      // Silenced: history has it, and nothing needs the object any more.
      try { n.tracked = false } catch (e) {}
      return
    }
    root.track(n, key)
    root.putToast(row)
  }

  // Re-read a tracked notification after the sender changed it in place (replaces_id).
  // Changes are coalesced into one refresh per event-loop turn.
  function schedule(key) {
    if (root.pending[key]) return
    root.pending[key] = true
    Qt.callLater(function() {
      root.pending[key] = false
      root.refresh(key)
    })
  }

  function refresh(key) {
    var n = root.live[key]
    if (!n) return
    var row = rowFor(n, key)
    root.record(row)
    root.putToast(row)
  }

  // The sender closed the notification: drop its toast, no reply needed.
  function forget(key) {
    root.dropWatcher(key)
    var n = root.live[key]
    delete root.live[key]
    root.removeToast(key)
    if (n) {
      try { n.tracked = false } catch (e) {}
    }
  }

  function track(n, key) {
    var old = root.live[key]
    if (old === n) return
    if (old) {
      root.dropWatcher(key)
      try { old.tracked = false } catch (e) {}
    }
    n.tracked = true
    root.live[key] = n
    root.watchers[key] = watchComponent.createObject(root, { target: n, key: key })
  }

  function dropWatcher(key) {
    var w = root.watchers[key]
    if (w) w.destroy()
    delete root.watchers[key]
  }

  Component {
    id: watchComponent

    Connections {
      id: link
      property string key: ""
      ignoreUnknownSignals: true

      function onSummaryChanged() { root.schedule(link.key) }
      function onBodyChanged() { root.schedule(link.key) }
      function onAppNameChanged() { root.schedule(link.key) }
      function onAppIconChanged() { root.schedule(link.key) }
      function onImageChanged() { root.schedule(link.key) }
      function onUrgencyChanged() { root.schedule(link.key) }
      function onExpireTimeoutChanged() { root.schedule(link.key) }
      function onActionsChanged() { root.schedule(link.key) }
      function onClosed() { root.forget(link.key) }
    }
  }

  // ------------------------------------------------------------ toasts

  function toastIndex(key) {
    for (var i = 0; i < root.toastModel.count; i++) {
      if (root.toastModel.get(i).key === key) return i
    }
    return -1
  }

  function removeToast(key) {
    var at = root.toastIndex(key)
    if (at >= 0) root.toastModel.remove(at)
  }

  function putToast(row) {
    var at = root.toastIndex(row.key)
    var fields = {
      key: row.key,
      app: row.app,
      entry: row.entry,
      summary: row.summary,
      rich: row.rich,
      icon: row.icon,
      image: row.image,
      critical: row.critical,
      duration: row.duration,
      actions: row.actions,
      hasDefault: row.hasDefault
    }
    if (at < 0) {
      root.toastModel.append(fields)
      // Over the limit: the oldest toast goes, and its sender hears it expired.
      while (root.toastModel.count > root.maxToasts) root.dismiss(root.toastModel.get(0).key, "expired")
      return
    }
    for (var name in fields) root.toastModel.setProperty(at, name, fields[name])
  }

  // Launch or focus the sender: its window matches the desktop id or the app name.
  function focusSender(entry, app) {
    var names = [entry, app].map(function(s) { return String(s || "").toLowerCase() })
    names = names.filter(function(s) { return s !== "" })
    if (names.length === 0) return false
    var wins = Niri.windows
    for (var i = 0; i < wins.length; i++) {
      if (names.indexOf(String(wins[i].appId).toLowerCase()) >= 0) {
        Niri.focusWindow(wins[i].id)
        return true
      }
    }
    return false
  }

  // ----------------------------------------------------------- history

  function record(row) {
    if (row.transient) return
    var list = root.history.filter(function(entry) { return entry.key !== row.key })
    list.unshift(row)
    root.history = list.slice(0, root.maxHistory)
    root.recount()
  }

  function recount() {
    var n = 0
    for (var i = 0; i < root.history.length; i++) {
      if (!root.history[i].read) n++
    }
    root.count = n
  }

  // ----------------------------------------------------------- rows

  // Everything a toast or history entry needs, read defensively from the sender.
  function rowFor(n, key) {
    var urgency = Number(n.urgency)
    var acts = listActions(n)
    var entry = String(n.desktopEntry || "")
    return {
      key: key,
      app: plain(String(n.appName || "")).slice(0, root.maxName),
      entry: /^[A-Za-z0-9_.-]{1,256}$/.test(entry) ? entry : "",
      summary: plain(String(n.summary || "")).slice(0, root.maxSummary),
      body: plain(String(n.body || "")),
      rich: rich(String(n.body || "")),
      icon: iconFor(n),
      image: imageFor(n),
      urgency: urgency,
      critical: urgency === NotificationUrgency.Critical,
      duration: durationFor(urgency, Number(n.expireTimeout)),
      actions: JSON.stringify(acts.list),
      hasDefault: acts.hasDefault,
      transient: n.transient === true,
      read: false,
      ts: Date.now()
    }
  }

  // Critical waits for the user (0 = no timeout). Otherwise the sender's timeout, held
  // between the urgency's minimum and 30 seconds. A sender's 0 or -1 means "default".
  function durationFor(urgency, requested) {
    if (urgency === NotificationUrgency.Critical) return 0
    var base = urgency === NotificationUrgency.Low ? root.lowMs : root.normalMs
    var asked = isFinite(requested) && requested > 0 ? requested : 0
    return Math.min(root.maxMs, Math.max(base, asked))
  }

  // Buttons from the sender, without the default action (a click runs that) and
  // without "settings" buttons. Three at most, as the toast has room for.
  function listActions(n) {
    var out = []
    var hasDefault = false
    var list = n.actions
    for (var i = 0; i < Math.min(list.length, root.maxActions); i++) {
      var id = String(list[i].identifier || "").slice(0, 256)
      if (!id) continue
      if (id === "default") {
        hasDefault = true
        continue
      }
      var label = plain(String(list[i].text || id)).slice(0, 256)
      if (/^settings$/i.test(label) || /^settings$/i.test(id)) continue
      if (out.length < 3) out.push({ id: id, text: label })
    }
    return { list: out, hasDefault: hasDefault }
  }

  // The icon for a toast: the sender's icon name, a themed icon hint, the desktop id, or
  // a slug of the app name, first one the icon theme has. Paths are not taken.
  function iconFor(n) {
    var hint = typeof n.image === "string" && n.image.indexOf("image://icon/") === 0 ? n.image.slice(13) : ""
    var names = [n.appIcon, hint, n.desktopEntry, slug(n.appName)]
    for (var i = 0; i < names.length; i++) {
      var name = String(names[i] || "")
      if (!/^[A-Za-z0-9_][A-Za-z0-9_.-]{0,255}$/.test(name)) continue
      var found = Quickshell.iconPath(name, true)
      if (found) return String(found)
    }
    return ""
  }

  // The picture a sender attached: a shell-made pixmap, or a local file that passes
  // localPath(). Returned as a URL for Image.source.
  function imageFor(n) {
    var raw = typeof n.image === "string" ? n.image : ""
    if (/^image:\/\/qsimage\/[0-9]+\/[0-9]+$/.test(raw)) return raw
    if (raw.indexOf("image://icon/") === 0) return ""
    if (raw.indexOf("file:///") === 0) raw = raw.slice(7)
    var path = localPath(raw)
    return path ? fileUrl(path) : ""
  }

  function slug(text) {
    return String(text || "").toLowerCase().slice(0, 256).replace(/[^a-z0-9._-]+/g, "-").replace(/^[-.]+|[-.]+$/g, "").slice(0, 100)
  }

  // ----------------------------------------------------------- sanitising

  function bounded(text, max) {
    return typeof text === "string" ? text.slice(0, max) : ""
  }

  // Senders escape their markup ("Tom &amp; Jerry"), and relays escape it again. Decode
  // up to three passes, then treat what is left as text.
  function decodeEntities(text) {
    var out = bounded(text, root.maxBody)
    for (var i = 0; i < 3; i++) {
      var once = decodeOnce(out)
      if (once === out) break
      out = once
    }
    return out
  }

  function decodeOnce(text) {
    return String(text || "")
      .replace(/&#(\d{1,7});/g, function(whole, n) {
        var code = parseInt(n, 10)
        return (code > 0 && code < 0x110000) ? String.fromCodePoint(code) : whole
      })
      .replace(/&#x([0-9a-f]{1,6});/gi, function(whole, n) {
        var code = parseInt(n, 16)
        return (code > 0 && code < 0x110000) ? String.fromCodePoint(code) : whole
      })
      .replace(/&([a-z]+);/gi, function(whole, name) {
        var hit = root.entities[String(name).toLowerCase()]
        return hit === undefined ? whole : hit
      })
  }

  function escapeAll(text) {
    return String(text || "").replace(/&/g, "&amp;").replace(/</g, "&lt;").replace(/>/g, "&gt;")
  }

  // Everything is escaped first, then only the allowed tags and safe anchors go back in,
  // so anything else ("<3") stays literal text.
  function unescapeAllowed(text) {
    var out = text
    for (var i = 0; i < root.allowedTags.length; i++) {
      var tag = root.allowedTags[i]
      out = out.replace(new RegExp("&lt;" + tag + "&gt;", "gi"), "<" + tag + ">")
      out = out.replace(new RegExp("&lt;/" + tag + "&gt;", "gi"), "</" + tag + ">")
    }
    out = out.replace(/&lt;br\s*\/?&gt;/gi, "<br/>")
    // An anchor keeps its href only when the URL passes the policy. A refused link keeps
    // its text and loses the click.
    out = out.replace(/&lt;a\s+href=(?:&quot;|")([^"&]+)(?:&quot;|")[^&]*&gt;([\s\S]*?)&lt;\/a&gt;/gi,
                      function(whole, href, label) {
                        var safe = root.safeHttpUrl(href)
                        return safe ? '<a href="' + safe + '">' + label + '</a>' : label
                      })
    return out
  }

  // Body as drawn: the allowed subset, em and strong as i and b (StyledText has no em),
  // bare URLs made clickable, newlines kept.
  function rich(body) {
    var text = decodeEntities(bounded(body, root.maxBody))
    var out = unescapeAllowed(escapeAll(text)).replace(/<(\/?)em>/gi, "<$1i>").replace(/<(\/?)strong>/gi, "<$1b>")
    if (!/<a\b/i.test(out)) out = linkify(out)
    return out.replace(/\r?\n/g, "<br/>")
  }

  function linkify(text) {
    return text.replace(/(https?:\/\/[^\s<]+)/g, function(url) {
      var safe = root.safeHttpUrl(decodeEntities(url))
      return safe ? '<a href="' + safe.replace(/&/g, "&amp;") + '">' + url + "</a>" : url
    })
  }

  // One line of plain text: the same markup handling, with every tag dropped.
  function plain(body) {
    var text = unescapeAllowed(escapeAll(decodeEntities(bounded(body, root.maxBody))))
    return decodeOnce(text.replace(/<[^>]+>/g, " ")).replace(/\s+/g, " ").trim()
  }

  // The one link policy: plain http or https, a host that is a name (not a number, not
  // encoded), no user info, no control characters, no quotes or angle brackets.
  function safeHttpUrl(raw) {
    var text = typeof raw === "string" ? raw : ""
    if (!text || text.length > root.maxUrl || /[\x00-\x20\x7f-\x9f\\<>"']/.test(text)) return ""
    if (/%(?:0[0-9a-f]|1[0-9a-f]|7f|25|5c)/i.test(text)) return ""
    // The authority may not hold "@" (user info); the host check below refuses it anyway.
    var m = text.match(/^(https?):\/\/([^\/?#]+)([\s\S]*)$/i)
    if (!m) return ""
    var host = m[2].match(/^([a-z0-9.-]+)(?::([0-9]{1,5}))?$/i)
    if (!host) return ""
    var name = host[1].toLowerCase().replace(/\.$/, "")
    if (!/^[a-z0-9](?:[a-z0-9-]{0,61}[a-z0-9])?(?:\.[a-z0-9](?:[a-z0-9-]{0,61}[a-z0-9])?)*$/.test(name)) return ""
    // WHATWG reads a numeric last label as an IP address, so refuse those.
    if (/^(?:0x[0-9a-f]*|[0-9]+)$/i.test(name.split(".").pop())) return ""
    if (host[2] && (Number(host[2]) < 1 || Number(host[2]) > 65535)) return ""
    if (/%(?![0-9a-f]{2})/i.test(m[3])) return ""
    return m[1].toLowerCase() + "://" + name + (host[2] ? ":" + String(Number(host[2])) : "") + m[3]
  }

  // An absolute path a sender may show. Kernel and runtime service paths are refused,
  // and every segment must be a plain name.
  function localPath(raw) {
    var text = bounded(raw, root.maxImagePath)
    if (text.charAt(0) !== "/" || /[\x00-\x1f\x7f-\x9f]/.test(text)) return ""
    var parts = text.slice(1).split("/")
    for (var i = 0; i < parts.length; i++) {
      if (parts[i] === "" || parts[i] === "." || parts[i] === "..") return ""
    }
    if (/^\/(proc|sys|dev)(\/|$)/.test(text)) return ""
    if (/^\/(var\/)?run(\/|$)/.test(text) && !/^\/run\/user\/[0-9]+\/./.test(text)) return ""
    return text
  }

  function fileUrl(path) {
    return "file://" + path.split("/").map(encodeURIComponent).join("/")
  }
}
