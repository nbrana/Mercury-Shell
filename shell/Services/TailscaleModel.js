// Pure helpers for Services/Tailscale.qml: parsing `tailscale status --json`,
// `tailscale exit-node list` and `tailscale switch --list --json`. Ported from
// omarchy/shell/plugins/panels/tailscale/Model.js (behaviour only).
.pragma library

function filterIPv4(ips) {
  var out = []
  if (!ips || typeof ips.length !== "number") return out
  for (var i = 0; i < ips.length; i++) {
    var ip = String(ips[i] || "")
    if (/^100\./.test(ip)) out.push(ip)
  }
  return out
}

function cleanDnsName(name) {
  var value = String(name || "")
  return value.charAt(value.length - 1) === "." ? value.slice(0, -1) : value
}

function shortDnsName(name) {
  var clean = cleanDnsName(name)
  return clean === "" ? "" : (clean.split(".")[0] || clean)
}

function displayHostName(hostName, dnsName) {
  var host = String(hostName || "")
  if (host !== "" && host.toLowerCase() !== "localhost") return host
  return shortDnsName(dnsName) || host || "Unknown"
}

function isMullvadHost(name) {
  var value = String(name || "").toLowerCase()
  var suffix = ".mullvad.ts.net"
  return value.length > suffix.length && value.indexOf(suffix) === value.length - suffix.length
}

function isMullvadPeer(peer) {
  return isMullvadHost(cleanDnsName(peer && peer.DNSName)) || isMullvadHost(peer && peer.HostName)
}

// Nerd Font glyph for a peer's OS.
function osIcon(os) {
  var value = String(os || "").toLowerCase()
  if (value === "linux") return "󰌽"
  if (value === "macos" || value === "ios") return "󰀵"
  if (value === "windows") return "󰍲"
  if (value === "android") return "󰀲"
  if (value === "mullvad") return "󰖂"
  return "󰟀"
}

function accountLabel(account) {
  if (!account) return "Unknown account"
  var nickname = String(account.nickname || "")
  var name = String(account.account || "")
  if (nickname !== "" && nickname !== name) return nickname
  if (account.tailnet) return String(account.tailnet)
  if (name !== "") return name
  return String(account.id || "Unknown account")
}

function hasFileSharing(self) {
  var cap = "https://tailscale.com/cap/file-sharing"
  var capMap = (self && self.CapMap) || null
  if (capMap && capMap[cap] !== undefined) return true
  var caps = (self && self.Capabilities) || []
  for (var i = 0; i < caps.length; i++) if (String(caps[i]) === cap) return true
  return false
}

// Tailscale grades each peer as a Taildrop target (1 yes, other non-zero no); older
// daemons say nothing, so fall back to "same owner".
function isTaildropTarget(peer, selfUserId) {
  var target = peer && peer.TaildropTarget
  if (typeof target === "number" && target !== 0) return target === 1
  var owner = String((peer && peer.UserID) || "")
  return owner !== "" && owner === String(selfUserId || "")
}

function peerRow(id, peer, selfUserId) {
  var ips = filterIPv4(peer.TailscaleIPs || [])
  var name = displayHostName(peer.HostName, peer.DNSName)
  return {
    id: String(id),
    name: name,
    dnsName: cleanDnsName(peer.DNSName),
    ip: ips.length > 0 ? ips[0] : "",
    ips: ips,
    online: peer.Online === true,
    os: String(peer.OS || ""),
    exitNodeOption: peer.ExitNodeOption === true,
    exitNode: peer.ExitNode === true,
    mullvad: isMullvadPeer(peer),
    taildrop: isTaildropTarget(peer, selfUserId)
  }
}

// Status JSON -> state. `unavailable` when tailscaled did not answer.
function parseStatus(raw) {
  var text = String(raw || "").trim()
  if (text === "") return { ok: true, unavailable: true, message: "Unavailable" }
  try {
    var data = JSON.parse(text)
    var state = String(data.BackendState || "Unknown")
    var self = data.Self || {}
    var selfIps = filterIPv4(self.TailscaleIPs || data.TailscaleIPs || [])
    var selfUserId = String(self.UserID || "")
    var peers = []
    var exitNodes = []
    var current = null
    var rawPeers = data.Peer || {}
    for (var id in rawPeers) {
      var row = peerRow(id, rawPeers[id] || {}, selfUserId)
      if (row.exitNode) current = row
      if (row.mullvad) continue
      peers.push(row)
      if (row.exitNodeOption) exitNodes.push(row)
    }
    var byName = function(a, b) {
      if (a.online !== b.online) return a.online ? -1 : 1
      return a.name.localeCompare(b.name)
    }
    peers.sort(byName)
    exitNodes.sort(byName)
    var exitStatus = data.ExitNodeStatus || null
    return {
      ok: true,
      unavailable: false,
      backendState: state,
      running: state === "Running",
      needsLogin: state === "NeedsLogin",
      authUrl: String(data.AuthURL || ""),
      selfName: displayHostName(self.HostName, self.DNSName),
      selfDnsName: cleanDnsName(self.DNSName),
      selfIp: selfIps.length > 0 ? selfIps[0] : "",
      selfUserId: selfUserId,
      fileSharing: hasFileSharing(self),
      tailnet: data.CurrentTailnet ? String(data.CurrentTailnet.Name || "") : "",
      peers: peers,
      exitNodes: exitNodes,
      currentExitNode: current,
      exitNodeIp: exitStatus && exitStatus.TailscaleIPs ? (filterIPv4(exitStatus.TailscaleIPs.map(function(s) { return String(s).split("/")[0] }))[0] || "") : "",
      hasPeers: data.Peer !== undefined && data.Peer !== null
    }
  } catch (e) {
    return { ok: false, unavailable: true, message: "Status error" }
  }
}

