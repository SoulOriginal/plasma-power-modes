// SPDX-License-Identifier: GPL-2.0-or-later
pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Layouts
import org.kde.kirigami as Kirigami
import org.kde.plasma.components as PC3
import "modes.js" as Modes

// The last seven days as small multiples: one row per day, oldest first, the
// day's name on the left (today bold), its charge line (18 px, 40..100 %,
// dashed across sleeps) over a strip of what the battery was doing, the care
// line, and what it used on battery on the right. Each row's Canvas repaints
// only while `live`.
// The rows stay put: the Repeater has seven fixed delegates, each takes its
// day from `rows` when the history is pushed (every minute) and keeps the
// old one when nothing in it changed, so a push rebuilds nothing and repaints
// only the days that moved (usually today).
ColumnLayout {
    id: week
    objectName: "batteryWeek"
    property var points: []             // history rows inside the window
    property real now: 0
    property var stop: null             // the care stop shown; null = care off
    property bool live: false
    property var pal: ({})

    readonly property var rows: Modes.weekRows(points, now)
    readonly property real captionSize: Kirigami.Theme.defaultFont.pointSize * 0.9
    readonly property color ink: Kirigami.Theme.textColor
    readonly property color muted: Kirigami.Theme.disabledTextColor
    readonly property color accent: Kirigami.Theme.highlightColor
    readonly property real dayW: Math.ceil(dayProbe.advanceWidth) + Kirigami.Units.smallSpacing
    readonly property real usedW: Math.ceil(usedProbe.advanceWidth) + Kirigami.Units.smallSpacing
    readonly property real lineH: 18
    readonly property real stripH: 6

    function stateColor(s) {
        if (s === "asleep") return Qt.alpha(ink, 0.09)
        return (pal || {})[s] || Qt.alpha(ink, 0.3)
    }
    function dayText(row) {
        if (row.today) return "Today"
        return row.label + " " + new Date(row.a * 1000).getDate()
    }

    spacing: Kirigami.Units.smallSpacing
    Layout.fillWidth: true
    Accessible.role: Accessible.Chart
    Accessible.name: "Battery charge by day, last 7 days"

    TextMetrics { id: dayProbe; font.pointSize: week.captionSize; font.weight: Font.DemiBold; text: "Today 00" }
    TextMetrics { id: usedProbe; font.pointSize: week.captionSize; text: "no data" }

    component Caption: PC3.Label {
        textFormat: Text.PlainText
        font.pointSize: week.captionSize
        color: week.muted
    }

    Repeater {
        model: 7
        delegate: RowLayout {
            id: day
            required property int index
            objectName: "weekRow"
            Layout.fillWidth: true
            spacing: 0

            // This day as last taken from week.rows, and what it held.
            property var modelData: ({ label: "", today: false, used: null, series: [], spans: [],
                                       a: 0, b: 1, line: [] })
            property string taken: ""
            readonly property int paintCount: canvas.paints
            function take() {
                const fresh = week.rows[day.index]
                const sig = JSON.stringify(fresh)
                if (!fresh || sig === day.taken) return
                day.taken = sig
                day.modelData = fresh
                canvas.repaint()
            }
            Component.onCompleted: take()
            Connections {
                target: week
                function onRowsChanged() { day.take() }
            }

            Caption {
                objectName: "dayLabel"
                Layout.preferredWidth: week.dayW
                text: week.dayText(day.modelData)
                color: day.modelData.today ? week.ink : week.muted
                font.weight: day.modelData.today ? Font.DemiBold : Font.Normal
            }
            Item {
                id: cell
                Layout.fillWidth: true
                Layout.preferredHeight: week.lineH + 4 + week.stripH + 2
                readonly property real span: Math.max(1, day.modelData.b - day.modelData.a)
                function xOf(t) { return (t - day.modelData.a) / span * width }
                function yOf(v) { return 1 + (100 - Math.max(40, Math.min(100, v))) / 60 * (week.lineH - 2) }

                Canvas {
                    id: canvas
                    property int paints: 0
                    anchors.left: parent.left
                    anchors.right: parent.right
                    height: week.lineH
                    renderStrategy: Canvas.Cooperative
                    readonly property bool live: week.live
                    function repaint() { if (live) requestPaint() }
                    onLiveChanged: repaint()
                    onAvailableChanged: repaint()
                    Connections {
                        target: week
                        function onStopChanged() { canvas.repaint() }
                        function onInkChanged() { canvas.repaint() }
                        function onAccentChanged() { canvas.repaint() }
                    }
                    onPaint: {
                        paints++
                        const ctx = getContext("2d")
                        ctx.reset()
                        if (!week.live) return
                        if (typeof week.stop === "number" && isFinite(week.stop)) {
                            const y = Math.round(cell.yOf(week.stop)) + 0.5
                            ctx.lineWidth = 1
                            ctx.strokeStyle = Qt.alpha(week.accent, 0.35)
                            ctx.beginPath(); ctx.moveTo(0, y); ctx.lineTo(width, y); ctx.stroke()
                        }
                        ctx.lineWidth = 1.5
                        ctx.lineCap = "round"
                        ctx.lineJoin = "round"
                        for (const dashed of [false, true]) {
                            ctx.strokeStyle = Qt.alpha(week.ink, dashed ? 0.45 : 0.7)
                            ctx.setLineDash(dashed ? [2, 4] : [])
                            ctx.beginPath()
                            for (const s of day.modelData.line) {
                                if (s.asleep !== dashed) continue
                                ctx.moveTo(cell.xOf(s.a), cell.yOf(s.capA))
                                ctx.lineTo(cell.xOf(s.b), cell.yOf(s.capB))
                            }
                            ctx.stroke()
                        }
                    }
                }
                Repeater {
                    model: Modes.stateBlocks(day.modelData.spans, day.modelData.a, day.modelData.b)
                    delegate: Rectangle {
                        required property var modelData
                        x: Math.round(cell.xOf(modelData.a)) + 1
                        y: week.lineH + 4
                        width: Math.max(1, Math.round(cell.xOf(modelData.b)) - 1 - x)
                        height: week.stripH
                        radius: Math.min(2, width / 2)
                        color: week.stateColor(modelData.state)
                    }
                }
            }
            Caption {
                objectName: "usedText"
                Layout.preferredWidth: week.usedW
                horizontalAlignment: Text.AlignRight
                text: Modes.weekUsedText(day.modelData)
                font.features: ({ "tnum": 1 })
            }
        }
    }

    // Hours of the day under the lines.
    Item {
        Layout.fillWidth: true
        Layout.leftMargin: week.dayW
        Layout.rightMargin: week.usedW
        implicitHeight: hourProbe.height
        TextMetrics { id: hourProbe; font.pointSize: week.captionSize; text: "00" }
        Repeater {
            model: [0, 6, 12, 18, 24]
            delegate: Caption {
                required property int modelData
                x: Math.max(0, Math.min(parent.width - implicitWidth,
                                        Math.round(modelData / 24 * parent.width - implicitWidth / 2)))
                text: (modelData < 10 ? "0" : "") + modelData
                font.features: ({ "tnum": 1 })
            }
        }
    }
}
