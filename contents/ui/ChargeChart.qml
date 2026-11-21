// SPDX-License-Identifier: GPL-2.0-or-later
// Battery care chart: the charge over the last day or week, coloured by what
// the battery was doing, over the band Battery care keeps it in, with sleep
// shaded. Hover for a reading.
import QtQuick
import QtQuick.Layouts
import org.kde.kirigami as Kirigami
import org.kde.plasma.components as PC3
import "modes.js" as Modes

ColumnLayout {
    id: chart
    property var history: null           // `ecomode --json charge-history`
    property int hours: 24
    signal hoursPicked(int hours)
    spacing: Kirigami.Units.smallSpacing
    Layout.fillWidth: true

    readonly property var series: history
        ? Modes.chargeSeries(history.points, history.now, history.hours) : null
    // The span of the series on screen. `hours` is the button just picked,
    // which leads the history by one round trip; ticks and labels follow
    // the data, not the button.
    readonly property int span: history && history.hours ? history.hours : hours
    readonly property bool empty: !series || series.steps.length === 0
    property real hoverT: -1             // seconds; -1 = not hovering

    // Time ticks: every 6 hours over a day, every midnight over a week.
    readonly property var ticks: {
        const s = series
        if (!s) return []
        const out = []
        const d = new Date(s.from * 1000)
        d.setMinutes(0, 0, 0)
        if (span > 24) d.setHours(0)
        let t = d.getTime() / 1000
        while (t < s.from) t += 3600
        while (t <= s.to) {
            const h = new Date(t * 1000).getHours()
            if (span > 24 ? h === 0 : h % 6 === 0) out.push(t)
            t += 3600                    // hour by hour: DST-safe
        }
        return out
    }

    // Theme colours, so the chart follows the Plasma colour scheme. Checked
    // against Breeze light and dark for colour-blind separation; the orange
    // is one step darker on a dark surface to stay inside the lightness band.
    readonly property bool dark: Kirigami.Theme.backgroundColor.hslLightness < 0.5
    readonly property var colors: ({
        charging: Kirigami.Theme.positiveTextColor,
        held: Kirigami.Theme.linkColor,
        battery: dark ? Qt.darker(Kirigami.Theme.neutralTextColor, 1.08)
                      : Kirigami.Theme.neutralTextColor
    })
    readonly property color ink: Kirigami.Theme.textColor
    readonly property color surface: Kirigami.Theme.backgroundColor

    // ── Header: what the line says now, or under the pointer ─────────────────
    RowLayout {
        Layout.fillWidth: true
        PC3.Label {
            Layout.fillWidth: true
            elide: Text.ElideRight
            font: Kirigami.Theme.smallFont
            text: {
                if (chart.empty) return "History"
                const pts = chart.history.points
                if (chart.hoverT >= 0)
                    return Modes.chargeHoverText(Modes.chargeAt(pts, chart.hoverT), chart.span)
                return "Now: " + Modes.chargeHoverText(pts[pts.length - 1], chart.span)
                    .split(" · ").slice(1, 3).join(" · ")
            }
        }
        Repeater {
            model: [{ h: 24, text: "24 h" }, { h: 168, text: "7 d" }]
            delegate: PC3.ToolButton {
                required property var modelData
                text: modelData.text
                checkable: true
                checked: chart.hours === modelData.h
                font: Kirigami.Theme.smallFont
                onClicked: {
                    checked = Qt.binding(function() { return chart.hours === modelData.h })
                    chart.hoursPicked(modelData.h)
                }
            }
        }
    }

    // ── Plot ─────────────────────────────────────────────────────────────────
    Item {
        id: plotBox
        Layout.fillWidth: true
        Layout.preferredHeight: Kirigami.Units.gridUnit * 6.5
        readonly property real padL: Kirigami.Units.gridUnit * 1.6
        readonly property real padR: 4
        readonly property real padT: 6
        readonly property real padB: 2
        readonly property real x0: padL
        readonly property real x1: width - padR
        readonly property real y0: padT
        readonly property real y1: height - padB

        function xOf(t) {
            const s = chart.series
            return x0 + (t - s.from) / Math.max(1, s.to - s.from) * (x1 - x0)
        }
        function yOf(cap) { return y1 - cap / 100 * (y1 - y0) }

        // Y axis: 0 / 50 / 100, muted.
        Repeater {
            model: [0, 50, 100]
            delegate: PC3.Label {
                required property int modelData
                x: 0
                width: plotBox.padL - 4
                horizontalAlignment: Text.AlignRight
                y: plotBox.yOf(modelData) - height / 2
                text: modelData
                font: Kirigami.Theme.smallFont
                opacity: 0.55
            }
        }
        Canvas {
            id: canvas
            anchors.fill: parent
            renderStrategy: Canvas.Cooperative
            onPaint: {
                const ctx = getContext("2d")
                ctx.reset()
                const s = chart.series
                if (!s) return
                const P = plotBox
                const line = function(xa, ya, xb, yb) {
                    ctx.beginPath(); ctx.moveTo(xa, ya); ctx.lineTo(xb, yb); ctx.stroke()
                }
                const alpha = function(c, a) { return Qt.rgba(c.r, c.g, c.b, a) }

                // Gridlines: hairline, recessive; vertical ones on the time ticks.
                ctx.lineWidth = 1
                ctx.strokeStyle = alpha(chart.ink, 0.10)
                for (const v of [0, 50, 100])
                    line(P.x0, Math.round(P.yOf(v)) + 0.5, P.x1, Math.round(P.yOf(v)) + 0.5)
                ctx.strokeStyle = alpha(chart.ink, 0.06)
                for (const t of chart.ticks)
                    line(Math.round(P.xOf(t)) + 0.5, P.y0, Math.round(P.xOf(t)) + 0.5, P.y1)

                // Asleep: a quiet wash, full height. Sleeps closer than 2 px
                // are one block, or a wake loop's hundreds of short sleeps
                // stack their washes into a white bar.
                ctx.fillStyle = alpha(chart.ink, 0.07)
                const gap = 2 * (s.to - s.from) / Math.max(1, P.x1 - P.x0)
                const blocks = []
                for (const b of s.sleeps.slice().sort(function(a, b) { return a.t0 - b.t0 })) {
                    const last = blocks[blocks.length - 1]
                    if (last && b.t0 - last.t1 <= gap) last.t1 = Math.max(last.t1, b.t1)
                    else blocks.push({ t0: b.t0, t1: b.t1 })
                }
                for (const b of blocks) {
                    const xa = Math.round(P.xOf(b.t0)), xb = Math.round(P.xOf(b.t1))
                    ctx.fillRect(xa, P.y0, Math.max(1, xb - xa), P.y1 - P.y0)
                }

                // The band Battery care keeps the charge in.
                if (chart.history) {
                    const yt = Math.round(P.yOf(chart.history.stop))
                    const yb = Math.round(P.yOf(chart.history.resume))
                    ctx.fillStyle = alpha(chart.colors.held, 0.14)
                    ctx.fillRect(P.x0, yt, P.x1 - P.x0, Math.max(2, yb - yt))
                }

                // Under the line: each step fades from its state's colour to
                // nothing at 0 %, so drops on battery read as valleys.
                const fills = {}
                for (const k in chart.colors) {
                    const g = ctx.createLinearGradient(0, P.y0, 0, P.y1)
                    g.addColorStop(0, alpha(chart.colors[k], 0.30))
                    g.addColorStop(1, alpha(chart.colors[k], 0.0))
                    fills[k] = g
                }
                for (const st of s.steps) {
                    // No minimum width: overlapping slivers would stack up.
                    const xa = P.xOf(st.t0), xb = P.xOf(st.t1)
                    const y = P.yOf(st.cap)
                    ctx.fillStyle = fills[st.state]
                    ctx.fillRect(xa, y, xb - xa, P.y1 - y)
                }

                // The charge: 2 px steps, each in its state's colour; a change
                // of level is drawn in the colour of what follows it.
                ctx.lineWidth = 2
                ctx.lineCap = "butt"
                ctx.lineJoin = "round"
                for (let i = 0; i < s.steps.length; i++) {
                    const st = s.steps[i], prev = s.steps[i - 1]
                    const y = P.yOf(st.cap)
                    ctx.strokeStyle = chart.colors[st.state]
                    ctx.beginPath()
                    if (prev && prev.t1 === st.t0) ctx.moveTo(P.xOf(st.t0), P.yOf(prev.cap))
                    else ctx.moveTo(P.xOf(st.t0), y)
                    ctx.lineTo(P.xOf(st.t0), y)
                    ctx.lineTo(Math.max(P.xOf(st.t0) + 0.5, P.xOf(st.t1)), y)
                    ctx.stroke()
                }

                // Hover: a crosshair and the reading's dot.
                if (chart.hoverT >= 0 && chart.history) {
                    const row = Modes.chargeAt(chart.history.points, chart.hoverT)
                    const x = P.xOf(chart.hoverT)
                    ctx.lineWidth = 1
                    ctx.strokeStyle = alpha(chart.ink, 0.45)
                    line(Math.round(x) + 0.5, P.y0, Math.round(x) + 0.5, P.y1)
                    if (row) {
                        const y = P.yOf(row[1])
                        ctx.beginPath(); ctx.arc(x, y, 6, 0, 2 * Math.PI)
                        ctx.fillStyle = chart.surface; ctx.fill()
                        ctx.beginPath(); ctx.arc(x, y, 4, 0, 2 * Math.PI)
                        ctx.fillStyle = chart.colors[Modes.chargeState(row)]; ctx.fill()
                    }
                }
            }
        }

        MouseArea {
            anchors.fill: parent
            hoverEnabled: true
            enabled: !chart.empty
            onPositionChanged: function(mouse) {
                const s = chart.series
                const f = (mouse.x - plotBox.x0) / Math.max(1, plotBox.x1 - plotBox.x0)
                chart.hoverT = f < 0 || f > 1 ? -1 : s.from + f * (s.to - s.from)
            }
            onExited: chart.hoverT = -1
        }

        PC3.Label {
            anchors.centerIn: parent
            visible: chart.empty
            width: parent.width - Kirigami.Units.gridUnit * 2
            horizontalAlignment: Text.AlignHCenter
            wrapMode: Text.WordWrap
            font: Kirigami.Theme.smallFont
            opacity: 0.6
            text: "No history yet. It fills in as the battery changes."
        }
    }

    onSeriesChanged: canvas.requestPaint()
    onHoverTChanged: canvas.requestPaint()
    onColorsChanged: canvas.requestPaint()
    onWidthChanged: canvas.requestPaint()

    // ── Time axis ────────────────────────────────────────────────────────────
    Item {
        Layout.fillWidth: true
        Layout.preferredHeight: tickProbe.implicitHeight
        visible: !chart.empty
        PC3.Label { id: tickProbe; visible: false; text: "00:00"; font: Kirigami.Theme.smallFont }
        // Over a day, times under their gridlines; over a week, each day's
        // name in the middle of its day.
        Repeater {
            model: {
                const s = chart.series
                if (!s) return []
                if (chart.span <= 24) return chart.ticks.map(function(t) { return { at: t, t: t } })
                const edges = [s.from].concat(chart.ticks, [s.to])
                const out = []
                for (let i = 0; i + 1 < edges.length; i++) {
                    // A day cut to under half its width at either end gets no name.
                    if (edges[i + 1] - edges[i] < 12 * 3600) continue
                    out.push({ at: (edges[i] + edges[i + 1]) / 2, t: edges[i] + 3600 })
                }
                return out
            }
            delegate: PC3.Label {
                required property var modelData
                readonly property real cx: plotBox.xOf(modelData.at)
                x: Math.max(0, Math.min(parent.width - width, cx - width / 2))
                text: chart.span > 24
                    ? ["Sun", "Mon", "Tue", "Wed", "Thu", "Fri", "Sat"][new Date(modelData.t * 1000).getDay()]
                    : Modes.clockText(modelData.t)
                font: Kirigami.Theme.smallFont
                opacity: 0.55
            }
        }
    }

    // ── Legend: colour is never the only way to tell the states apart ────────
    Flow {
        Layout.fillWidth: true
        spacing: Kirigami.Units.largeSpacing
        visible: !chart.empty
        Repeater {
            model: [{ k: "charging", text: "charging" },
                    { k: "held", text: "on AC, not charging" },
                    { k: "battery", text: "on battery" },
                    { k: "asleep", text: "asleep" },
                    { k: "band", text: chart.history ? "" + chart.history.resume + "–" + chart.history.stop + " %" : "" }]
            delegate: Row {
                required property var modelData
                spacing: 4
                visible: modelData.k !== "asleep" || (chart.series && chart.series.sleeps.length > 0)
                Rectangle {
                    anchors.verticalCenter: parent.verticalCenter
                    width: 12
                    height: modelData.k === "asleep" || modelData.k === "band" ? 8 : 2
                    radius: 1
                    color: modelData.k === "asleep" ? Qt.rgba(chart.ink.r, chart.ink.g, chart.ink.b, 0.12)
                         : modelData.k === "band" ? Qt.rgba(chart.colors.held.r, chart.colors.held.g, chart.colors.held.b, 0.25)
                         : chart.colors[modelData.k]
                }
                PC3.Label { text: modelData.text; font: Kirigami.Theme.smallFont; opacity: 0.8 }
            }
        }
    }

    PC3.Label {
        Layout.fillWidth: true
        wrapMode: Text.WordWrap
        font: Kirigami.Theme.smallFont
        opacity: 0.5
        text: "Every decision, with its reason: journalctl -t ecomode-charge"
    }
}
