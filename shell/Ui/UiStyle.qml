pragma Singleton

import QtQuick
import Quickshell
import qs.Commons

// Derived metrics and state fills for the Ui kit, all computed from Theme so a theme
// change restyles every control. Controls read these instead of hard-coding sizes.
//   sizes:  scale, space(px), controlHeight, rowHeight, popupRowHeight, panelWidth,
//           panelPadding, panelGap, panelMargin, gapSm, gapMd, gapLg, iconSize,
//           fontSmall, fontBody, fontTitle, fontDisplay, borderWidth
//   fills:  hoverFill, pressedFill, selectedFill, focusFill, normalFill, scrim
//   lines:  normalBorder, hoverBorder, focusBorder, separator
//   motion: duration(ms) (Config "ui.reduceMotion" true turns animations off)
Singleton {
  id: root

  // 1 at the stock 13px font; everything below scales with the theme's font size.
  readonly property real scale: Theme.fontSize / 13
  function space(px) {
    return Math.max(1, Math.round(px * root.scale))
  }

  readonly property int gapSm: space(4)
  readonly property int gapMd: space(8)
  readonly property int gapLg: space(12)
  readonly property int controlHeight: space(30)
  readonly property int rowHeight: space(30)
  readonly property int popupRowHeight: space(28)
  readonly property int panelWidth: space(340)
  readonly property int panelPadding: space(12)
  readonly property int panelGap: space(6)
  readonly property int panelMargin: space(8)
  readonly property int borderWidth: 1

  readonly property int fontSmall: Theme.fontSize - 2
  readonly property int fontBody: Theme.fontSize
  readonly property int fontTitle: Theme.fontSize + 2
  readonly property int fontDisplay: Math.round(Theme.fontSize * 2.2)
  readonly property int iconSize: Theme.fontSize + 2

  readonly property color hoverFill: Theme.surface
  readonly property color pressedFill: Theme.overlay
  readonly property color selectedFill: Util.alpha(Theme.accent, 0.18)
  readonly property color focusFill: Util.alpha(Theme.accent, 0.12)
  readonly property color normalFill: Util.alpha(Theme.foreground, 0.04)
  readonly property color scrim: Util.alpha(Theme.background, 0.7)

  readonly property color normalBorder: Theme.overlay
  readonly property color hoverBorder: Util.alpha(Theme.foreground, 0.25)
  readonly property color focusBorder: Theme.accent
  readonly property color separator: Util.alpha(Theme.foreground, 0.12)

  readonly property bool reduceMotion: Config.get("ui.reduceMotion", false) === true
  function duration(ms) {
    return root.reduceMotion ? 0 : ms
  }
}
