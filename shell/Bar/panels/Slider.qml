import QtQuick
import qs.Ui as Ui

// Compatibility wrapper: the panels' labelled 0 to 1 slider with a percentage readout,
// now Ui.Slider (keyboard cursor, notches, wheel). Same API as before: label, value,
// moved(value); everything else from Ui.Slider is available too.
Ui.Slider {
  showValue: true
}
