import QtQuick
import qs.Commons
import qs.Commons as Commons

// Crisp vector rendering of git-repo-tracker's three-node branch mark
// (matching internal/assets/icon.svg) with an optional top-right status dot.
Canvas {
  id: canvas

  property real iconSize: 24
  property color strokeColor: Commons.Color.foreground
  property color badgeColor: "transparent"
  property bool showBadge: false
  property bool dimmed: false

  width: iconSize
  height: iconSize
  implicitWidth: iconSize
  implicitHeight: iconSize
  antialiasing: true
  renderStrategy: Canvas.Cooperative

  onWidthChanged: requestPaint()
  onHeightChanged: requestPaint()
  onStrokeColorChanged: requestPaint()
  onBadgeColorChanged: requestPaint()
  onShowBadgeChanged: requestPaint()
  onDimmedChanged: requestPaint()
  Component.onCompleted: requestPaint()

  onPaint: {
    var ctx = getContext("2d")
    ctx.reset()

    var w = width
    var h = height
    if (w <= 0 || h <= 0) return

    var sx = w / 24.0
    var sy = h / 24.0
    var s = Math.min(sx, sy)

    ctx.globalAlpha = dimmed ? 0.55 : 1.0
    ctx.strokeStyle = strokeColor
    ctx.fillStyle = strokeColor
    ctx.lineWidth = Math.max(1.5, 2.3 * s)
    ctx.lineCap = "round"
    ctx.lineJoin = "round"

    // Left vertical trunk connecting top and bottom commit nodes.
    ctx.beginPath()
    ctx.moveTo(6.5 * sx, 6.2 * sy)
    ctx.lineTo(6.5 * sx, 17.8 * sy)
    ctx.stroke()

    // Smooth fork off the trunk to the right branch node (matches icon.svg).
    ctx.beginPath()
    ctx.moveTo(6.5 * sx, 10.6 * sy)
    ctx.quadraticCurveTo(6.5 * sx, 15.2 * sy, 12.0 * sx, 15.2 * sy)
    ctx.lineTo(15.2 * sx, 15.2 * sy)
    ctx.stroke()

    // Three commit nodes.
    var r = Math.max(1.7, 2.65 * s)
    var nodes = [
      [6.5 * sx, 5.5 * sy],
      [6.5 * sx, 18.5 * sy],
      [16.8 * sx, 15.2 * sy]
    ]
    for (var i = 0; i < nodes.length; i++) {
      ctx.beginPath()
      ctx.arc(nodes[i][0], nodes[i][1], r, 0, Math.PI * 2)
      ctx.fill()
    }

    // Compact status indicator dot in the clear top-right corner.
    if (showBadge) {
      var br = Math.max(1.7, 2.3 * s)
      ctx.globalAlpha = 1.0
      ctx.fillStyle = badgeColor
      ctx.beginPath()
      ctx.arc(18.8 * sx, 5.2 * sy, br, 0, Math.PI * 2)
      ctx.fill()
    }
  }
}
