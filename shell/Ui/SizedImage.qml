import QtQuick
import QtQuick.Window

// An image fitted inside this item (or, with `crop`, covering it), keeping its aspect
// ratio and decoded at about the size it is drawn in physical pixels rather than at the
// file's own size: a 2560x1440 screenshot shown as a 40px thumbnail would otherwise
// hold a full-size bitmap. SVGs keep Qt's own scaling. Nothing is decoded until the
// item has a size.
// API: url, crop, horizontalAlignment / verticalAlignment (Image.Align*), asynchronous
//   (true), cache (true), smooth, status (read-only Image.Status).
Item {
  id: root

  property url url: ""
  property bool crop: false
  property int horizontalAlignment: Image.AlignHCenter
  property int verticalAlignment: Image.AlignVCenter
  property bool asynchronous: true
  property bool cache: true
  readonly property alias status: image.status
  readonly property bool sized: root.width > 0 && root.height > 0
  readonly property bool scalable: /(\.svgz?|\.svg(\+|%2B)xml)([?#].*)?$|^data:image\/svg/i.test(String(root.url))
  readonly property real reach: root.crop ? 2 : 1
  // A strip so thin that fitting it rounds its short side to nothing decodes empty; it
  // is decoded again covering one pixel instead. Remembered per URL.
  property string thinUrl: ""
  readonly property bool thinDecode: root.thinUrl !== "" && root.thinUrl === String(root.url)
  property string failedUrl: ""
  property string recheckedUrl: ""

  onUrlChanged: {
    root.failedUrl = ""
    root.recheckedUrl = ""
  }

  clip: root.crop

  Image {
    id: image

    readonly property real placedScale: implicitWidth > 0 && implicitHeight > 0
      ? (root.crop ? Math.max(root.width / implicitWidth, root.height / implicitHeight)
                   : Math.min(root.width / implicitWidth, root.height / implicitHeight))
      : 0
    readonly property bool bounded: root.sized && !root.scalable && !root.thinDecode
    readonly property real boundWidth: Math.ceil(root.width * root.reach * Screen.devicePixelRatio)
    readonly property real boundHeight: Math.ceil(root.height * root.reach * Screen.devicePixelRatio)

    width: root.scalable ? root.width : implicitWidth * placedScale
    height: root.scalable ? root.height : implicitHeight * placedScale
    x: root.scalable || root.horizontalAlignment === Image.AlignLeft ? 0
      : root.horizontalAlignment === Image.AlignRight ? root.width - width
      : (root.width - width) / 2
    y: root.scalable || root.verticalAlignment === Image.AlignTop ? 0
      : root.verticalAlignment === Image.AlignBottom ? root.height - height
      : (root.height - height) / 2

    source: root.sized ? root.url : ""
    sourceSize.width: bounded ? boundWidth : (root.thinDecode ? 1 : 0)
    sourceSize.height: bounded ? boundHeight : (root.thinDecode ? 1 : 0)
    fillMode: root.scalable || root.thinDecode
      ? (root.crop || root.thinDecode ? Image.PreserveAspectCrop : Image.PreserveAspectFit)
      : Image.Stretch
    horizontalAlignment: root.horizontalAlignment
    verticalAlignment: root.verticalAlignment
    asynchronous: root.asynchronous
    cache: root.cache
    smooth: root.smooth

    onStatusChanged: {
      var loaded = String(source)
      if (root.thinDecode) {
        if (status === Image.Error) {
          root.thinUrl = ""
        } else if (status === Image.Ready && root.recheckedUrl !== loaded) {
          let across = Math.min(boundWidth / implicitWidth, boundHeight / implicitHeight) * Math.min(implicitWidth, implicitHeight)
          if (across >= 1) {
            root.recheckedUrl = loaded
            root.thinUrl = ""
          }
        }
        return
      }
      if (!bounded) return
      if (status === Image.Ready && (implicitWidth === 0 || implicitHeight === 0)) {
        root.thinUrl = loaded
      } else if (status === Image.Error && root.failedUrl !== loaded) {
        root.failedUrl = loaded
        root.thinUrl = loaded
      }
    }
  }
}
