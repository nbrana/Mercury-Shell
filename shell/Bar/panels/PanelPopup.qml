import QtQuick
import qs.Ui as Ui

// Compatibility wrapper: every status panel's popup, now the keyboard-focusable
// layer-shell Ui.Panel. Same API as before: bar, anchorItem, panelId, title, default
// content (a Column, spacing 6), `implicitWidth` sets the card width (340 default),
// open while bar.activePanel equals panelId; `visible` follows that. See Ui/Panel.qml.
Ui.Panel {
  implicitWidth: 340
  panelWidth: implicitWidth
}
