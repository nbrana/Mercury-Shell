// Pure helpers for the lock screen's fingerprint loop (Overlays/Lock.qml), ported from
// omarchy/shell/plugins/lock/FingerprintModel.js. No Quickshell, so plain qml can test it.
//   classifyProbe(text)            "yes" | "no" | "unknown" from `fprintd-list <user>`
//   retryDelayMs(streak)           250 ms after a normal miss, then 1 s, 2 s, ... 40 s
//   nextStreak(streak, usable)     0 after an attempt that reached the reader, else +1
//   isUnavailable(streak)          three misses in a row: the reader is unreachable
//   spannedSleep(elapsed, expected) a timer tick that came far too late (a suspend)

var MATCH_RETRY_MS = 250
var FAST_ERROR_MS = 2000
var ERROR_RETRY_BASE_MS = 1000
var ERROR_RETRY_CAP_MS = 40000
var UNAVAILABLE_AFTER = 3
// Abort an attempt that never prompts before fprintd's D-Bus claim times out.
var REACH_TIMEOUT_MS = 20000
var SLEEP_GAP_MS = 2000

function classifyProbe(text) {
  var s = String(text || "").trim()
  if (/^[ \t]*-[ \t]*#[0-9]+:/m.test(s)) return "yes"
  if (s === "no") return "no"
  if (/has no fingers enrolled/i.test(s)) return "no"
  return "unknown"
}

function retryDelayMs(streak) {
  if (streak <= 0) return MATCH_RETRY_MS
  return Math.min(ERROR_RETRY_BASE_MS * Math.pow(2, streak - 1), ERROR_RETRY_CAP_MS)
}

function nextStreak(streak, usableAttempt) {
  return usableAttempt ? 0 : streak + 1
}

function isUnavailable(streak) {
  return streak >= UNAVAILABLE_AFTER
}

function spannedSleep(elapsedMs, expectedMs) {
  return elapsedMs > expectedMs + SLEEP_GAP_MS
}
