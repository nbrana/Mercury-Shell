import QtQuick
import QtTest
import "../../shell/Services/NotificationDelivery.js" as Delivery
import "../../shell/Services/NotificationLayout.js" as Layout
import "../../shell/Services/NotificationIcons.js" as Icons

// Delivery (Do Not Disturb, buttons, deck margins), deck layout and icon names.
TestCase {
  name: "NotificationRules"

  // Delivery ---------------------------------------------------------------------------

  function test_bypassesQuiet() {
    verify(Delivery.bypassesQuiet({ app: "mercury-action", trusted: true }))
    verify(!Delivery.bypassesQuiet({ app: "mercury-action", trusted: false }))
    verify(Delivery.bypassesQuiet({ app: "notify-send", urgency: 2 }))
    verify(!Delivery.bypassesQuiet({ app: "notify-send", urgency: 1 }))
    verify(!Delivery.bypassesQuiet({ app: "Slack", urgency: 2 }))
    verify(!Delivery.bypassesQuiet(null))
  }

  function test_quietReason() {
    let row = { app: "Slack", urgency: 1 }
    compare(Delivery.quietReason(row, false, false), "")
    compare(Delivery.quietReason(row, true, false), "silenced")
    compare(Delivery.quietReason(row, true, true), "silenced")
    compare(Delivery.quietReason(row, false, true), "fullscreen")
    compare(Delivery.quietReason({ app: "Bank", code: "123456" }, true, true), "")
    compare(Delivery.quietReason({ app: "mercury-action", trusted: true }, true, false), "")
  }

  function test_isEphemeral() {
    verify(Delivery.isEphemeral({ app: "Slack", transient: true }))
    verify(Delivery.isEphemeral({ app: "notify-send" }))
    verify(!Delivery.isEphemeral({ app: "Slack" }))
  }

  function test_deeds() {
    let exec = JSON.stringify([{ label: "Open", argv: ["xdg-open", "/tmp"] }])
    let out = Delivery.deeds({ codes: "111111 222222", execActions: exec }, [{ id: "default", text: "View" }])
    compare(out.map(function(d) { return d.kind }), ["code", "code", "exec", "action"])
    compare(out[1].value, "222222")
    compare(out[2].label, "Open")
    compare(out[2].value, 0)
    compare(out[3].value, "default")
    compare(Delivery.deeds({ code: "9999" }, null).length, 1)
    compare(Delivery.deeds({ execActions: "garbage" }, []).length, 0)
  }

  function test_summaryStartsWithGlyph() {
    verify(Delivery.summaryStartsWithGlyph("󰂚  Silenced"))
    verify(Delivery.summaryStartsWithGlyph("    Done"))
    verify(!Delivery.summaryStartsWithGlyph("󰂚 Silenced"))
    verify(!Delivery.summaryStartsWithGlyph("Hello  world"))
    verify(!Delivery.summaryStartsWithGlyph(""))
  }

  function test_deckMargins() {
    compare(Delivery.deckMargins("top", 30, 8), { top: 38, right: 8 })
    compare(Delivery.deckMargins("right", 30, 8), { top: 8, right: 38 })
    compare(Delivery.deckMargins("bottom", 30, 8), { top: 8, right: 8 })
    compare(Delivery.deckMargins(undefined, NaN, undefined), { top: 0, right: 0 })
  }

  function test_fillsOutput() {
    let output = { width: 1920, height: 1080 }
    verify(Delivery.fillsOutput({ layout: { window_size: [1920, 1080] } }, output))
    verify(Delivery.fillsOutput({ layout: { tile_size: [1919.5, 1079.5] } }, output))
    verify(!Delivery.fillsOutput({ layout: { window_size: [1900, 1080] } }, output))
    verify(Delivery.fillsOutput({ is_fullscreen: true, layout: { window_size: [10, 10] } }, output))
    verify(!Delivery.fillsOutput({ is_fullscreen: false, layout: { window_size: [1920, 1080] } }, output))
    verify(!Delivery.fillsOutput(null, output))
    verify(!Delivery.fillsOutput({ layout: { window_size: [1920, 1080] } }, { width: 0, height: 0 }))
  }

  // Layout -----------------------------------------------------------------------------

  function rows() {
    return [{ key: "a", groupKey: "g1" }, { key: "b", groupKey: "g1" }, { key: "c", groupKey: "g2" }]
  }

  function test_layoutCollapsed() {
    let out = Layout.compute(rows(), {})
    compare(out.decks.map(function(d) { return d.key }), ["g1", "g2"])
    compare(out.placements.a.y, 0)
    compare(out.placements.b.y, 10)
    fuzzyCompare(out.placements.b.scale, 0.965, 1e-9)
    compare(out.placements.b.opacity, 0.85)
    verify(out.placements.a.front && !out.placements.b.front)
    compare(out.placements.c.y, 76 + 10 + 12)
    compare(out.height, 98 + 76)
    compare(out.width, 380)
  }

  function test_layoutExpanded() {
    let out = Layout.compute(rows(), { expanded: true })
    compare(out.placements.b.y, 76 + 6)
    compare(out.placements.c.y, 82 + 76 + 12)
    compare(out.height, 170 + 76)
    // Only the open deck expands.
    let one = Layout.compute(rows(), { expanded: true, openDeck: "g2" })
    compare(one.placements.b.y, 10)
  }

  function test_layoutDeepDeck() {
    let deep = [0, 1, 2, 3, 4].map(function(i) { return { key: "k" + i, groupKey: "g" } })
    let out = Layout.compute(deep, { heightOf: function() { return 50 }, widthOf: function() { return 300 } })
    compare(out.placements.k2.opacity, 0.55)
    verify(out.placements.k3.hidden)
    compare(out.placements.k3.opacity, 0)
    compare(out.height, 50 + 2 * 10)
    compare(out.width, 300)
  }

  function test_layoutFrontCardSizesTheDeck() {
    let sizes = { a: 60, b: 200 }
    let out = Layout.compute(rows().slice(0, 2), { heightOf: function(k) { return sizes[k] } })
    compare(out.placements.b.height, 60)
    compare(Layout.compute([], {}).height, 0)
  }

  function test_groupKeyFor() {
    compare(Layout.groupKeyFor({ groupKey: "x", source: "s", app: "a" }), "x")
    compare(Layout.groupKeyFor({ source: "s", app: "a" }), "s")
    compare(Layout.groupKeyFor({}), "?")
  }

  // Icons ------------------------------------------------------------------------------

  function test_iconSlug() {
    compare(Icons.slug("Google Chrome"), "google-chrome")
    compare(Icons.slug("..weird..name.."), "weird..name")
    compare(Icons.slug("x".repeat(300)).length, 100)
  }

  function test_siteNames() {
    compare(Icons.siteNames("app.slack.com"), ["app.slack.com", "slack"])
    compare(Icons.siteNames("mail.google.com"), ["mail.google.com", "google", "mail"])
    compare(Icons.siteNames("not a host"), [])
  }

  function test_candidates() {
    let web = Icons.candidates({ groupKey: "web:app.slack.com", source: "app.slack.com",
                                 app: "Google Chrome", appIcon: "google-chrome" })
    compare(web.themed, ["app.slack.com", "slack", "google-chrome"])
    compare(web.entries, ["google-chrome", "Google Chrome"])
    let app = Icons.candidates({ groupKey: "app:slack", source: "Slack", app: "Slack", appIcon: "" })
    compare(app.themed, ["Slack", "slack"])
    compare(app.entries, ["Slack"])
    // An anonymous sender names no app.
    compare(Icons.candidates({ app: "notify-send", source: "notify-send", appIcon: "" }).themed, [])
    compare(Icons.candidates(null).themed, [])
  }

  function test_isSymbolic() {
    verify(Icons.isSymbolic("audio-volume-muted-symbolic"))
    verify(Icons.isSymbolic("/usr/share/icons/A/symbolic/x.svg"))
    verify(Icons.isSymbolic("image://icon/x-symbolic.svg?size=16"))
    verify(!Icons.isSymbolic("firefox"))
  }
}
