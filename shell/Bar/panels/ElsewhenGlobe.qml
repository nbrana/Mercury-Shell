pragma ComponentBehavior: Bound

// Spinnable orthographic globe for the Elsewhen panel (port of omarchy's Globe, scoped to
// coastlines, the day/night shading, the sun and one dot per tracked city). Drag to spin
// and tilt. spinTo(lat, lon) turns the globe so that point faces the viewer. Painted on a
// Canvas from ElsewhenWorld.json (flat [lon, lat, ...] rings) and the ElsewhenGlobe.js maths.
import QtQuick
import Quickshell
import Quickshell.Io
import qs.Commons
import qs.Ui as Ui
import "ElsewhenGlobe.js" as Globe

Item {
  id: root

  // Tracked cities: [{ label, latitude, longitude, isLocal }]. The sun: { lat, lon }.
  property var cities: []
  property var sun: null
  // Longitude and latitude at the centre of the disc.
  property real spin: 0
  property real viewLat: 20
  property var rings: []
  readonly property real radius: Math.max(0, Math.min(width, height) / 2 - Ui.UiStyle.space(4))

  readonly property color seaColor: Util.alpha(Theme.accent, 0.12)
  readonly property color landColor: Util.alpha(Theme.foreground, 0.34)
  readonly property color coastColor: Util.alpha(Theme.foreground, 0.55)
  readonly property color nightColor: Util.alpha(Theme.background, 0.58)

  implicitHeight: Ui.UiStyle.space(190)

  FileView {
    path: Quickshell.shellDir + "/Bar/panels/ElsewhenWorld.json"
    printErrors: false
    onLoaded: {
      try {
        let data = JSON.parse(text())
        root.rings = Array.isArray(data) ? data : []
      } catch (e) {
        root.rings = []
      }
    }
  }

  // Turn to a place. Longitude takes the short way round; latitude is kept within the
  // range where the globe still reads well.
  function spinTo(lat, lon) {
    var targetSpin = root.spin + Globe.shortestTurn(root.spin, Number(lon) || 0)
    var targetLat = Math.max(-75, Math.min(75, Number(lat) || 0))
    turnSpin.to = targetSpin
    turnLat.to = targetLat
    turnAnim.restart()
  }

  ParallelAnimation {
    id: turnAnim
    NumberAnimation { id: turnSpin; target: root; property: "spin"; duration: Ui.UiStyle.duration(420); easing.type: Easing.OutCubic }
    NumberAnimation { id: turnLat; target: root; property: "viewLat"; duration: Ui.UiStyle.duration(420); easing.type: Easing.OutCubic }
  }

  function normalise(deg) {
    return ((deg + 540) % 360) - 180
  }

  onSpinChanged: canvas.requestPaint()
  onViewLatChanged: canvas.requestPaint()
  onCitiesChanged: canvas.requestPaint()
  onSunChanged: canvas.requestPaint()
  onRingsChanged: canvas.requestPaint()
  onWidthChanged: canvas.requestPaint()
  onHeightChanged: canvas.requestPaint()

  Canvas {
    id: canvas
    anchors.fill: parent
    renderStrategy: Canvas.Cooperative

    onPaint: {
      var ctx = getContext("2d")
      ctx.reset()
      var r = root.radius
      if (r < 4) return
      var cx = width / 2
      var cy = height / 2
      var spin = root.spin
      var lat = root.viewLat

      ctx.save()
      ctx.translate(cx, cy)

      // Sea: the whole disc.
      ctx.beginPath()
      ctx.arc(0, 0, r, 0, 2 * Math.PI)
      ctx.fillStyle = root.seaColor
      ctx.fill()

      // Land: each ring clipped to the visible hemisphere.
      ctx.strokeStyle = root.coastColor
      ctx.lineWidth = 0.8
      for (let i = 0; i < root.rings.length; i++) {
        let pts = Globe.clipRingToDisc(root.rings[i], spin, lat, r)
        if (pts.length < 3) continue
        ctx.beginPath()
        ctx.moveTo(pts[0].x, pts[0].y)
        for (let k = 1; k < pts.length; k++) ctx.lineTo(pts[k].x, pts[k].y)
        ctx.closePath()
        ctx.fillStyle = root.landColor
        ctx.fill()
        ctx.stroke()
      }

      // Night: sample the disc on a grid and shade the cells that have no sun.
      if (root.sun) {
        let step = 4
        ctx.fillStyle = root.nightColor
        for (let y = -r; y < r; y += step) {
          for (let x = -r; x < r; x += step) {
            let px = x + step / 2
            let py = y + step / 2
            if (px * px + py * py > r * r) continue
            let ll = Globe.unproject(px, py, spin, lat, r)
            if (!ll) continue
            if (!Globe.isDaylight(ll.lat, ll.lon, root.sun)) ctx.fillRect(x, y, step, step)
          }
        }
      }

      // Rim.
      ctx.beginPath()
      ctx.arc(0, 0, r, 0, 2 * Math.PI)
      ctx.strokeStyle = Util.alpha(Theme.foreground, 0.25)
      ctx.lineWidth = 1
      ctx.stroke()

      // The sun, when it faces the viewer.
      if (root.sun) {
        let s = Globe.project(root.sun.lat, root.sun.lon, spin, lat, r)
        if (s.visible) {
          ctx.beginPath()
          ctx.arc(s.x, s.y, Ui.UiStyle.space(4), 0, 2 * Math.PI)
          ctx.fillStyle = Theme.warning
          ctx.fill()
        }
      }

      // One dot per tracked city, the local one drawn larger.
      ctx.font = Ui.UiStyle.fontSmall + "px " + Theme.fontFamily
      ctx.textBaseline = "middle"
      for (let c = 0; c < root.cities.length; c++) {
        let city = root.cities[c]
        let p = Globe.project(city.latitude, city.longitude, spin, lat, r)
        if (!p.visible) continue
        let dot = city.isLocal ? Ui.UiStyle.space(4) : Ui.UiStyle.space(3)
        ctx.beginPath()
        ctx.arc(p.x, p.y, dot, 0, 2 * Math.PI)
        ctx.fillStyle = city.isLocal ? Theme.success : Theme.accent
        ctx.fill()
        ctx.fillStyle = Theme.foreground
        ctx.fillText(city.label, p.x + dot + 4, p.y)
      }

      ctx.restore()
    }
  }

  // Drag to spin (horizontal) and tilt (vertical). Degrees per pixel follow the radius, so
  // a point under the pointer stays under it.
  MouseArea {
    anchors.fill: parent
    property real lastX: 0
    property real lastY: 0
    cursorShape: pressed ? Qt.ClosedHandCursor : Qt.OpenHandCursor
    onPressed: (mouse) => {
      turnAnim.stop()
      lastX = mouse.x
      lastY = mouse.y
    }
    onPositionChanged: (mouse) => {
      if (!pressed || root.radius <= 0) return
      var perPx = 180 / (Math.PI * root.radius)
      root.spin = root.normalise(root.spin - (mouse.x - lastX) * perPx)
      root.viewLat = Math.max(-75, Math.min(75, root.viewLat + (mouse.y - lastY) * perPx))
      lastX = mouse.x
      lastY = mouse.y
    }
  }
}
