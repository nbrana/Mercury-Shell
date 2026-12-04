import QtQuick
import QtTest
import "../../shell/Overlays/DockModel.js" as Dock
import "../../shell/Overlays/ImagePickerModel.js" as Picker
import "../../shell/Overlays/LockFingerprint.js" as LockFp
import "../../shell/Overlays/FingerprintModel.js" as Enroll

// The overlays' pure models: the dock, the image picker carousel, the lock screen's
// fingerprint loop and the enrollment helper's protocol.
TestCase {
  name: "Overlays"

  // Dock -------------------------------------------------------------------------------

  function test_dockNormalise() {
    compare(Dock.normalizePosition(" Left "), "left")
    compare(Dock.normalizePosition("middle"), "bottom")
    compare(Dock.normalizeVisibility("HIDDEN"), "hidden")
    compare(Dock.normalizeVisibility(null), "always")
    verify(Dock.isVertical("right"))
    verify(!Dock.isVertical("nonsense"))
    compare(Dock.normalizeId(" firefox.desktop "), "firefox")
    compare(Dock.pinnedIds(["a.desktop", "a", "", "b"]), ["a", "b"])
    compare(Dock.pinnedIds("not a list"), [])
  }

  function test_nearestEdge() {
    compare(Dock.nearestEdge(10, 500, 1920, 1080, "top"), "left")
    compare(Dock.nearestEdge(960, 5, 1920, 1080, "top"), "left")  // never the bar's edge
    compare(Dock.nearestEdge(960, 5, 1920, 1080, "bottom"), "top")
    compare(Dock.nearestEdge(960, 1075, 1920, 1080, "top"), "bottom")
  }

  function test_buildItems() {
    let windows = [
      { key: "term", hasEntry: true, workspaceId: 1, id: 1 },
      { key: "web", hasEntry: true, workspaceId: 2, id: 2 },
      { key: "term", hasEntry: true, workspaceId: 1, id: 3 },
      { key: "popup", hasEntry: false, workspaceId: 1, id: 4 },
      { key: "scratch", hasEntry: true, workspaceId: null, id: 5 }
    ]
    let items = Dock.buildItems(["web", "files"], windows)
    compare(items.map(function(i) { return i.key }), ["web", "files", "term"])
    compare(items[0].windows.length, 1)
    verify(items[1].pinned)
    compare(items[1].windows.length, 0)
    verify(!items[2].pinned)
    compare(items[2].windows.map(function(w) { return w.id }), [1, 3])
  }

  function test_reorder() {
    compare(Dock.orderWithKeyAt(["a", "b", "c"], "a", 2), ["b", "c", "a"])
    compare(Dock.orderWithKeyAt(["a", "b", "c"], "c", -5), ["c", "a", "b"])
    compare(Dock.orderWithKeyAt(["a", "b"], "new", 1), ["a", "new", "b"])
    compare(Dock.dropIndex(1, 130, 64, 5), 3)
    compare(Dock.dropIndex(1, -500, 64, 5), 0)
    compare(Dock.dropIndex(1, 9999, 64, 5), 4)
    compare(Dock.dropIndex(2, 50, 0, 5), 2)
    compare(Dock.slotShift(2, 1, 3, 64), -64)
    compare(Dock.slotShift(3, 1, 3, 64), -64)
    compare(Dock.slotShift(0, 3, 1, 64), 0)
    compare(Dock.slotShift(1, 3, 1, 64), 64)
    compare(Dock.slotShift(3, 3, 1, 64), 0)
    compare(Dock.slotShift(2, -1, 3, 64), 0)
  }

  function test_pickWindow() {
    let list = [{ workspaceId: 2 }, { workspaceId: 1 }, { workspaceId: 1 }]
    compare(Dock.pickWindow(list, 1), 1)
    list[1].focused = true
    compare(Dock.pickWindow(list, 1), 2)
    list[1].focused = false
    list[0].focused = true
    compare(Dock.pickWindow(list, 1), 1)  // wraps to the front workspace's first
    compare(Dock.pickWindow([], 1), -1)
  }

  // Image picker -----------------------------------------------------------------------

  function test_pickerLabels() {
    compare(Picker.labelForPath("/x/1-blue-eye.webp"), "1 Blue Eye")
    compare(Picker.labelForPath("snow_field.v2.jpg"), "Snow Field.V2")
    verify(Picker.isVideo("/a/b.MKV"))
    verify(!Picker.isVideo("/a/mkv.png"))
  }

  function test_parseRows() {
    let rows = Picker.parseRows("/w/a.jpg\t/t/a.png\tMy Label\t1\n/w/a.jpg\n\n/w/clip-one.mp4")
    compare(rows.length, 2)
    compare(rows[0], { value: "/w/a.jpg", thumb: "/t/a.png", label: "My Label", video: false, deletable: true })
    compare(rows[1].thumb, "/w/clip-one.mp4")
    compare(rows[1].label, "Clip One")
    verify(rows[1].video)
    verify(!rows[1].deletable)
  }

  function test_filtering() {
    let items = Picker.parseRows("/w/blue-eye.jpg\n/w/red.jpg\t/t\tSunset")
    verify(Picker.matches(items[1], "SUN"))
    verify(Picker.matches(items[1], "red"))
    verify(!Picker.matches(null, "x"))
    compare(Picker.matchingIndices(items, ""), [0, 1])
    compare(Picker.matchingIndices(items, "eye"), [0])
    compare(Picker.visibleWindow([0, 2, 4, 6, 8], 4, 1),
            [{ imageIndex: 2, relativeIndex: -1 }, { imageIndex: 4, relativeIndex: 0 }, { imageIndex: 6, relativeIndex: 1 }])
    compare(Picker.visibleWindow([0, 2], 9, 5).length, 2)
  }

  ListModel { id: carousel }

  function test_syncWindow() {
    carousel.clear()
    Picker.syncWindow(carousel, Picker.visibleWindow([0, 1, 2, 3, 4], 1, 1))
    compare(carousel.count, 3)
    Picker.syncWindow(carousel, Picker.visibleWindow([0, 1, 2, 3, 4], 2, 1))
    let indices = []
    for (let i = 0; i < carousel.count; i++) indices.push(carousel.get(i).imageIndex + ":" + carousel.get(i).relativeIndex)
    compare(indices, ["1:-1", "2:0", "3:1"])
  }

  function test_scrub() {
    let anchor = Picker.createScrubAnchor(5, 2, 500, 1000)
    compare(anchor.leftPitch, 96)
    compare(anchor.rightPitch, 96)
    compare(Picker.scrubPosition(5, 2, anchor, 500), 2)
    compare(Picker.scrubPosition(5, 2, anchor, 550), 2)  // inside the hysteresis
    compare(Picker.scrubPosition(5, 2, anchor, 596), 3)
    compare(Picker.scrubPosition(5, 2, anchor, 10000), 4)
    compare(Picker.scrubPosition(5, 2, anchor, -10000), 0)
    compare(Picker.scrubPosition(0, 0, anchor, 50), 0)
    let tight = Picker.createScrubAnchor(40, 20, 500, 1000)
    compare(tight.leftPitch, 32)
  }

  // Lock screen fingerprint loop ------------------------------------------------------

  function test_classifyProbe() {
    compare(LockFp.classifyProbe("Fingerprints for user nb on Goodix (press):\n - #0: right-index-finger"), "yes")
    compare(LockFp.classifyProbe("User nb has no fingers enrolled for Goodix."), "no")
    compare(LockFp.classifyProbe("no"), "no")
    compare(LockFp.classifyProbe("No devices available"), "unknown")
    compare(LockFp.classifyProbe(""), "unknown")
  }

  function test_retries() {
    compare(LockFp.retryDelayMs(0), 250)
    compare(LockFp.retryDelayMs(1), 1000)
    compare(LockFp.retryDelayMs(3), 4000)
    compare(LockFp.retryDelayMs(20), 40000)
    compare(LockFp.nextStreak(4, true), 0)
    compare(LockFp.nextStreak(4, false), 5)
    verify(!LockFp.isUnavailable(2))
    verify(LockFp.isUnavailable(3))
    verify(LockFp.spannedSleep(5000, 1000))
    verify(!LockFp.spannedSleep(2500, 1000))
  }

  // Enrollment helper protocol ---------------------------------------------------------

  function test_parseEvent_data() {
    return [
      { tag: "step", line: "step enroll", want: { kind: "step", value: "enroll" } },
      { tag: "unknown step", line: "step reboot", want: null },
      { tag: "scan", line: "scan swipe", want: { kind: "scan", value: "swipe" } },
      { tag: "odd scan", line: "scan wave", want: { kind: "scan", value: "" } },
      { tag: "stage", line: " stage 3 ", want: { kind: "stage", value: 3 } },
      { tag: "stage zero", line: "stage 0", want: null },
      { tag: "too many stages", line: "stages 101", want: null },
      { tag: "retry hint", line: "retry center", want: { kind: "retry", value: "center" } },
      { tag: "odd retry", line: "retry wiggle", want: { kind: "retry", value: "again" } },
      { tag: "fail", line: "fail no-reader", want: { kind: "fail", value: "no-reader" } },
      { tag: "odd fail", line: "fail ../etc", want: null },
      { tag: "finger", line: "finger left-thumb", want: { kind: "finger", value: "left-thumb" } },
      { tag: "odd finger", line: "finger toe", want: null },
      { tag: "bare", line: "enrolled", want: { kind: "enrolled", value: "" } },
      { tag: "bare with a value", line: "done now", want: null },
      { tag: "extra words", line: "step enroll now", want: null },
      { tag: "unknown", line: "rm -rf /", want: null }
    ]
  }
  function test_parseEvent(row) {
    compare(Enroll.parseEvent(row.line), row.want)
  }

  function test_enrollProgress() {
    compare(Enroll.failureKind("duplicate"), "line")
    compare(Enroll.failureKind("weird"), "log")
    compare(Enroll.progress("enroll", 3, 6), 0.5)
    compare(Enroll.progress("enroll", 6, 6), 0.96)
    fuzzyCompare(Enroll.progress("enroll", 2, 0), 1 - 0.85 * 0.85, 1e-9)
    compare(Enroll.progress("verify", 0, 0), 1)
    compare(Enroll.progress("sensor", 5, 6), 0)
    compare(Enroll.suggestFinger([]), "right-index-finger")
    compare(Enroll.suggestFinger(["right-index-finger"]), "left-index-finger")
    compare(Enroll.suggestFinger(Enroll.FINGERS), "")
  }
}
