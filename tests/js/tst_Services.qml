import QtQuick
import QtTest
import "../../shell/Services/ElsewhenZones.js" as Zones
import "../../shell/Services/NetworkModel.js" as Net
import "../../shell/Services/TailscaleModel.js" as Ts
import "../../shell/Services/AudioModel.js" as Audio
import "../../shell/Bar/Glyphs.js" as Glyphs

// Parsers and display rules for the services' command output: time zones (zdump),
// network scripts, tailscale, PipeWire/MPRIS labels, and the bar's glyph choices.
TestCase {
  name: "Services"

  // Elsewhen: real `zdump -v -c 2026,2027` output, edge lines included ---------------

  readonly property string zdump: [
    "America/New_York  -9223372036854775808 (gmtime failed) = -9223372036854775808 (localtime failed)",
    "America/New_York  Thu Jan  1 04:56:02 -2147481748 UT = Thu Jan  1 00:00:00 -2147481748 LMT isdst=0 gmtoff=-17762",
    "America/New_York  Sun Mar  8 06:59:59 2026 UT = Sun Mar  8 01:59:59 2026 EST isdst=0 gmtoff=-18000",
    "America/New_York  Sun Mar  8 07:00:00 2026 UT = Sun Mar  8 03:00:00 2026 EDT isdst=1 gmtoff=-14400",
    "America/New_York  Sun Nov  1 05:59:59 2026 UT = Sun Nov  1 01:59:59 2026 EDT isdst=1 gmtoff=-14400",
    "America/New_York  Sun Nov  1 06:00:00 2026 UT = Sun Nov  1 01:00:00 2026 EST isdst=0 gmtoff=-18000",
    "America/New_York  Wed Dec 31 23:59:59 2147485547 UT = Wed Dec 31 18:59:59 2147485547 EST isdst=0 gmtoff=-18000",
    "Asia/Tokyo    -67768040609774339 (gmtime failed) = Thu Jan  1 00:00:00 -2147481748 LMT isdst=0 gmtoff=33539",
    "Asia/Tokyo    Thu Jan  1 00:00:00 -2147481748 UT = Thu Jan  1 09:18:59 -2147481748 LMT isdst=0 gmtoff=33539",
    "Asia/Tokyo    Wed Dec 31 14:59:59 2147485547 UT = Wed Dec 31 23:59:59 2147485547 JST isdst=0 gmtoff=32400",
    "Asia/Kolkata  Wed Dec 31 18:29:59 2147485547 UT = Wed Dec 31 23:59:59 2147485547 IST isdst=0 gmtoff=19800",
    ""
  ].join("\n")

  function test_zones() {
    let table = Zones.parseZdump(zdump)
    compare(table["America/New_York"].changes.length, 4)
    compare(table["America/New_York"].tail, -300)
    compare(table["Asia/Tokyo"].changes.length, 0)
    compare(Zones.offsetAt(table, "America/New_York", Date.UTC(2026, 0, 15)), -300)
    compare(Zones.offsetAt(table, "America/New_York", Date.UTC(2026, 6, 1)), -240)
    compare(Zones.offsetAt(table, "America/New_York", Date.UTC(2026, 11, 1)), -300)
    compare(Zones.offsetAt(table, "Asia/Tokyo", Date.UTC(2026, 6, 1)), 540)
    compare(Zones.offsetAt(table, "Asia/Kolkata", Date.UTC(2026, 6, 1)), 330)
    compare(Zones.offsetAt(table, "Mars/Olympus", 0), null)
    compare(Zones.offsetAt(null, "Asia/Tokyo", 0), null)
  }

  function test_zonesAcrossTheChange() {
    let table = Zones.parseZdump(zdump)
    let before = Zones.partsAt(table, "America/New_York", Date.UTC(2026, 2, 8, 6, 59, 59))
    compare([before.hour, before.minute, before.second], [1, 59, 59])
    let after = Zones.partsAt(table, "America/New_York", Date.UTC(2026, 2, 8, 7, 0, 0))
    compare([after.hour, after.minute, after.second], [3, 0, 0])
    compare(after.weekday, 0)
    let india = Zones.partsAt(table, "Asia/Kolkata", Date.UTC(2026, 11, 31, 20, 0, 0))
    compare([india.year, india.month, india.day, india.hour, india.minute], [2027, 1, 1, 1, 30])
    compare(Zones.partsAt(table, "Nowhere", 0), null)
  }

  // Network ----------------------------------------------------------------------------

  function test_networkStatus() {
    compare(Net.parseNetworkStatus("wifi\tHome\t72\t5180\n"),
            { kind: "wifi", label: "Home", signalStrength: 72, frequency: "5180" })
    compare(Net.parseNetworkStatus(""), { kind: "disconnected", label: "", signalStrength: -1, frequency: "" })
    compare(Net.parseNetworkStatus("ethernet\tenp3s0"), { kind: "ethernet", label: "enp3s0", signalStrength: -1, frequency: "" })
  }

  function test_networkKeyValues() {
    let kv = Net.parseKeyValue("ssid\tcaf\\xc3\\xa9\nsignal\t -60 \nnot a pair\n\tvalue\n")
    compare(kv.ssid, "café")
    compare(kv.signal, "-60")
    compare(Object.keys(kv).length, 2)
    compare(Net.decodeIwSsid("a\\x01b"), "a\\x01b")  // control bytes stay escaped
    compare(Net.decodeIwSsid("100%"), "100%")
    compare(Net.decodeIwSsid("bad\\xff"), "bad\\xff")
    compare(Net.parseBandStatus("band\t5\nselected\tauto\navailable\t2.4 5  6\n"),
            { band: "5", selected: "auto", available: ["2.4", "5", "6"] })
    compare(Net.parseBandStatus(""), { band: "", selected: "auto", available: [] })
    compare(Net.parseDnsStatus("Cloudflare\n1.1.1.1 1.0.0.1\n"), { provider: "Cloudflare", servers: ["1.1.1.1", "1.0.0.1"] })
    compare(Net.parseDnsStatus(""), { provider: "DHCP", servers: [] })
  }

  function test_throughput() {
    let first = Net.throughputState(null, { iface: "wlan0", rx_bytes: "1000", tx_bytes: "0" }, 1000)
    compare([first.down, first.up], [0, 0])
    let second = Net.throughputState(first, { iface: "wlan0", rx_bytes: "3000", tx_bytes: "500" }, 3000)
    compare([second.down, second.up], [1000, 250])
    let wrapped = Net.throughputState(second, { iface: "wlan0", rx_bytes: "10", tx_bytes: "10" }, 4000)
    compare([wrapped.down, wrapped.up], [0, 0])
    let moved = Net.throughputState(second, { iface: "eth0", rx_bytes: "99999", tx_bytes: "0" }, 4000)
    compare([moved.down, moved.iface], [0, "eth0"])
  }

  function test_ping() {
    let s = null
    let samples = ["10", "x", "20", "30"]
    for (let i = 0; i < samples.length; i++)
      s = Net.pingState(s, { iface: "wlan0", router_ping_ms: "1", internet_ping_ms: samples[i] }, 3)
    compare(s.internet, [null, 20, 30])
    compare(s.internetMs, 25)
    compare(s.loss, 33)
    compare(s.routerMs, 1)
    let reset = Net.pingState(s, { iface: "eth0", internet_ping_ms: "5" }, 3)
    compare(reset.internet, [5])
    compare(reset.routerMs, -1)
    compare(Net.pingValue("-3"), null)
  }

  function test_networkFormat() {
    compare(Net.formatBytes(512), "512 B")
    compare(Net.formatBytes(1536), "1.5 KB")
    compare(Net.formatBytes(5 * 1024 * 1024), "5.0 MB")
    compare(Net.formatBytes(1.5 * 1024 * 1024 * 1024), "1.50 GB")
    compare(Net.formatBytes(-4), "0 B")
    compare(Net.formatRate(2048), "2.0 KB/s")
    compare(Net.formatPing(5.5, true), "5.5 ms")
    compare(Net.formatPing(42.4, true), "42 ms")
    compare(Net.formatPing(0, true), "0 ms")
    compare(Net.formatPing(-1, true), "Timeout")
    compare(Net.formatPing(5, false), "--")
    compare(Net.formatSpeed(1000), "1 Gbit/s")
    compare(Net.formatSpeed(2500), "2.5 Gbit/s")
    compare(Net.formatSpeed("300"), "300 Mbit/s")
    compare(Net.formatSpeed(0), "")
    compare(Net.bandForFreq(2437), "2.4")
    compare(Net.bandForFreq("5180"), "5")
    compare(Net.bandForFreq(5955), "6")
    compare(Net.bandForFreq(60000), "")
    compare(Net.bandLabel("auto"), "Auto")
    compare(Net.bandLabel("5"), "5 GHz")
    compare(Net.dbmToPercent(-50), 100)
    compare(Net.dbmToPercent(-70), 60)
    compare(Net.dbmToPercent(-110), 0)
    compare(Net.dbmToPercent("x"), -1)
  }

  function test_networkRows() {
    let rows = [
      { ssid: "Weak", connected: false, known: false, signal: 20 },
      { ssid: "Saved", connected: false, known: true, signal: 10 },
      { ssid: "Strong", connected: false, known: false, signal: 90 },
      { ssid: "Here", connected: true, known: true, signal: 50 }
    ]
    compare(Net.sortRows(rows).map(function(r) { return r.ssid }), ["Here", "Saved", "Strong", "Weak"])
    // Rows on screen while a password is typed keep their place.
    compare(Net.sortRows(rows, [{ ssid: "Weak" }, { ssid: "Strong" }]).map(function(r) { return r.ssid }),
            ["Here", "Saved", "Weak", "Strong"])
    let a = Net.stateKey(rows)
    rows[0].signal = 21
    compare(Net.stateKey(rows), a)  // a small signal change does not rebuild the list
    rows[0].signal = 40
    verify(Net.stateKey(rows) !== a)
  }

  function test_networkFailures() {
    let reasons = { NoSecrets: 1, WifiAuthTimeout: 2, WifiNetworkLost: 3, WifiClientDisconnected: 4, WifiClientFailed: 5 }
    compare(Net.failureText(1, true, reasons), "Password required")
    compare(Net.failureText(2, true, reasons), "Wrong password")
    compare(Net.failureText(2, false, reasons), "Failed to connect")
    compare(Net.failureText(3, false, reasons), "Network lost")
    verify(Net.shouldReprompt(2, true, reasons))
    verify(!Net.shouldReprompt(3, true, reasons))
    verify(!Net.shouldReprompt(1, false, reasons))
  }

  function test_parseServers() {
    compare(Net.parseServers("1.1.1.1, 2606:4700::1111 9.9.9.9"), ["1.1.1.1", "2606:4700::1111", "9.9.9.9"])
    compare(Net.parseServers("1.1.1.256"), null)
    compare(Net.parseServers("dns.example.com"), null)
    compare(Net.parseServers("  "), null)
  }

  // Tailscale --------------------------------------------------------------------------

  readonly property string tsStatus: JSON.stringify({
    BackendState: "Running",
    CurrentTailnet: { Name: "example.ts.net" },
    Self: { HostName: "localhost", DNSName: "laptop.example.ts.net.", TailscaleIPs: ["fd7a::1", "100.64.0.1"],
            UserID: 7, CapMap: { "https://tailscale.com/cap/file-sharing": null } },
    Peer: {
      "k1": { HostName: "zed", DNSName: "zed.example.ts.net.", TailscaleIPs: ["100.64.0.2"], Online: true, OS: "linux", UserID: 7 },
      "k2": { HostName: "alpha", DNSName: "alpha.example.ts.net.", TailscaleIPs: ["100.64.0.3"], Online: false, OS: "windows",
              ExitNodeOption: true, UserID: 8, TaildropTarget: 2 },
      "k3": { HostName: "beta", DNSName: "beta.example.ts.net.", TailscaleIPs: ["100.64.0.4"], Online: true, OS: "macOS",
              ExitNodeOption: true, ExitNode: true, UserID: 9, TaildropTarget: 1 },
      "k4": { HostName: "se-sto-wg-001", DNSName: "se-sto-wg-001.mullvad.ts.net.", TailscaleIPs: ["100.80.0.1"], Online: true,
              ExitNodeOption: true }
    },
    ExitNodeStatus: { TailscaleIPs: ["100.64.0.4/32", "fd7a::4/128"] }
  })

  function test_tailscaleStatus() {
    let s = Ts.parseStatus(tsStatus)
    verify(s.ok && s.running && !s.unavailable)
    compare(s.selfName, "laptop")
    compare(s.selfIp, "100.64.0.1")
    compare(s.tailnet, "example.ts.net")
    verify(s.fileSharing)
    // Online first, then by name; Mullvad nodes stay out of the peer list.
    compare(s.peers.map(function(p) { return p.name }), ["beta", "zed", "alpha"])
    compare(s.exitNodes.map(function(p) { return p.name }), ["beta", "alpha"])
    compare(s.currentExitNode.name, "beta")
    compare(s.exitNodeIp, "100.64.0.4")
    compare(s.peers[1].dnsName, "zed.example.ts.net")
    verify(s.peers[1].taildrop)   // same owner, no grade
    verify(s.peers[0].taildrop)   // graded 1
    verify(!s.peers[2].taildrop)  // graded 2
  }

  function test_tailscaleStatusEdges() {
    let empty = Ts.parseStatus("")
    verify(empty.unavailable && empty.ok)
    let broken = Ts.parseStatus("{")
    verify(!broken.ok && broken.unavailable)
    let login = Ts.parseStatus("{\"BackendState\":\"NeedsLogin\",\"AuthURL\":\"https://login.tailscale.com/a/x\"}")
    verify(login.needsLogin && !login.running)
    compare(login.authUrl, "https://login.tailscale.com/a/x")
    verify(!login.hasPeers)
  }

  function test_exitNodeList() {
    function row(ip, host, country, city, status) {
      return " " + ip.padEnd(20) + host.padEnd(40) + country.padEnd(10) + city.padEnd(16) + status
    }
    let text = [
      "",
      " " + "IP".padEnd(20) + "HOSTNAME".padEnd(40) + "COUNTRY".padEnd(10) + "CITY".padEnd(16) + "STATUS",
      row("100.80.0.2", "us-nyc-wg-301.mullvad.ts.net", "USA", "New York, NY", "selected"),
      row("100.80.0.1", "se-sto-wg-001.mullvad.ts.net", "Sweden", "Stockholm", "-"),
      row("100.80.0.3", "se-got-wg-001.mullvad.ts.net", "Sweden", "Any", "-"),
      row("100.64.0.4", "beta.example.ts.net", "-", "-", "-"),
      "",
      "# To view the complete list of exit nodes, use `tailscale exit-node list --filter=...`"
    ].join("\n")
    let nodes = Ts.parseExitNodeList(text)
    compare(nodes.map(function(n) { return n.name }), ["Stockholm, Sweden", "Sweden", "New York, NY, USA"])
    verify(nodes[2].exitNode)
    verify(!nodes[0].exitNode)
    compare(nodes[0].ip, "100.80.0.1")
    let regions = Ts.mullvadRegions(nodes)
    compare(regions.map(function(r) { return r.label }), ["New York, NY, USA", "Stockholm, Sweden"])
    compare(Ts.parseExitNodeList("no table here"), [])
  }

  function test_tailscaleAccounts() {
    let parsed = Ts.parseAccounts(JSON.stringify([
      { id: "1", nickname: "Work", account: "me@work.example", selected: false },
      { ID: "2", Account: "me@home.example", Selected: true },
      { id: "3", tailnet: "family.ts.net", account: "x" }
    ]))
    compare(parsed.accounts.map(function(a) { return a.label }), ["Work", "me@home.example", "family.ts.net"])
    compare(parsed.selectedAccountId, "2")
    compare(Ts.parseAccounts("garbage").accounts, [])
    compare(Ts.accountLabel(null), "Unknown account")
  }

  function test_tailscaleHelpers() {
    compare(Ts.displayHostName("", "box.tail.ts.net."), "box")
    compare(Ts.displayHostName("", ""), "Unknown")
    verify(Ts.isMullvadHost("SE-STO.mullvad.ts.net"))
    verify(!Ts.isMullvadHost(".mullvad.ts.net"))
    compare(Ts.osIcon("Linux"), Ts.osIcon("linux"))
    compare(Ts.peerAddress({ dnsName: "", ip: "100.64.0.9" }), "100.64.0.9")
    compare(Ts.elide("a".repeat(200)).length, 140)
    compare(Ts.elide("  a \n b  "), "a b")
    verify(Ts.isAccessDenied("Access denied: watch IPN bus access denied"))
    verify(!Ts.isAccessDenied("timeout"))
    verify(Ts.matches({ name: "beta", dnsName: "beta.ts.net", ip: "100.64.0.4", os: "macOS" }, " MAC "))
    compare(Ts.filterIPv4(["fd7a::1", "100.1.2.3", "10.0.0.1"]), ["100.1.2.3"])
  }

  // Audio ------------------------------------------------------------------------------

  function node(name, extra) {
    let n = { id: 1, name: name, description: "", nickname: "", ready: true, properties: {} }
    for (let k in extra) n[k] = extra[k]
    return n
  }

  function test_audioRows() {
    compare(Audio.rowSnapshot([{ id: 3, name: "a" }, null, { name: "no id" }, { id: 0 }]),
            [{ id: 3, name: "a" }, { id: 0, name: "" }])
    compare(Audio.parseAvailability("speaker\t1\nheadset\t0\n\tx\nbad\n"), { speaker: true, headset: false })
    let a = { name: "a" }, b = { name: "b" }, cur = { name: "c" }
    compare(Audio.availableDevices([a, b, cur], { b: false, c: false }, cur), [cur, a])
    verify(Audio.isPlaybackStream({ isStream: true, type: "Stream/Output/Audio" }))
    verify(!Audio.isPlaybackStream({ isStream: false, isSink: true }))
    verify(Audio.isUntypedSource({ name: "easyeffects_source" }, { easyeffects_source: true }))
    verify(!Audio.isUntypedSource({ name: "x", audio: {} }, { x: true }))
  }

  function test_audioLabels() {
    compare(Audio.friendlyDeviceLabel("Built-in Audio Analog Stereo Output"), "Analog Stereo")
    compare(Audio.friendlyDeviceLabel("sof-soundwire Microphones Input"), "Microphone")
    compare(Audio.nodeLabel(node("alsa_output", { nickname: "Desk Speakers" })), "Desk Speakers")
    compare(Audio.nodeLabel(node("alsa_output", { properties: { "node.description": "HDMI Output" } })), "HDMI")
    compare(Audio.nodeLabel(null), "Unknown")
    compare(Audio.sinkGlyph(node("bluez_output.AA_BB", { description: "Sony WH-1000XM5" })), Audio.GLYPH_BLUETOOTH)
    compare(Audio.sinkGlyph(node("x", { description: "AirPods Pro" })), Audio.GLYPH_HEADPHONES)
    compare(Audio.sinkGlyph(node("alsa_output.hdmi-stereo")), Audio.GLYPH_DISPLAY)
    compare(Audio.sinkGlyph(node("alsa_output.analog")), Audio.GLYPH_SPEAKER)
    compare(Audio.sourceGlyph(node("x", { description: "HD Webcam C920" })), Audio.GLYPH_WEBCAM)
    compare(Audio.volumeName(0.5, true), "Muted")
    compare(Audio.volumeName(0, false), "Silenced")
    compare(Audio.volumeName(0.5, false), "Steady groove")
    compare(Audio.volumeName(1.2, false), "Concert hall")
    compare(Audio.volumeName(0.05, false), "Whisper")
  }

  function test_streamLabels() {
    let spotifyStream = node("spotify", { isStream: true, properties: { "application.name": "spotify" } })
    let players = [{ identity: "Spotify", isPlaying: true }, { identity: "Firefox", isPlaying: true }]
    compare(Audio.streamLabel(spotifyStream, players, []), "Spotify")
    // A generic stream name takes the one player no other stream already stands for.
    let generic = node("audio-src", { isStream: true, properties: { "application.name": "audio-src" } })
    let firefox = node("firefox", { isStream: true, properties: { "application.name": "Firefox" } })
    compare(Audio.streamLabel(generic, players, [generic, firefox]), "Spotify")
    verify(Audio.streamRepresentsPlayer(generic, players[0], players, [generic, firefox]))
    verify(!Audio.streamRepresentsPlayer(generic, players[1], players, [generic, firefox]))
    // Two candidates and nothing to tell them apart: no guess.
    compare(Audio.streamLabel(generic, players, [generic]), "audio-src")
    // playerctld is a proxy for the real player and loses to it.
    let proxied = [{ identity: "Spotify", isPlaying: true, dbusName: "org.mpris.MediaPlayer2.playerctld" },
                   { identity: "Spotify", isPlaying: true }]
    compare(Audio.mprisLabelsFor(proxied, function() { return true }), "Spotify")
    compare(Audio.streamLabel(null, [], []), "Stream")
  }

  function test_wpctl() {
    compare(Audio.parseWpctlVolume("Volume: 0.45 [MUTED]"), { volume: 0.45, muted: true })
    compare(Audio.parseWpctlVolume("Volume: 2.00"), { volume: 1.5, muted: false })
    compare(Audio.parseWpctlVolume("error"), null)
  }

  // Glyphs -----------------------------------------------------------------------------

  function wellFormed(s) {
    return typeof s === "string" && s.length > 0 && !/[\uD800-\uDBFF](?![\uDC00-\uDFFF])|(^|[^\uD800-\uDBFF])[\uDC00-\uDFFF]/.test(s)
  }

  function test_glyphChoices() {
    compare(Glyphs.volume(false, 1, false, false), Glyphs.VOL_MUTED)
    compare(Glyphs.volume(true, 1, false, true), Glyphs.VOL_HEADPHONES)
    compare(Glyphs.volume(true, 0.7, false, false), Glyphs.VOL_HIGH)
    compare(Glyphs.volume(true, 0.4, false, false), Glyphs.VOL_MID)
    compare(Glyphs.volume(true, 0.1, false, false), Glyphs.VOL_LOW)
    compare(Glyphs.volume(true, 0.7, true, false), Glyphs.VOL_MUTED)
    compare(Glyphs.wifi(100), Glyphs.WIFI[4])
    compare(Glyphs.wifi(45), Glyphs.WIFI[2])
    compare(Glyphs.wifi("junk"), Glyphs.WIFI[0])
    compare(Glyphs.battery(100, false, false), Glyphs.BATTERY[9])
    compare(Glyphs.battery(55, true, false), Glyphs.BATTERY_CHARGING[5])
    compare(Glyphs.battery(-5, false, false), Glyphs.BATTERY[0])
    compare(Glyphs.battery(40, false, true), Glyphs.BATTERY_FULL)
    compare(Glyphs.weather(113, false), "")
    compare(Glyphs.weather(113, true), "")
    compare(Glyphs.weather(9999, false), "")
  }

  function test_glyphsWellFormed() {
    let lists = [Glyphs.WIFI, Glyphs.BATTERY, Glyphs.BATTERY_CHARGING]
    compare(Glyphs.WIFI.length, 5)
    compare(Glyphs.BATTERY.length, 10)
    compare(Glyphs.BATTERY_CHARGING.length, 10)
    for (let i = 0; i < lists.length; i++)
      for (let j = 0; j < lists[i].length; j++) verify(wellFormed(lists[i][j]), i + ":" + j)
    let singles = [Glyphs.MENU, Glyphs.CPU, Glyphs.RAM, Glyphs.DND, Glyphs.BT_ON, Glyphs.MIC_OFF, Glyphs.ETHERNET,
                   Glyphs.PROFILE["power-saver"], Glyphs.PROFILE.balanced, Glyphs.PROFILE.performance]
    for (let k = 0; k < singles.length; k++) verify(wellFormed(singles[k]), k)
  }
}