function sliceColumn(line, start, end) {
  var text = String(line || "")
  if (start < 0 || start >= text.length) return ""
  if (end < 0) return text.substring(start).trim()
  return text.substring(start, Math.min(end, text.length)).trim()
}

// `tailscale exit-node list` (a fixed-width table) -> Mullvad nodes.
function parseExitNodeList(raw) {
  var lines = String(raw || "").split(/\r?\n/)
  var header = ""
  var at = -1
  for (var i = 0; i < lines.length; i++) {
    if (/^\s*IP\s+HOSTNAME\s+COUNTRY\s+CITY\s+STATUS\s*$/.test(lines[i])) {
      header = lines[i]
      at = i
      break
    }
  }
  if (at < 0) return []
  var cIp = header.indexOf("IP")
  var cHost = header.indexOf("HOSTNAME")
  var cCountry = header.indexOf("COUNTRY")
  var cCity = header.indexOf("CITY")
  var cStatus = header.indexOf("STATUS")
  var byHost = {}
  for (var j = at + 1; j < lines.length; j++) {
    var line = lines[j]
    if (/^\s*$/.test(line) || /^\s*#/.test(line)) continue
    var host = sliceColumn(line, cHost, cCountry)
    if (!isMullvadHost(host)) continue
    var ip = sliceColumn(line, cIp, cHost)
    var country = sliceColumn(line, cCountry, cCity)
    var city = sliceColumn(line, cCity, cStatus)
    var status = sliceColumn(line, cStatus, -1)
    byHost[host] = {
      id: "mullvad:" + host,
      name: (city && city !== "Any" ? city + ", " : "") + country,
      dnsName: host,
      ip: ip,
      country: country,
      city: city,
      online: true,
      os: "mullvad",
      mullvad: true,
      exitNode: status !== "" && status !== "-"
    }
  }
  var out = []
  for (var h in byHost) out.push(byHost[h])
  out.sort(function(a, b) {
    var c = String(a.country).localeCompare(String(b.country))
    return c !== 0 ? c : String(a.name).localeCompare(String(b.name))
  })
  return out
}

// One option per Mullvad city: { value, label, description, ip }.
function mullvadRegions(nodes) {
  var seen = {}
  var out = []
  for (var i = 0; i < nodes.length; i++) {
    var n = nodes[i]
    var country = String(n.country || "").trim()
    var city = String(n.city || "").trim()
    if (country === "" || city === "" || city === "Any") continue
    var key = country + "\n" + city
    if (seen[key]) continue
    seen[key] = true
    out.push({ value: n.ip, label: city + ", " + country, description: n.dnsName, ip: n.ip, active: n.exitNode })
  }
  out.sort(function(a, b) { return a.label.localeCompare(b.label) })
  return out
}

function parseAccounts(raw) {
  var text = String(raw || "").trim()
  var empty = { accounts: [], selectedAccountId: "", selectedAccountLabel: "" }
  if (text === "") return empty
  try {
    var parsed = JSON.parse(text)
    var list = []
    var selected = null
    if (parsed && typeof parsed.length === "number") {
      for (var i = 0; i < parsed.length; i++) {
        var r = parsed[i] || {}
        var account = {
          id: String(r.id || r.ID || ""),
          nickname: String(r.nickname || r.Nickname || r.name || r.Name || ""),
          tailnet: String(r.tailnet || r.Tailnet || ""),
          account: String(r.account || r.Account || r.loginName || r.LoginName || r.user || r.User || ""),
          selected: r.selected === true || r.Selected === true
        }
        account.label = accountLabel(account)
        list.push(account)
        if (account.selected) selected = account
      }
    }
    return {
      accounts: list,
      selectedAccountId: selected ? selected.id : "",
      selectedAccountLabel: selected ? selected.label : ""
    }
  } catch (e) {
    return empty
  }
}

// The address Taildrop and copy use: MagicDNS name first, then the IP.
function peerAddress(peer) {
  if (!peer) return ""
  return peer.dnsName || peer.ip || ""
}

function elide(text) {
  var value = String(text || "").replace(/\s+/g, " ").trim()
  return value.length > 140 ? value.substring(0, 137) + "..." : value
}

// Operator-less users get "Access denied" from the daemon's local API.
function isAccessDenied(text) {
  return /access denied|permission denied|operator|must be root|not permitted/i.test(String(text || ""))
}

function matches(peer, query) {
  var q = String(query || "").trim().toLowerCase()
  if (q === "") return true
  return [peer.name, peer.dnsName, peer.ip, peer.os].join(" ").toLowerCase().indexOf(q) >= 0
}
