import QtQuick
import QtTest
import "../../shell/Services/NotificationDetect.js" as Detect

// Verification codes and links a card offers. A false positive is worse than a miss.
TestCase {
  name: "NotificationDetect"

  function test_codes_data() {
    return [
      { tag: "plain", text: "Your verification code is 482913", want: ["482913"] },
      { tag: "code before its keyword", text: "482913 is your login code", want: ["482913"] },
      { tag: "split with a space", text: "Your code: 482 913", want: ["482913"] },
      { tag: "split with a dash", text: "OTP 482-913", want: ["482913"] },
      { tag: "Google prefix", text: "G-482913 is your Google verification code", want: ["482913"] },
      { tag: "alphanumeric", text: "Use code A9F3K2 to sign in", want: ["A9F3K2"] },
      { tag: "two codes", text: "Codes: 111111 and 222222. Your code expires soon", want: ["111111", "222222"] },
      { tag: "no keyword", text: "412 passed, 3 failed", want: [] },
      { tag: "order number", text: "Order 48213377 has shipped", want: [] },
      { tag: "product name, not a keyword", text: "Claude Code finished build 48213", want: [] },
      { tag: "VS Code", text: "VS Code update 18062 is ready", want: [] },
      { tag: "year", text: "Your code 2026", want: [] },
      { tag: "too short", text: "Your PIN is 123", want: [] },
      { tag: "caps word, no digit", text: "Use code SAVETWENTY", want: [] },
      { tag: "far from the keyword", text: "code" + " filler".repeat(20) + " 482913", want: [] }
    ]
  }
  function test_codes(row) {
    compare(Detect.codes(row.text), row.want)
  }

  function test_codesCapped() {
    let text = "Your codes:"
    for (let i = 0; i < 12; i++) text += " " + (100000 + i) + " code"
    compare(Detect.codes(text).length, 8)
  }

  function test_links() {
    compare(Detect.links("see https://example.com/a, and again https://example.com/a."), ["https://example.com/a"])
    compare(Detect.links("(https://example.com/x) and https://127.0.0.1/"), ["https://example.com/x"])
    compare(Detect.links("no links here"), [])
  }

  function test_scan() {
    let found = Detect.scan("Sign in", "Your verification code is 123456. Or open https://example.com/login")
    compare(found.code, "123456")
    compare(found.codes, "123456")
    compare(found.link, "https://example.com/login")
    let none = Detect.scan("Hello", "Lunch?")
    compare(none.code, "")
    compare(none.codes, "")
    compare(none.link, "")
  }
}
