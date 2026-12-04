import QtQuick
import QtTest
import "../../shell/Services/NotificationStore.js" as Store

// Rows from senders, duplicate detection, and what is written to and read back from
// ~/.local/state/mercury/notifications/.
TestCase {
  name: "NotificationStore"

  readonly property string token: "0123456789abcdef0123456789abcdef"
  readonly property var urgency: ({ Low: 0, Normal: 1, Critical: 2 })

  function note(extra) {
    let n = { id: 5, appName: "Slack", summary: "Hi", body: "Lunch?", hints: {}, urgency: 1, expireTimeout: 5000 }
    for (let k in extra) n[k] = extra[k]
    return n
  }

  function test_snapshotBasics() {
    let row = Store.snapshot(note({ expireTimeout: -1, image: "image://icon/slack" }), "k1", urgency, token)
    compare(row.key, "k1")
    compare(row.originalId, 5)
    compare(row.app, "Slack")
    compare(row.appIcon, "slack")
    compare(row.image, "")
    compare(row.expireTimeout, 0)
    compare(row.groupKey, "app:slack")
    compare(row.bodyLine, "Lunch?")
    verify(!row.trusted)
    // Every field of the row shape is present, so a ListModel keeps every role.
    let all = Store.normalise({})
    for (let k in all) verify(row[k] !== undefined, k)
  }

  function test_snapshotDetects() {
    let row = Store.snapshot(note({ body: "Your verification code is 482913" }), "k", urgency, token)
    compare(row.code, "482913")
    compare(row.codes, "482913")
  }

  function test_snapshotLiftsBrowserSource() {
    let row = Store.snapshot(note({ appName: "Google Chrome",
                                    body: "<a href=\"https://app.slack.com/\">app.slack.com</a>Ping" }), "k", urgency, token)
    compare(row.source, "app.slack.com")
    compare(row.body, "Ping")
    compare(row.groupKey, "web:app.slack.com")
    // The site's own link is not offered as the card's link.
    compare(row.link, "")
  }

  function test_snapshotExecNeedsTrust() {
    let hints = { "mercury-exec-argv": "[\"xdg-open\",\"https://example.com\"]",
                  "mercury-actions": JSON.stringify([{ label: "Go", argv: ["true"] }]) }
    let untrusted = Store.snapshot(note({ hints: hints }), "k", urgency, token)
    compare(untrusted.execArgv, "")
    compare(untrusted.execActions, "")
    let withToken = {}
    for (let k in hints) withToken[k] = hints[k]
    withToken["mercury-trust"] = token
    let trusted = Store.snapshot(note({ hints: withToken }), "k", urgency, token)
    verify(trusted.trusted)
    compare(JSON.parse(trusted.execArgv), ["xdg-open", "https://example.com"])
    compare(JSON.parse(trusted.execActions).length, 1)
    // A wrong token is no token.
    withToken["mercury-trust"] = "f".repeat(32)
    compare(Store.snapshot(note({ hints: withToken }), "k", urgency, token).execArgv, "")
  }

  function test_snapshotImages() {
    compare(Store.snapshot(note({ image: "image://qsimage/3/7" }), "k", urgency, token).image, "image://qsimage/3/7")
    compare(Store.snapshot(note({ image: "/home/u/a.png" }), "k", urgency, token).image, "/home/u/a.png")
    compare(Store.snapshot(note({ image: "/proc/self/environ" }), "k", urgency, token).image, "")
  }

  function test_normalise() {
    let row = Store.normalise({ appIcon: "/opt/chrome/icon.png", link: "javascript:x", urgency: NaN,
                                codes: "1 2 3 4 5 6 7 8 9 10", transient: "yes" })
    compare(row.appIcon, "")
    compare(row.link, "")
    compare(row.urgency, 1)
    compare(row.codes, "1 2 3 4 5 6 7 8")
    compare(row.transient, false)
    compare(row.restored, false)
  }

  function test_isDuplicate() {
    let a = Store.normalise({ app: "HEY", summary: "Reminder", body: "Call", ts: 100 })
    let b = Store.normalise({ app: "HEY", summary: "Reminder", body: "Call", ts: 101.5, image: "/tmp/x.png" })
    verify(Store.isDuplicate(b, a))
    b.ts = 103
    verify(!Store.isDuplicate(b, a))
    let c = Store.normalise({ app: "HEY", summary: "Reminder", body: "Other", ts: 100 })
    verify(!Store.isDuplicate(c, a))
    verify(!Store.isDuplicate(null, a))
  }

  function test_persistableKeepsNoCapabilities() {
    let row = Store.normalise({ key: "k", app: "Slack", summary: "Hi", body: "see https://example.com/",
                                link: "https://example.com/", image: "/home/u/a.png", ts: 1 })
    let out = Store.persistable(row)
    compare(out.link, undefined)
    compare(out.image, undefined)
    compare(out.code, undefined)
    compare(out.rawBody, "")  // the same as body, so not stored twice
    compare(out.body, "see https://example.com/")
  }

  function test_persistableRedactsSecrets() {
    let row = Store.normalise({ key: "k", app: "Bank", summary: "Sign in", body: "Your code is 482913", code: "482913", ts: 1 })
    let out = Store.persistable(row)
    compare(out.summary, "Verification notification")
    compare(out.body, "[redacted]")
    compare(out.app, "")
    verify(JSON.stringify(out).indexOf("482913") < 0)
    // Found even when the row lost its detected code (an older build's file).
    let legacy = Store.persistable({ key: "k", summary: "Login", rawBody: "<b>OTP</b> 482913", body: "" })
    verify(JSON.stringify(legacy).indexOf("482913") < 0)
  }

  function test_persistableFitsTheLimit() {
    let row = Store.normalise({ key: "k", app: "Log", summary: "S".repeat(2000), body: "x".repeat(30000), ts: 1 })
    let out = Store.persistable(row, 4096)
    verify(Store.storedSize(out) <= 4096, Store.storedSize(out))
    verify(out.body.length > 0)
  }

  function test_closedEntry() {
    let row = Store.normalise({ key: "k", app: "Slack", summary: "Hi", ts: 1 })
    compare(Store.closedEntry(row, "dismissed", 50).closed_reason, "dismissed")
    compare(Store.closedEntry(row, "Bad Reason!", 50).closed_reason, "")
    compare(Store.closedEntry(row, "expired", 50).closed_ts, 50)
  }

  function test_history() {
    let now = 100000
    let old = { key: "old", ts: 1, closed_ts: now - 25 * 3600 }
    let recent = { key: "r", ts: 5, closed_ts: now - 60 }
    compare(Store.retain([recent, old], now).map(function(e) { return e.key }), ["r"])
    // A newer entry for a key replaces the older one; an older one does not win.
    let newer = { key: "r", ts: 9, closed_ts: now }
    let merged = Store.addHistory([recent], newer, now)
    compare(merged.length, 1)
    compare(merged[0].ts, 9)
    let stale = { key: "r", ts: 2, closed_ts: now }
    compare(Store.addHistory([recent], stale, now)[0].ts, 5)
    let many = []
    for (let i = 0; i < 150; i++) many.push({ key: "h" + i, ts: i, closed_ts: now })
    compare(Store.retain(many, now).length, 100)
  }

  function test_live() {
    let a = { key: "a", v: 1 }, b = { key: "b", v: 1 }
    let live = Store.putLive([a, b], { key: "a", v: 2 })
    compare(live.map(function(e) { return e.key + e.v }), ["a2", "b1"])
    compare(Store.liveEntry(live, "b").v, 1)
    compare(Store.liveEntry(live, "z"), null)
    compare(Store.dropLive(live, "a").length, 1)
    compare(Store.mergeLive([a], [{ key: "a", v: 3 }, { key: "c", v: 1 }]).map(function(e) { return e.key + e.v }),
            ["a3", "c1"])
    let full = []
    for (let i = 0; i < 100; i++) full.push({ key: "k" + i })
    let over = Store.putLive(full, { key: "new" })
    compare(over.length, 100)
    compare(over[0].key, "k1")
    compare(over[99].key, "new")
  }

  function test_parseLive() {
    compare(Store.parseLive(""), [])
    compare(Store.parseLive("not json"), [])
    compare(Store.parseLive("{\"key\":\"a\"}"), [])
    let text = JSON.stringify([
      { key: "a", app: "Slack", summary: "one", ts: 1 },
      { key: "a", app: "Slack", summary: "dup", ts: 2 },
      { key: "bad key!", summary: "x" },
      null, [], 7,
      { key: "b", app: "Mail", summary: "two", ts: 3, link: "https://example.com/", image: "/home/u/a.png" }
    ])
    let rows = Store.parseLive(text)
    compare(rows.map(function(r) { return r.key }), ["a", "b"])
    compare(rows[0].summary, "one")
    compare(rows[1].link, undefined)
    compare(rows[1].image, undefined)
    compare(Store.parseLive(" ".repeat(100 * 16384 * 2 + 1) + "[]"), [])
  }

  function test_parseHistory() {
    let text = JSON.stringify([
      { key: "a", summary: "kept", closed_ts: 10, closed_reason: "dismissed" },
      { key: "b", summary: "no close time" },
      { key: "c", summary: "bad time", closed_ts: "10" }
    ])
    let rows = Store.parseHistory(text)
    compare(rows.length, 1)
    compare(rows[0].closed_reason, "dismissed")
  }

  function test_quiet() {
    compare(Store.parseQuiet("{\"dnd\":true}"), { dnd: true })
    compare(Store.parseQuiet("{\"dnd\":\"yes\"}"), { dnd: false })
    compare(Store.parseQuiet("[]"), null)
    compare(Store.parseQuiet("x"), null)
    compare(Store.parseQuiet(""), null)
    compare(Store.serialiseQuiet({ dnd: 1 }), "{\"dnd\":true}\n")
  }

  function test_restored() {
    compare(Store.restored(null), null)
    compare(Store.restored({}), null)
    let normal = Store.restored({ key: "a", app: "Mail", body: "read https://example.com/x", urgency: 1 })
    verify(normal.restored)
    compare(normal.duration, 20000)
    compare(normal.link, "https://example.com/x")
    compare(Store.restored({ key: "b", app: "Mail", urgency: 2 }).duration, 0)
    compare(Store.restored({ key: "c", app: "Mail", sticky: true }).duration, 0)
  }

  function test_redactedRoundTrip() {
    let row = Store.normalise({ key: "k", app: "Bank", summary: "Sign in", body: "Your code is 482913", code: "482913", ts: 1 })
    let back = Store.parseLive(Store.serialise([Store.persistable(row)]))
    compare(back.length, 1)
    let shown = Store.restored(back[0])
    verify(Store.redacted(shown))
    compare(shown.code, "")
  }
}
