// SPDX-License-Identifier: GPL-2.0-or-later
pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Layouts
import org.kde.kirigami as Kirigami
import org.kde.plasma.components as PC3
import "modes.js" as Modes

// Who woke the GPU today: one lane per app with a bar for each stretch it
// held the card awake (the live one fully opaque, the others at 70 %), the
// app's total on the right and a few hour marks under the lanes. Hover a bar
// for "firefox (pid 4242) 07:30-08:10". Without a log ("Show watts" off) it
// says how to get one.
ColumnLayout {
    id: lanes
    objectName: "gpuLanes"
    property var log: null
    property real now: 0
    property color barColor: Kirigami.Theme.highlightColor
    // False while the card reads asleep: no stretch is live then.
    property bool cardAwake: true

    readonly property bool recording: !!log && log.recording !== false
    readonly property real dayStart: {
        const d = new Date(now * 1000)
        d.setHours(0, 0, 0, 0)
        return d.getTime() / 1000
    }
    readonly property var res: recording ? Modes.gpuLanes(log, now, dayStart, cardAwake)
                                          : { since: null, total: 0, lanes: [] }
    readonly property real captionSize: Kirigami.Theme.defaultFont.pointSize * 0.9
    readonly property real span: res.since === null ? 1 : Math.max(1, now - res.since)
    readonly property real laneH: Kirigami.Units.gridUnit + Kirigami.Units.smallSpacing
    readonly property real nameW: Kirigami.Units.gridUnit * 4.5
    readonly property real totalW: Kirigami.Units.gridUnit * 4

    // The pid the log gave this name last, for the tooltip.
    function pidOf(name) {
        let pid = null
        for (const ev of (log && log.events) || [])
            for (const h of ev.holders || [])
                if (h && h.name === name && typeof h.pid === "number") pid = h.pid
        return pid
    }
    function tipFor(name, seg) {
        const pid = pidOf(name)
        return name + (pid !== null ? " (pid " + pid + ")" : "") + " "
            + Modes.clockText(seg.a) + "–" + (seg.live ? "now" : Modes.clockText(seg.b))
    }
    // Whole-hour marks every four hours that fit inside the span.
    readonly property var marks: {
        const out = []
        if (res.since === null) return out
        const d = new Date(res.since * 1000)
        d.setMinutes(0, 0, 0)
        for (let t = d.getTime() / 1000; t < now; t += 3600) {
            const h = new Date(t * 1000).getHours()
            const f = (t - res.since) / span
            if (h % 4 === 0 && f > 0.06 && f < 0.94) out.push({ f: f, text: Modes.clockText(t) })
        }
        return out
    }

    // The marks that fit: measured, clear of "now" and of the left edge.
    readonly property real markGap: Kirigami.Units.smallSpacing
    readonly property var shownMarks: {
        const w = axis.width, half = markMetrics.width / 2
        return marks.filter(function(m) {
            const x = m.f * w
            return x - half >= 0 && x + half + markGap <= w - nowMetrics.width
        })
    }
    TextMetrics {
        id: markMetrics
        text: "00:00"
        font.pointSize: lanes.captionSize
    }
    TextMetrics {
        id: nowMetrics
        text: "now"
        font.pointSize: lanes.captionSize
    }

    spacing: Kirigami.Units.smallSpacing
    Layout.fillWidth: true

    RowLayout {
        Layout.fillWidth: true
        visible: lanes.recording && lanes.res.since !== null
        PC3.Label {
            objectName: "lanesTitle"
            Layout.fillWidth: true
            text: "Today the GPU was awake " + Modes.sleepDuration(lanes.res.total)
            textFormat: Text.PlainText
            elide: Text.ElideRight
        }
        PC3.Label {
            objectName: "lanesSince"
            text: lanes.res.since !== null ? "since " + Modes.clockText(lanes.res.since) : ""
            textFormat: Text.PlainText
            font.pointSize: lanes.captionSize
            color: Kirigami.Theme.disabledTextColor
        }
    }
    PC3.Label {
        objectName: "lanesHint"
        Layout.fillWidth: true
        visible: !lanes.recording
        text: "Turn on \"Show watts\" to record who wakes it."
        textFormat: Text.PlainText
        wrapMode: Text.Wrap
        font.pointSize: lanes.captionSize
        color: Kirigami.Theme.disabledTextColor
    }
    PC3.Label {
        objectName: "lanesEmpty"
        Layout.fillWidth: true
        visible: lanes.recording && lanes.res.since === null
        text: "Nothing recorded yet today."
        textFormat: Text.PlainText
        font.pointSize: lanes.captionSize
        color: Kirigami.Theme.disabledTextColor
    }

    Repeater {
        model: lanes.res.lanes
        delegate: RowLayout {
            id: lane
            required property var modelData
            Layout.fillWidth: true
            spacing: Kirigami.Units.smallSpacing
            PC3.Label {
                Layout.preferredWidth: lanes.nameW
                text: lane.modelData.name
                textFormat: Text.PlainText
                elide: Text.ElideRight
            }
            Item {
                id: track
                Layout.fillWidth: true
                Layout.preferredHeight: lanes.laneH
                Rectangle {
                    anchors.verticalCenter: parent.verticalCenter
                    width: parent.width
                    height: 1
                    color: Qt.alpha(Kirigami.Theme.textColor, 0.15)
                }
                Repeater {
                    model: lane.modelData.segs
                    delegate: Rectangle {
                        id: seg
                        objectName: "laneSeg"
                        required property var modelData
                        readonly property real x0: (modelData.a - lanes.res.since) / lanes.span * track.width
                        readonly property real x1: (modelData.b - lanes.res.since) / lanes.span * track.width
                        property string tipText: lanes.tipFor(lane.modelData.name, modelData)
                        x: Math.max(0, Math.min(track.width - 3, x0))
                        width: Math.max(3, Math.min(track.width, x1) - x)
                        height: lanes.laneH - Kirigami.Units.smallSpacing
                        y: (track.height - height) / 2
                        radius: 3
                        color: lanes.barColor
                        opacity: modelData.live ? 1 : 0.7
                        HoverHandler { id: hover }
                        PC3.ToolTip {
                            text: seg.tipText
                            textFormat: Text.PlainText
                            delay: 0
                            visible: hover.hovered
                        }
                    }
                }
            }
            PC3.Label {
                Layout.preferredWidth: lanes.totalW
                horizontalAlignment: Text.AlignRight
                text: Modes.sleepDuration(lane.modelData.total)
                textFormat: Text.PlainText
                font.pointSize: lanes.captionSize
                font.features: ({ "tnum": 1 })
                color: Kirigami.Theme.disabledTextColor
            }
        }
    }

    // Hour marks under the tracks (same x as the bars).
    RowLayout {
        Layout.fillWidth: true
        visible: lanes.res.lanes.length > 0
        spacing: Kirigami.Units.smallSpacing
        Item { Layout.preferredWidth: lanes.nameW }
        Item {
            id: axis
            objectName: "lanesAxis"
            Layout.fillWidth: true
            Layout.preferredHeight: markNow.implicitHeight
            Repeater {
                model: lanes.shownMarks
                delegate: PC3.Label {
                    objectName: "hourMark"
                    required property var modelData
                    x: modelData.f * axis.width - implicitWidth / 2
                    text: modelData.text
                    textFormat: Text.PlainText
                    font.pointSize: lanes.captionSize
                    color: Kirigami.Theme.disabledTextColor
                }
            }
            PC3.Label {
                id: markNow
                objectName: "markNow"
                anchors.right: parent.right
                text: "now"
                textFormat: Text.PlainText
                font.pointSize: lanes.captionSize
                color: Kirigami.Theme.disabledTextColor
            }
        }
        Item { Layout.preferredWidth: lanes.totalW }
    }
}
