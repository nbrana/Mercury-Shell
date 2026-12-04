import QtQuick
import QtTest
import "../../shell/Services/NotificationSecurity.js" as Security

// The link, argv, glyph, image-path and trust rules every notification passes through.
TestCase {
  name: "NotificationSecurity"

  function test_httpUrlAcceptedAndCanonical_data() {
    return [
      { tag: "lowercases scheme and host", raw: "HTTPS://Example.COM/Path?q=1", want: "https://example.com/Path?q=1" },
      { tag: "adds the root path", raw: "https://example.com", want: "https://example.com/" },
      { tag: "keeps a port", raw: "http://example.com:8080/x", want: "http://example.com:8080/x" },
      { tag: "normalises a padded port", raw: "https://example.com:0443/", want: "https://example.com:443/" },
      { tag: "drops a trailing host dot", raw: "https://example.com./a", want: "https://example.com/a" },
      { tag: "keeps valid escapes", raw: "https://example.com/a%20b", want: "https://example.com/a%20b" }
    ]
  }
  function test_httpUrlAcceptedAndCanonical(row) {
    compare(Security.safeHttpUrl(row.raw), row.want)
  }

  function test_httpUrlRefused_data() {
    return [
      { tag: "javascript scheme", raw: "javascript:alert(1)" },
      { tag: "file scheme", raw: "file:///etc/passwd" },
      { tag: "user info", raw: "https://user@example.com/" },
      { tag: "user info with password", raw: "https://a:b@example.com/" },
      { tag: "dotted IPv4", raw: "https://127.0.0.1/" },
      { tag: "hex IPv4", raw: "https://0x7f.0x0.0x0.0x1/" },
      { tag: "single label host", raw: "https://localhost/" },
      { tag: "port out of range", raw: "https://example.com:70000/" },
      { tag: "port zero", raw: "https://example.com:0/" },
      { tag: "space", raw: "https://example.com/a b" },
      { tag: "backslash", raw: "https://example.com\\@evil.com/" },
      { tag: "encoded newline", raw: "https://example.com/%0a" },
      { tag: "double encoding", raw: "https://example.com/%2541" },
      { tag: "encoded backslash", raw: "https://example.com/%5c" },
      { tag: "invalid escape", raw: "https://example.com/%zz" },
      { tag: "quote", raw: "https://example.com/\"x" },
      { tag: "angle bracket", raw: "https://example.com/<x>" },
      { tag: "too long", raw: "https://example.com/" + "a".repeat(4096) },
      { tag: "not a string", raw: 42 }
    ]
  }
  function test_httpUrlRefused(row) {
    compare(Security.safeHttpUrl(row.raw), "")
  }

  function test_mailto() {
    compare(Security.safeMailtoUrl("mailto:me@Example.com"), "mailto:me@example.com")
    compare(Security.safeMailtoUrl("mailto:me@example.com?subject=hi"), "")
    compare(Security.safeMailtoUrl("mailto:a,b@example.com"), "")
    compare(Security.safeMailtoUrl("mailto:me@localhost"), "")
    compare(Security.safeExternalUrl("MAILTO:me@example.com"), "mailto:me@example.com")
    compare(Security.safeExternalUrl("mailto:me@example.com"), "mailto:me@example.com")
    compare(Security.safeExternalUrl("https://example.com/x"), "https://example.com/x")
  }

  function test_hostOf() {
    compare(Security.hostOf("https://Sub.Example.com:8080/x"), "sub.example.com")
    compare(Security.hostOf("javascript:alert(1)"), "")
  }

  function test_canonicalHostname() {
    compare(Security.canonicalHostname("Mail.Google.com"), "mail.google.com")
    compare(Security.canonicalHostname("-bad.example.com"), "")
    compare(Security.canonicalHostname("a".repeat(64) + ".com"), "")
    compare(Security.canonicalHostname("example.123"), "")
  }

  function test_execArgv() {
    compare(Security.parseExecArgv(["xdg-open", "https://example.com"]), ["xdg-open", "https://example.com"])
    compare(Security.parseExecArgv("[\"notify-send\",\"hi\"]"), ["notify-send", "hi"])
    compare(Security.parseExecArgv("rm -rf /"), null)
    compare(Security.parseExecArgv("[]"), null)
    compare(Security.parseExecArgv("[\"-rf\"]"), null)
    compare(Security.parseExecArgv("[\"\"]"), null)
    compare(Security.parseExecArgv("[\"echo\", 1]"), null)
    compare(Security.parseExecArgv("[\"echo\", \"a\\u0000b\"]"), null)
    compare(Security.parseExecArgv("{\"0\": \"echo\"}"), null)
    let many = []
    for (let i = 0; i < 33; i++) many.push("x")
    compare(Security.parseExecArgv(many), null)
    compare(Security.parseExecArgv(many.slice(0, 32)).length, 32)
  }

  function test_execActions() {
    let one = JSON.stringify([{ label: "Open", argv: ["xdg-open", "/tmp"] }])
    compare(Security.parseExecActions(one), [{ label: "Open", argv: ["xdg-open", "/tmp"] }])
    let four = JSON.stringify([1, 2, 3, 4].map(function(n) { return { label: "L" + n, argv: ["true"] } }))
    compare(Security.parseExecActions(four), null)
    compare(Security.parseExecActions(JSON.stringify([{ label: "  ", argv: ["true"] }])), null)
    compare(Security.parseExecActions(JSON.stringify([{ label: "Go", argv: ["-x"] }])), null)
    compare(Security.parseExecActions(JSON.stringify([{ label: "Go" }])), null)
    compare(Security.parseExecActions("not json"), null)
    compare(Security.parseExecActions(""), null)
  }

  function test_glyph() {
    compare(Security.safeGlyph("󰂛"), "󰂛")
    compare(Security.safeGlyph(""), "")
    compare(Security.safeGlyph("x".repeat(17)), "")
    compare(Security.safeGlyph("a\u0001"), "")
    compare(Security.safeGlyph(7), "")
  }

  function test_localImagePathAccepted_data() {
    return [
      { tag: "absolute path", raw: "/home/u/pic.png", want: "/home/u/pic.png" },
      { tag: "file URL, decoded", raw: "file:///home/u/a%20b.png", want: "/home/u/a b.png" },
      { tag: "image-path hint", raw: "image://icon//home/u/pic.png", want: "/home/u/pic.png" },
      { tag: "user runtime dir", raw: "/run/user/1000/chrome/icon.png", want: "/run/user/1000/chrome/icon.png" }
    ]
  }
  function test_localImagePathAccepted(row) {
    compare(Security.localImagePath(row.raw), row.want)
  }

  function test_localImagePathRefused_data() {
    return [
      { tag: "relative", raw: "pic.png" },
      { tag: "proc", raw: "/proc/self/environ" },
      { tag: "dev", raw: "/dev/zero" },
      { tag: "sys", raw: "/sys" },
      { tag: "run outside the user dir", raw: "/run/secrets/x" },
      { tag: "var/run", raw: "/var/run/user/1000/x" },
      { tag: "bare user runtime dir", raw: "/run/user/1000/" },
      { tag: "dot dot", raw: "/home/u/../../etc/shadow" },
      { tag: "dot", raw: "/home/./u/pic.png" },
      { tag: "double slash", raw: "/home//u/pic.png" },
      { tag: "file URL with a host", raw: "file://host/pic.png" },
      { tag: "file URL with a query", raw: "file:///home/u/pic.png?x" },
      { tag: "encoded dot dot", raw: "file:///home/u/%2e%2e/x" },
      { tag: "encoded proc", raw: "file:///%70roc/self/environ" },
      { tag: "control character", raw: "/home/u/a\nb.png" },
      { tag: "bad escape", raw: "file:///home/%zz" },
      { tag: "too long", raw: "/" + "a".repeat(1100) }
    ]
  }
  function test_localImagePathRefused(row) {
    compare(Security.localImagePath(row.raw), "")
  }

  function test_localImageUrl() {
    compare(Security.localImageUrl("/home/u/a b#1.png"), "file:///home/u/a%20b%231.png")
    compare(Security.localImageUrl("/proc/self/environ"), "")
  }

  function test_trust() {
    let token = "0123456789abcdef0123456789abcdef"
    compare(Security.trustToken(" " + token + "\n"), token)
    compare(Security.trustToken(token.toUpperCase()), "")
    compare(Security.trustToken("abc"), "")
    compare(Security.trustToken(null), "")
    verify(Security.trusted({ "mercury-trust": token }, token))
    verify(!Security.trusted({ "mercury-trust": "x" }, token))
    verify(!Security.trusted({}, token))
    verify(!Security.trusted({ "mercury-trust": "" }, ""))
    verify(!Security.trusted(null, token))
  }

  function test_hint() {
    compare(Security.hint({ "mercury-glyph": "a", "omarchy-glyph": "b" }, "glyph"), "a")
    compare(Security.hint({ "omarchy-glyph": "b" }, "glyph"), "b")
    compare(Security.hint({}, "glyph"), undefined)
    compare(Security.hint(null, "glyph"), undefined)
  }
}
