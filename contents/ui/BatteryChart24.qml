// SPDX-License-Identifier: GPL-2.0-or-later
pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Layouts
import org.kde.kirigami as Kirigami
import org.kde.plasma.components as PC3
import "modes.js" as Modes

// The battery over the last day: the charge as one neutral line on a 160 px
// plot (y from chartYMin to 100), the care band, each sleep a wash the line
// crosses dashed (nothing was read), dots at unplug, plug-in, mode change on
// battery and charge stop, the lowest point labelled, a now dot. Under it a
// strip of what the battery was doing and a legend. Hover: a crosshair and a
// tooltip. The Canvas repaints only while `live`; `paintCount` lets tests
// check that.
ColumnLayout {
    id: chart
    objectName: "batteryChart24"
    property var points: []             // history rows inside the window
    property real now: 0
    property real hours: 24
    property var stop: null             // the care stop shown; null = care off
    property bool live: false
    property var pal: ({})
    readonly property int paintCount: canvas.paints

    readonly property real t1: now
    readonly property real t0: now - hours * 3600
    readonly property var spans: Modes.batterySpans(points, now)
    readonly property var line: Modes.spanLine(spans, t0, t1)
    readonly property var blocks: Modes.stateBlocks(spans, t0, t1)
    readonly property var events: Modes.chartEvents(points, now)
    readonly property real yMin: Modes.chartYMin(points)
    readonly property bool hasBand: typeof stop === "number" && isFinite(stop)
    // The lowest point is worth a label only where the line goes down.
    readonly property var low: {
        let top = -Infinity
        for (const r of points || []) if (r && typeof r[1] === "number") top = Math.max(top, r[1])
        const e = events.filter(function(x) { return x.kind === "low" })[0]
        return e && e.cap < top ? e : null
    }
    // The hairlines, each labelled: every 20 % from the top, and the lower
    // edge when it is off that step.
    readonly property var gridValues: {
        const out = []
        for (let v = 100; v >= yMin; v -= 20) out.push(v)
        if (out.indexOf(yMin) < 0) out.push(yMin)
        return out
    }

    readonly property real captionSize: Kirigami.Theme.defaultFont.pointSize * 0.9
    readonly property color ink: Kirigami.Theme.textColor
    readonly property color muted: Kirigami.Theme.disabledTextColor
    readonly property color surface: Kirigami.Theme.backgroundColor
    readonly property color accent: Kirigami.Theme.highlightColor

    function stateColor(s) {
        if (s === "asleep") return Qt.alpha(ink, 0.09)
        return (pal || {})[s] || Qt.alpha(ink, 0.3)
    }
    function tipAt(t) {
        const slack = 8 / Math.max(1, plot.x1 - plot.x0) * (t1 - t0)
        return Modes.batteryTip(spans, events, t, slack)
    }

    function repaint() { if (live) canvas.requestPaint() }
    onLiveChanged: repaint()
    onLineChanged: repaint()
    onEventsChanged: repaint()
    onStopChanged: repaint()
    onYMinChanged: repaint()
    onInkChanged: repaint()
    onSurfaceChanged: repaint()
    onAccentChanged: repaint()

    spacing: Kirigami.Units.smallSpacing
    Layout.fillWidth: true
    Accessible.role: Accessible.Chart
    Accessible.name: "Battery charge over the last 24 hours"

    component Caption: PC3.Label {
        textFormat: Text.PlainText
        font.pointSize: chart.captionSize
        color: chart.muted
    }

    Item {
        id: plot
        objectName: "batteryPlot"
        Layout.fillWidth: true
        // A gutter for the y labels on the left, room for the band labels on
        // the right, both measured with the labels' own font.
        readonly property real gap: Kirigami.Units.smallSpacing
        readonly property real lineH: Math.ceil(gutterProbe.implicitHeight)
        readonly property real x0: Math.ceil(gutterProbe.implicitWidth) + gap
        readonly property real x1: width - Math.ceil(bandProbe.implicitWidth) - gap
        readonly property real y0: Math.ceil(lineH / 2) + 1
        readonly property real plotH: 160
        readonly property real y1: y0 + plotH
        readonly property real stripY: y1 + 8
        readonly property real stripH: 14
        readonly property real axisY: stripY + stripH + 2
        implicitHeight: axisY + lineH

        function xOf(t) { return x0 + (t - chart.t0) / Math.max(1, chart.t1 - chart.t0) * (x1 - x0) }
        function yOf(v) {
            const c = Math.max(chart.yMin, Math.min(100, v))
            return y0 + (100 - c) / Math.max(1, 100 - chart.yMin) * plotH
        }
        // Sleeps closer than 2 px are one wash, or a wake loop's short sleeps
        // would stack into a bar.
        readonly property var washes: {
            const out = []
            for (const b of chart.blocks) {
                if (b.state !== "asleep") continue
                const xa = xOf(b.a), xb = xOf(b.b), last = out[out.length - 1]
                if (last && xa - last.xb <= 2) { last.xb = xb; last.b = b.b }
                else out.push({ xa: xa, xb: xb, a: b.a, b: b.b })
            }
            return out
        }
        onWashesChanged: chart.repaint()

        Caption { id: gutterProbe; visible: false; text: "100"; font.features: ({ "tnum": 1 }) }
        Caption { id: bandProbe; visible: false; text: "75–80"; font.features: ({ "tnum": 1 }) }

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
                const P = plot
                const hair = function(y) {
                    const yy = Math.round(y) + 0.5
                    ctx.beginPath(); ctx.moveTo(P.x0, yy); ctx.lineTo(P.x1, yy); ctx.stroke()
                }
                ctx.lineWidth = 1
                ctx.strokeStyle = Qt.alpha(chart.ink, 0.10)
                for (const v of chart.gridValues) hair(P.yOf(v))

                if (chart.hasBand) {
                    const ya = Math.round(P.yOf(chart.stop)), yb = Math.round(P.yOf(chart.stop - 5))
                    ctx.fillStyle = Qt.alpha(chart.accent, 0.16)
                    ctx.fillRect(P.x0, ya, P.x1 - P.x0, Math.max(2, yb - ya))
                }

                ctx.fillStyle = Qt.alpha(chart.ink, 0.05)
                for (const w of P.washes) {
                    const xa = Math.round(w.xa)
                    ctx.fillRect(xa, P.y0, Math.max(1, Math.round(w.xb) - xa), P.plotH)
                }

                // The charge: solid where it was read, dashed across sleeps.
                ctx.lineJoin = "round"
                ctx.lineCap = "round"
                ctx.lineWidth = 2
                for (const dashed of [false, true]) {
                    ctx.strokeStyle = Qt.alpha(chart.ink, dashed ? 0.45 : 0.7)
                    ctx.setLineDash(dashed ? [2, 5] : [])
                    ctx.beginPath()
                    let end = null
                    for (const s of chart.line) {
                        if (s.asleep !== dashed) { end = null; continue }
                        const xa = P.xOf(s.a), ya = P.yOf(s.capA)
                        if (!end || end[0] !== s.a || end[1] !== s.capA) ctx.moveTo(xa, ya)
                        else ctx.lineTo(xa, ya)
                        ctx.lineTo(P.xOf(s.b), P.yOf(s.capB))
                        end = [s.b, s.capB]
                    }
                    ctx.stroke()
                }
                ctx.setLineDash([])

                const dot = function(t, cap) {
                    const x = P.xOf(t), y = P.yOf(cap)
                    ctx.beginPath(); ctx.arc(x, y, 5.5, 0, 2 * Math.PI)
                    ctx.fillStyle = chart.surface; ctx.fill()
                    ctx.beginPath(); ctx.arc(x, y, 3.5, 0, 2 * Math.PI)
                    ctx.fillStyle = Qt.alpha(chart.ink, 0.9); ctx.fill()
                }
                for (const e of chart.events)
                    if (e.kind !== "low" && e.t >= chart.t0) dot(e.t, e.cap)
                if (chart.low && chart.low.t >= chart.t0) dot(chart.low.t, chart.low.cap)
            }
        }

        // ── Labels over the plot ─────────────────────────────────────────────
        Repeater {
            model: chart.gridValues
            delegate: Caption {
                required property int modelData
                objectName: "yLabel"
                x: plot.x0 - plot.gap - implicitWidth
                y: Math.round(plot.yOf(modelData) - height / 2)
                text: String(modelData)
                font.features: ({ "tnum": 1 })
            }
        }
        Caption {
            objectName: "unitLabel"
            x: plot.x0 + 4
            y: Math.round(plot.yOf(100)) + 1
            text: "%"
        }
        Caption {
            id: stopLabel
            objectName: "stopLabel"
            visible: chart.hasBand
            x: plot.x1 + plot.gap
            y: chart.hasBand ? Math.round(plot.yOf(chart.stop) - height / 2 - 2) : 0
            text: "stop"
        }
        Caption {
            objectName: "bandLabel"
            visible: chart.hasBand
            x: plot.x1 + plot.gap
            y: chart.hasBand ? Math.max(Math.round(plot.yOf(chart.stop - 5) - height / 2 + 3),
                                        stopLabel.y + stopLabel.height - 4) : 0
            text: chart.hasBand ? (chart.stop - 5) + "–" + chart.stop : ""
            font.features: ({ "tnum": 1 })
        }
        Repeater {
            model: plot.washes
            delegate: Caption {
                required property var modelData
                objectName: "asleepLabel"
                readonly property real room: modelData.xb - modelData.xa
                visible: room >= implicitWidth + 8
                x: Math.round((modelData.xa + modelData.xb - implicitWidth) / 2)
                y: Math.round(plot.yOf(chart.yMin + (100 - chart.yMin) * 0.35) - implicitHeight / 2)
                horizontalAlignment: Text.AlignHCenter
                text: "asleep\n" + Modes.spanText(modelData.b - modelData.a)
            }
        }
        PC3.Label {
            objectName: "lowLabel"
            visible: chart.low !== null
            x: chart.low ? Math.max(plot.x0, Math.min(plot.x1 - width, Math.round(plot.xOf(chart.low.t) - width / 2))) : 0
            y: chart.low ? Math.round(plot.yOf(chart.low.cap)) + 7 : 0
            text: chart.low ? chart.low.label : ""
            textFormat: Text.PlainText
            font.weight: Font.DemiBold
            font.features: ({ "tnum": 1 })
        }

        // ── The state strip ──────────────────────────────────────────────────
        Repeater {
            model: chart.blocks
            delegate: Rectangle {
                id: block
                required property var modelData
                objectName: "stripBlock"
                readonly property string label: modelData.state === "held" ? "held"
                                              : modelData.state === "asleep" ? "asleep" : ""
                x: Math.round(plot.xOf(modelData.a)) + 1
                y: plot.stripY
                width: Math.max(1, Math.round(plot.xOf(modelData.b)) - 1 - x)
                height: plot.stripH
                radius: Math.min(3, width / 2)
                color: chart.stateColor(modelData.state)
                Caption {
                    anchors.centerIn: parent
                    visible: block.label !== "" && block.width >= implicitWidth + 10
                    text: block.label
                    color: chart.ink
                }
            }
        }

        // ── Hours under the strip ────────────────────────────────────────────
        Repeater {
            model: {
                const out = []
                const d = new Date(chart.t0 * 1000)
                d.setMinutes(0, 0, 0)
                for (let t = d.getTime() / 1000; t <= chart.t1; t += 3600) {
                    const h = new Date(t * 1000).getHours()
                    if (t > chart.t0 && h % 6 === 0) out.push(t)
                }
                return out
            }
            delegate: Caption {
                required property real modelData
                x: Math.max(0, Math.min(plot.width - implicitWidth, Math.round(plot.xOf(modelData) - implicitWidth / 2)))
                y: plot.axisY
                text: Modes.clockText(modelData)
                font.features: ({ "tnum": 1 })
            }
        }

        // ── Hover: a crosshair and a tip box, no repaint ────────────────────
        // Over the plot and the strip, not over the hours under them. The tip
        // is part of the scene, so the scroll view clips it like the rest.
        HoverHandler { id: hover }
        readonly property real hoverX: hover.hovered ? hover.point.position.x : -1
        readonly property real hoverY: hover.hovered ? hover.point.position.y : -1
        readonly property bool hovering: hover.hovered && hoverX >= x0 && hoverX <= x1
                                         && hoverY >= y0 && hoverY <= stripY + stripH
        Rectangle {
            visible: plot.hovering
            x: Math.round(plot.hoverX)
            y: plot.y0
            width: 1
            height: plot.stripY + plot.stripH - plot.y0
            color: Qt.alpha(chart.ink, 0.45)
        }
        Rectangle {
            id: tipBox
            objectName: "tipBox"
            z: 2
            readonly property real pad: Kirigami.Units.smallSpacing
            // Right of the cursor; left of it where it would cross the edge.
            readonly property real want: plot.hoverX + 10 + width > plot.x1 ? plot.hoverX - 10 - width
                                                                             : plot.hoverX + 10
            visible: plot.hovering && tipText.text !== ""
            x: Math.round(Math.max(plot.x0, Math.min(plot.x1 - width, want)))
            y: plot.y0 + 4
            width: tipText.implicitWidth + 2 * pad
            height: tipText.implicitHeight + 2 * pad
            radius: Kirigami.Units.cornerRadius
            color: chart.surface
            border.width: 1
            border.color: Qt.alpha(chart.ink, 0.2)
            Caption {
                id: tipText
                objectName: "tip"
                x: tipBox.pad
                y: tipBox.pad
                color: chart.ink
                font.features: ({ "tnum": 1 })
                text: plot.hovering
                      ? chart.tipAt(chart.t0 + (plot.hoverX - plot.x0) / Math.max(1, plot.x1 - plot.x0)
                                    * (chart.t1 - chart.t0))
                      : ""
            }
        }
    }

    // ── Legend: colour is never the only way to tell the states apart ────────
    Flow {
        objectName: "legend"
        Layout.fillWidth: true
        spacing: Kirigami.Units.largeSpacing
        Repeater {
            model: [{ k: "charging", text: "Charging" }, { k: "battery", text: "On battery" },
                    { k: "held", text: "Held on AC" }, { k: "asleep", text: "Asleep" }]
            delegate: Row {
                id: key
                required property var modelData
                objectName: "legendKey"
                spacing: Kirigami.Units.smallSpacing
                Rectangle {
                    anchors.verticalCenter: parent.verticalCenter
                    width: 12
                    height: 8
                    radius: 2
                    color: chart.stateColor(key.modelData.k)
                }
                Caption { text: key.modelData.text }
            }
        }
    }
}
