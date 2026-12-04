import QtQuick
import QtTest
import "../../shell/Services/NotificationMarkup.js" as Markup

// What a card draws from a sender's body, and which deck it joins.
TestCase {
  name: "NotificationMarkup"

  function test_decodeEntities_data() {
    return [
      { tag: "named", text: "Tom &amp; Jerry", want: "Tom & Jerry" },
      { tag: "stacked escapes (relays)", text: "&amp;quot;hi&amp;quot;", want: "\"hi\"" },
      { tag: "decimal and hex", text: "&#65;&#x42;", want: "AB" },
      { tag: "astral code point", text: "&#128512;", want: "😀" },
      { tag: "NUL kept escaped", text: "&#0;", want: "&#0;" },
      { tag: "out of range kept", text: "&#x110000;", want: "&#x110000;" },
      { tag: "unknown entity kept", text: "&bogus;", want: "&bogus;" },
      { tag: "not a string", text: undefined, want: "" }
    ]
  }
  function test_decodeEntities(row) {
    compare(Markup.decodeEntities(row.text), row.want)
  }

  function test_render_data() {
    return [
      { tag: "allowed tags kept", body: "a <b>bold</b> <i>it</i>", want: "a <b>bold</b> <i>it</i>" },
      { tag: "em and strong mapped", body: "<em>x</em><strong>y</strong>", want: "<i>x</i><b>y</b>" },
      { tag: "script escaped", body: "<script>x</script>", want: "&lt;script&gt;x&lt;/script&gt;" },
      { tag: "img escaped", body: "<img src=x onerror=y>", want: "&lt;img src=x onerror=y&gt;" },
      { tag: "heart stays text", body: "I <3 you", want: "I &lt;3 you" },
      // Entities are decoded before the allow-list runs, so an escaped allowed tag is markup.
      { tag: "escaped allowed tag decoded", body: "&lt;b&gt;x&lt;/b&gt;", want: "<b>x</b>" },
      { tag: "escaped script stays text", body: "&lt;script&gt;", want: "&lt;script&gt;" },
      { tag: "newlines", body: "a\nb\r\nc", want: "a<br/>b<br/>c" },
      { tag: "br kept", body: "a<br>b<br />c", want: "a<br/>b<br/>c" },
      { tag: "safe anchor kept", body: "<a href=\"https://example.com/\">site</a>",
        want: "<a href=\"https://example.com/\">site</a>" },
      { tag: "unsafe anchor loses its link", body: "<a href=\"javascript:alert(1)\">click</a>", want: "click" },
      { tag: "bare URL linked, sentence dot left out", body: "see https://example.com/x.",
        want: "see <a href=\"https://example.com/x\">https://example.com/x</a>." },
      { tag: "query ampersand", body: "https://example.com/?a=1&b=2",
        want: "<a href=\"https://example.com/?a=1&amp;b=2\">https://example.com/?a=1&amp;b=2</a>" },
      { tag: "unsafe bare URL left alone", body: "https://127.0.0.1/x", want: "https://127.0.0.1/x" }
    ]
  }
  function test_render(row) {
    compare(Markup.render(row.body), row.want)
  }

  function test_renderKeepsSenderLinksOnly() {
    // With its own anchor, the body's bare URLs are not linked as well.
    let out = Markup.render("<a href=\"https://a.example.com/\">a</a> and https://b.example.com/")
    compare(out, "<a href=\"https://a.example.com/\">a</a> and https://b.example.com/")
  }

  function test_oneLine() {
    compare(Markup.oneLine("<b>Tom</b> &amp;\n  Jerry"), "Tom & Jerry")
    compare(Markup.oneLine("I <3 you"), "I <3 you")
    compare(Markup.oneLine(""), "")
  }

  function test_liftSource() {
    let lifted = Markup.liftSource("<a href=\"https://web.whatsapp.com/\">web.whatsapp.com</a>Hello")
    compare(lifted.source, "web.whatsapp.com")
    compare(lifted.body, "Hello")
    // A link whose label is prose is the sender's content, not its name.
    lifted = Markup.liftSource("<a href=\"https://example.com/\">click here</a> now")
    compare(lifted.source, "")
    compare(lifted.body, "<a href=\"https://example.com/\">click here</a> now")
    compare(Markup.liftSource("<a href=\"javascript:x\">example.com</a>").source, "")
  }

  function test_identify() {
    let body = "<a href=\"https://app.slack.com/\">app.slack.com</a>New message"
    let chrome = Markup.identify({ app: "Google Chrome", summary: "S", body: body })
    compare(chrome.source, "app.slack.com")
    compare(chrome.body, "New message")
    compare(chrome.summary, "S")
    // Only a browser's leading anchor names a site.
    let other = Markup.identify({ app: "Thunderbird", summary: "S", body: body })
    compare(other.source, "Thunderbird")
    compare(other.body, body)
  }

  function test_isBrowser() {
    verify(Markup.isBrowser("Firefox"))
    verify(Markup.isBrowser(" google chrome "))
    verify(!Markup.isBrowser("Slack"))
    verify(!Markup.isBrowser(""))
  }

  function test_regroup() {
    compare(Markup.regroup({ app: "notify-send", key: "k1" }), "toast:k1")
    compare(Markup.regroup({ app: "mercury-action", key: "k2" }), "toast:k2")
    compare(Markup.regroup({ app: "Firefox", source: "Mail.Example.com" }), "web:mail.example.com")
    compare(Markup.regroup({ app: "Firefox", source: "Firefox" }), "app:firefox")
    compare(Markup.regroup({ app: "Firefox", source: "not a host" }), "app:firefox")
    compare(Markup.regroup({ app: "Slack Desktop!" }), "app:slack-desktop")
  }
}
