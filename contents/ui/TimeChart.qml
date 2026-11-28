// SPDX-License-Identifier: GPL-2.0-or-later
pragma ComponentBehavior: Bound
import QtQuick
import org.kde.kirigami as Kirigami
import org.kde.plasma.components as PC3

// A line chart over the last `spanSec` seconds: y labels in a left gutter,
// hairline grid, a dashed threshold labelled at the right, lines that break
// at null (no reading), and a crosshair with a tip box on hover.
// The Canvas repaints only while `live` (callers bind it to
// `root.expanded && visible`); `paintCount` lets tests check that.
Item {
    id: chart
    property var series: []             // [{ points: [[t, v or null]], color, area }]
    property real spanSec: 600
    property real now: 0                // seconds; 0 = the newest point
    property real yMax: 100
    property var threshold: null        // { value, label } or null
    property string unit: "W"
    property bool live: false
    property var tooltipFor: null       // function(t) -> string
    readonly property int paintCount: canvas.paints

    implicitWidth: Kirigami.Units.gridUnit * 20
    implicitHeight: 84
    Accessible.role: Accessible.Chart

    readonly property real captionSize: Kirigami.Theme.defaultFont.pointSize * 0.9
    readonly property color ink: Kirigami.Theme.textColor
    readonly property color muted: Kirigami.Theme.disabledTextColor

    // Plot area: x0..width, y0..y1.
    readonly property real x0: Math.ceil(gutterProbe.advanceWidth) + 6
    readonly property real y0: 8
    readonly property real y1: height - Math.ceil(gutterProbe.height) - 2
    readonly property real t1: {
        if (now > 0) return now
        let t = 0
        for (const s of series || []) {
            const p = s && s.points
            if (p && p.length && typeof p[p.length - 1][0] === "number") t = Math.max(t, p[p.length - 1][0])
        }
        return t
    }
    readonly property real t0: t1 - spanSec
    readonly property bool thresholdShown: !!threshold && typeof threshold.value === "number"
                                           && threshold.value >= 0 && threshold.value <= yMax

    function xOf(t) { return x0 + (t - t0) / Math.max(1, spanSec) * (width - x0) }
    function yOf(v) { return y1 - Math.max(0, Math.min(1, v / Math.max(1e-9, yMax))) * (y1 - y0) }

    // Pixel runs of one line: a null (or a non-number) ends a run.
    function runs(points) {
        const out = []
        let cur = null
        for (const p of points || []) {
            if (!p || typeof p[0] !== "number" || typeof p[1] !== "number" || !isFinite(p[1])) {
                cur = null
                continue
            }
            if (!cur) { cur = []; out.push(cur) }
            cur.push([xOf(p[0]), yOf(p[1])])
        }
        return out
    }

    function repaint() { if (live) canvas.requestPaint() }
    onLiveChanged: repaint()
    onSeriesChanged: repaint()
    onT1Changed: repaint()
    onSpanSecChanged: repaint()
    onYMaxChanged: repaint()
    onThresholdChanged: repaint()
    onInkChanged: repaint()
    onX0Changed: repaint()

    TextMetrics {
        id: gutterProbe
        font.pointSize: chart.captionSize
        text: "000"
    }

    Canvas {
        id: canvas
        property int paints: 0
        anchors.fill: parent
        renderStrategy: Canvas.Cooperative
        onAvailableChanged: chart.repaint()
        onPaint: {
            paints++
            const ctx = getContext("2d")
            ctx.reset()
            // Resizes repaint on their own; nothing is drawn while hidden.
            if (!chart.live) return
            const X0 = chart.x0, X1 = chart.width
            const line = function(xa, ya, xb, yb) {
                ctx.beginPath(); ctx.moveTo(xa, ya); ctx.lineTo(xb, yb); ctx.stroke()
            }

            ctx.lineWidth = 1
            ctx.strokeStyle = Qt.alpha(chart.ink, 0.10)
            for (const f of [0, 0.5, 1]) {
                const y = Math.round(chart.yOf(f * chart.yMax)) + 0.5
                line(X0, y, X1, y)
            }

            if (chart.thresholdShown) {
                const y = Math.round(chart.yOf(chart.threshold.value)) + 0.5
                ctx.save()
                ctx.setLineDash([4, 4])
                ctx.lineWidth = 1.25
                ctx.strokeStyle = chart.muted
                line(X0, y, X1, y)
                ctx.restore()
            }

            ctx.save()
            ctx.beginPath()
            ctx.rect(X0, 0, X1 - X0, chart.height)
            ctx.clip()
            const base = chart.yOf(0)
            for (const s of chart.series || []) {
                if (!s) continue
                const rs = chart.runs(s.points)
                if (s.area) {
                    ctx.fillStyle = Qt.alpha(s.color, 0.10)
                    for (const r of rs) {
                        if (r.length < 2) continue
                        ctx.beginPath()
                        ctx.moveTo(r[0][0], r[0][1])
                        for (let i = 1; i < r.length; i++) ctx.lineTo(r[i][0], r[i][1])
                        ctx.lineTo(r[r.length - 1][0], base)
                        ctx.lineTo(r[0][0], base)
                        ctx.closePath()
                        ctx.fill()
                    }
                }
                ctx.strokeStyle = s.color
                ctx.fillStyle = s.color
                ctx.lineWidth = 2
                ctx.lineJoin = "round"
                ctx.lineCap = "round"
                for (const r of rs) {
                    ctx.beginPath()
                    if (r.length === 1) {
                        // A lone reading between gaps: a dot, not nothing.
                        ctx.arc(r[0][0], r[0][1], 1.5, 0, 2 * Math.PI)
                        ctx.fill()
                        continue
                    }
                    ctx.moveTo(r[0][0], r[0][1])
                    for (let i = 1; i < r.length; i++) ctx.lineTo(r[i][0], r[i][1])
                    ctx.stroke()
                }
            }
            ctx.restore()
        }
    }

    component Caption: PC3.Label {
        textFormat: Text.PlainText
        font.pointSize: chart.captionSize
        color: chart.muted
    }

    Repeater {
        model: [0, 0.5, 1]
        delegate: Caption {
            required property real modelData
            x: 0
            width: chart.x0 - 6
            horizontalAlignment: Text.AlignRight
            y: Math.round(chart.yOf(modelData * chart.yMax) - height / 2)
            text: String(Math.round(modelData * chart.yMax))
        }
    }
    Caption {
        x: chart.x0 + 4
        y: Math.round(chart.yOf(chart.yMax) - height / 2)
        text: chart.unit
    }
    Caption {
        visible: chart.thresholdShown && text !== ""
        x: chart.width - width
        y: chart.thresholdShown ? Math.max(0, Math.round(chart.yOf(chart.threshold.value) - height - 1)) : 0
        text: chart.threshold && chart.threshold.label ? String(chart.threshold.label) : ""
    }
    Caption {
        x: chart.x0
        y: chart.y1 + 2
        text: Math.round(chart.spanSec / 60) + " min ago"
    }
    Caption {
        x: chart.width - width
        y: chart.y1 + 2
        text: "now"
    }

    // Hover: a crosshair and the caller's tip text in a box, no repaint.
    // Over the plot, not over the time labels under it. The tip is part of
    // the scene, so a scroll view clips it like the rest.
    HoverHandler { id: hover }
    readonly property real hoverX: hover.hovered ? hover.point.position.x : -1
    readonly property real hoverY: hover.hovered ? hover.point.position.y : -1
    readonly property bool hovering: hover.hovered && hoverX >= x0 && hoverX <= width
                                     && hoverY >= y0 && hoverY <= y1
    readonly property real hoverT: hovering ? t0 + (hoverX - x0) / Math.max(1, width - x0) * spanSec : -1
    Rectangle {
        visible: chart.hovering
        x: Math.round(chart.hoverX)
        y: chart.y0
        width: 1
        height: chart.y1 - chart.y0
        color: Qt.alpha(chart.ink, 0.5)
    }
    Rectangle {
        id: tipBox
        objectName: "tipBox"
        z: 2
        readonly property real pad: Kirigami.Units.smallSpacing
        // Right of the cursor; left of it where it would cross the edge.
        readonly property real want: chart.hoverX + 10 + width > chart.width ? chart.hoverX - 10 - width
                                                                              : chart.hoverX + 10
        visible: chart.hovering && tipText.text !== ""
        x: Math.round(Math.max(chart.x0, Math.min(chart.width - width, want)))
        y: chart.y0 + 4
        width: tipText.implicitWidth + 2 * pad
        height: tipText.implicitHeight + 2 * pad
        radius: Kirigami.Units.cornerRadius
        color: Kirigami.Theme.backgroundColor
        border.width: 1
        border.color: Qt.alpha(chart.ink, 0.2)
        Caption {
            id: tipText
            objectName: "tip"
            x: tipBox.pad
            y: tipBox.pad
            color: chart.ink
            font.features: ({ "tnum": 1 })
            text: chart.hovering && typeof chart.tooltipFor === "function"
                  ? String(chart.tooltipFor(chart.hoverT) || "") : ""
        }
    }
}
