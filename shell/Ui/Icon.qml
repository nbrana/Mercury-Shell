import QtQuick
import qs.Commons

// A Nerd Font glyph. Set `glyph` to the character, e.g. "\uf028".
Text {
  property string glyph: ""
  text: glyph
  color: Theme.foreground
  font.family: Theme.iconFamily
  font.pixelSize: Theme.fontSize
}
