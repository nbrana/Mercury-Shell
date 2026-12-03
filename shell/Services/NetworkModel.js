// Pure helpers for Services/Network.qml and the network panel: parsing the
// mercury-network-* script output, throughput and ping sampling, and the
// display strings. Ported from omarchy/shell/plugins/panels/network/Model.js
// (behaviour only; no Hyprland or Omarchy calls). No QML types in here.
.pragma library

// "kind\tlabel\tsignal\tfreq" from `mercury-network-status`.
function parseNetworkStatus(raw) {
  var parts = String(raw || "disconnected\t\t\t").replace(/\r?\n+$/, "").split("\t")
  return {
    kind: parts[0] || "disconnected",
    label: parts[1] || "",
    signalStrength: parts[2] ? parseInt(parts[2], 10) : -1,
    frequency: parts[3] || ""
  }
}

// key<TAB>value lines -> object. iw prints SSIDs with \xNN escapes.
function parseKeyValue(raw) {
  var next = {}
  var lines = String(raw || "").split("\n")
  for (var i = 0; i < lines.length; i++) {
    var line = lines[i]
    var idx = line.indexOf("\t")
    if (idx <= 0) continue
    var key = line.substring(0, idx)
    var value = line.substring(idx + 1)
    next[key] = key === "ssid" ? decodeIwSsid(value) : value.trim()
  }
  return next
}

function decodeIwSsid(value) {
  var raw = String(value || "")
  try {
    var encoded = ""
    for (var i = 0; i < raw.length; i++) {
      if (raw[i] === "\\" && raw[i + 1] === "x" && /^[0-9a-f]{2}$/i.test(raw.substring(i + 2, i + 4))) {
        var hex = raw.substring(i + 2, i + 4)
        var byte = parseInt(hex, 16)
        encoded += byte < 32 || byte === 127 ? encodeURIComponent(raw.substring(i, i + 4)) : "%" + hex
        i += 3
      } else {
        encoded += encodeURIComponent(raw[i])
      }
    }
    return decodeURIComponent(encoded)
  } catch (error) {
    return raw
  }
}

// `mercury-network-band status` -> { band, selected, available: [] }.
function parseBandStatus(raw) {
  var next = parseKeyValue(raw)
  var available = String(next.available || "").split(" ").filter(function(t) { return t !== "" })
  return { band: next.band || "", selected: next.selected || "auto", available: available }
}

// `mercury-network-dns status` -> { provider, servers: [] }.
function parseDnsStatus(raw) {
  var lines = String(raw || "").split("\n")
  var provider = (lines[0] || "").trim() || "DHCP"
  var servers = String(lines[1] || "").split(/\s+/).filter(function(s) { return s !== "" })
  return { provider: provider, servers: servers }
}

// Bytes/s from two counter samples; resets when the interface changes.
function throughputState(previous, sample, now) {
  var prev = previous || {}
  var iface = sample.iface || ""
  var rx = parseFloat(sample.rx_bytes || "0")
  var tx = parseFloat(sample.tx_bytes || "0")
  var previousTime = Number(prev.time || 0)
  if (iface !== (prev.iface || "") || previousTime === 0) {
    return { iface: iface, rx: rx, tx: tx, time: now, down: 0, up: 0 }
  }
  var dt = (now - previousTime) / 1000
  var down = Number(prev.down || 0)
  var up = Number(prev.up || 0)
  if (dt > 0) {
    down = Math.max(0, (rx - Number(prev.rx || 0)) / dt)
    up = Math.max(0, (tx - Number(prev.tx || 0)) / dt)
  }
  return { iface: iface, rx: rx, tx: tx, time: now, down: down, up: up }
}

function pingValue(raw) {
  var value = parseFloat(raw)
  return isFinite(value) && value >= 0 ? value : null
}

// Keeps the last `limit` ping samples per interface; null is a lost probe.
function pingState(previous, sample, limit) {
  var prev = previous || {}
  var iface = sample.iface || ""
  var reset = iface === "" || iface !== (prev.iface || "")
  var router = reset ? [] : (prev.router || []).slice()
  var internet = reset ? [] : (prev.internet || []).slice()
  if (sample.router_ping_ms !== undefined) router.push(pingValue(sample.router_ping_ms))
  if (sample.internet_ping_ms !== undefined) internet.push(pingValue(sample.internet_ping_ms))
  while (router.length > limit) router.shift()
  while (internet.length > limit) internet.shift()
  return {
    iface: iface,
    router: router,
    internet: internet,
    routerMs: average(router),
    internetMs: average(internet),
    loss: lossPercent(internet)
  }
}

function average(values) {
  var total = 0
  var count = 0
  for (var i = 0; i < values.length; i++) {
    if (typeof values[i] === "number") {
      total += values[i]
      count++
    }
  }
  return count > 0 ? total / count : -1
}

function lossPercent(values) {
  if (values.length === 0) return 0
  var lost = 0
  for (var i = 0; i < values.length; i++) if (values[i] === null) lost++
  return Math.round(lost / values.length * 100)
}

