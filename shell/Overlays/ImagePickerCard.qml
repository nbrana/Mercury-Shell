import QtQuick

// The image picker's carousel card type (Overlays/ImagePicker.qml): the state its reveal and
// neighbour checks read from each card. The card itself is written in place, as the
// carousel Repeater's delegate.
Item {
  property bool isSelected
  property bool previewReady
  property bool previewSettled
}