function formatBytes(bytes) {
  var n = Number(bytes)
  if (!isFinite(n) || n < 0) n = 0
  if (n < 1024) return Math.round(n) + " B"
  if (n < 1024 * 1024) return (n / 1024).toFixed(1) + " KB"
  if (n < 1024 * 1024 * 1024) return (n / (1024 * 1024)).toFixed(1) + " MB"
  return (n / (1024 * 1024 * 1024)).toFixed(2) + " GB"
}

function formatRate(bytesPerSec) {
  return formatBytes(bytesPerSec) + "/s"
}

// "--" before the first sample, "Timeout" for a lost one.
function formatPing(ms, hasSamples) {
  if (!hasSamples) return "--"
  var v = parseFloat(ms)
  if (!isFinite(v) || v < 0) return "Timeout"
  return v.toFixed(v > 0 && v < 10 ? 1 : 0) + " ms"
}

function formatSpeed(mbps) {
  var v = parseInt(mbps, 10)
  if (!v || v < 0) return ""
  if (v >= 1000) return (v / 1000).toFixed(v % 1000 === 0 ? 0 : 1) + " Gbit/s"
  return v + " Mbit/s"
}

function bandForFreq(mhz) {
  var v = parseFloat(mhz)
  if (!v) return ""
  if (v >= 2400 && v < 2500) return "2.4"
  if (v >= 4900 && v < 5925) return "5"
  if (v >= 5925 && v < 7125) return "6"
  return ""
}

function bandLabel(band) {
  if (band === "auto") return "Auto"
  return band ? band + " GHz" : ""
}

// dBm to NetworkManager's 0..100 scan scale.
function dbmToPercent(dbm) {
  var v = parseFloat(dbm)
  if (!isFinite(v)) return -1
  return Math.max(0, Math.min(100, Math.round((v + 100) * 2)))
}

// Every listed network's state as one comparable string, so the list is only
// rebuilt when something on it changes.
function stateKey(rows) {
  var keys = []
  for (var i = 0; i < rows.length; i++) {
    var r = rows[i]
    keys.push([r.ssid, r.connected, r.known, r.stateChanging, r.secured, Math.round(r.signal / 5)].join("\u001f"))
  }
  return keys.join("\u001e")
}

// Connected first, then saved, then by signal. `held` (the rows on screen while a
// password is typed) keeps its order so a scan does not reshuffle under the prompt.
function sortRows(rows, held) {
  var place = Object.create(null)
  var heldList = Array.isArray(held) ? held : []
  for (var i = 0; i < heldList.length; i++) place[heldList[i].ssid] = i
  var list = rows.slice()
  list.sort(function(a, b) {
    if (a.connected !== b.connected) return a.connected ? -1 : 1
    if (a.known !== b.known) return a.known ? -1 : 1
    var aHeld = a.ssid in place
    var bHeld = b.ssid in place
    if (aHeld !== bHeld) return aHeld ? -1 : 1
    if (aHeld) return place[a.ssid] - place[b.ssid]
    if (b.signal !== a.signal) return b.signal - a.signal
    return a.ssid.localeCompare(b.ssid)
  })
  return list
}

// A failed connect's reason as text. `reasons` is the ConnectionFailReason enum.
function failureText(reason, needsCredentials, reasons) {
  var r = reasons || {}
  if (needsCredentials && reason === r.NoSecrets) return "Password required"
  if (needsCredentials && reason === r.WifiAuthTimeout) return "Wrong password"
  if (reason === r.WifiNetworkLost) return "Network lost"
  if (reason === r.WifiClientDisconnected) return "Disconnected"
  if (reason === r.WifiClientFailed) return "Connection failed"
  return "Failed to connect"
}

// Whether a failure should ask for the password again (a wrong or missing one).
function shouldReprompt(reason, needsCredentials, reasons) {
  var r = reasons || {}
  return needsCredentials && (reason === r.NoSecrets || reason === r.WifiAuthTimeout)
}

// A plain-HTTP page a captive portal can redirect. Never a Location header the
// portal sent: the browser follows the redirect itself.
var captivePortalUrl = "http://neverssl.com/"

var dnsProviders = ["DHCP", "Cloudflare", "Google", "Quad9", "AliDNS", "Custom"]

// "1.1.1.1, 2606:4700::1111 9.9.9.9" -> list, or null when one is not an address.
function parseServers(text) {
  var parts = String(text || "").split(/[\s,]+/).filter(function(s) { return s !== "" })
  if (parts.length === 0) return null
  for (var i = 0; i < parts.length; i++) {
    var s = parts[i]
    var v4 = /^\d{1,3}(\.\d{1,3}){3}$/.test(s) && s.split(".").every(function(o) { return Number(o) <= 255 })
    var v6 = /^[0-9A-Fa-f:]+$/.test(s) && s.indexOf(":") >= 0
    if (!v4 && !v6) return null
  }
  return parts
}
