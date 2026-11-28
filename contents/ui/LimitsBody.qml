// SPDX-License-Identifier: GPL-2.0-or-later
pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Layouts
import org.kde.kirigami as Kirigami
import org.kde.plasma.components as PC3
import "modes.js" as Modes

// What limits the CPU: the CPU's watts over the last ten minutes against
// PL1, the limit knobs now and without Eco, what held the CPU back and,
// where the board has one, the embedded controller's own cap.
ColumnLayout {
    id: body
    property var status: ({})
    property var ring: []               // sampler records; empty without the sampler
    property bool showWatts: false
    property real now: 0
    property bool live: false
    property var pal: ({})

    readonly property var st: status || ({})
    readonly property var cpu: st.cpu || ({})
    readonly property real captionSize: Kirigami.Theme.defaultFont.pointSize * 0.9
    readonly property real colWidth: Kirigami.Units.gridUnit * 5
    readonly property var pl1: Modes.cpuScale(cpu, st.cpu_eco, 0).pl1
    readonly property bool hasRing: (ring || []).length > 0
    readonly property var shares: Modes.limitShares(ring)
    readonly property bool hasLimitData: (ring || []).some(function(e) { return Array.isArray(e.cpu_limit) })
    readonly property var rows: Modes.limitRows(st)
    readonly property string ec: Modes.ecLine(st, now)
    // A round top over everything in the chart, the PL1 line included.
    readonly property real chartMax: {
        let top = Math.max(20, typeof pl1 === "number" ? pl1 : 0)
        for (const r of ring || [])
            if (typeof r.cpu_w === "number") top = Math.max(top, r.cpu_w)
        return Math.ceil(top * 1.1 / 20) * 20
    }

    function tipAt(t) {
        let best = null
        for (const r of ring || [])
            if (best === null || Math.abs(r.at - t) < Math.abs(best.at - t)) best = r
        if (best === null || Math.abs(best.at - t) > 3 * (best.interval || 3) + 1) return ""
        const ago = Math.max(0, Math.round(body.now - best.at))
        const when = ago < 1 ? "now"
            : (ago >= 60 ? Math.floor(ago / 60) + " min " : "") + (ago % 60) + " s ago"
        const held = Array.isArray(best.cpu_limit) && best.cpu_limit.length
            ? "\n" + best.cpu_limit.map(function(l) { return Modes.CPU_LIMIT_WORDS[l] || l }).join(", ") : ""
        return when + "\nCPU " + (typeof best.cpu_w === "number" ? Math.round(best.cpu_w) + " W" : "—") + held
    }

    spacing: Kirigami.Units.smallSpacing
    Layout.fillWidth: true

    FactRow {
        objectName: "cpuFact"
        visible: !!body.cpu.model
        label: "CPU"
        value: body.cpu.model || ""
    }

    // The chart keeps its height with or without a record.
    Item {
        Layout.fillWidth: true
        Layout.preferredHeight: 140
        Layout.topMargin: Kirigami.Units.smallSpacing
        TimeChart {
            objectName: "limitsChart"
            anchors.fill: parent
            visible: body.hasRing
            spanSec: Modes.RING_SECS
            now: body.now
            yMax: body.chartMax
            unit: "W"
            live: body.live && visible
            threshold: typeof body.pl1 === "number"
                ? { value: body.pl1, label: "PL1 " + body.pl1 + " W" } : null
            series: [{ points: Modes.ringSeries(body.ring, "cpu"), color: body.pal.cpu, area: true }]
            tooltipFor: function(t) { return body.tipAt(t) }
        }
        PC3.Label {
            objectName: "limitsEmpty"
            anchors.centerIn: parent
            visible: !body.hasRing
            text: body.showWatts ? "No fresh reading" : "Turn on \"Show watts\" to see this live"
            textFormat: Text.PlainText
            font.pointSize: body.captionSize
            color: Kirigami.Theme.disabledTextColor
        }
    }

    // The knobs: now, and what they are without Eco.
    ColumnLayout {
        Layout.fillWidth: true
        Layout.topMargin: Kirigami.Units.smallSpacing
        spacing: Kirigami.Units.smallSpacing / 2
        visible: body.rows.length > 0 || !!body.st.cpu_avg_mhz

        RowLayout {
            objectName: "limitHead"
            Layout.fillWidth: true
            spacing: Kirigami.Units.largeSpacing
            Item { Layout.fillWidth: true }
            PC3.Label {
                Layout.preferredWidth: body.colWidth
                horizontalAlignment: Text.AlignRight
                text: "Now"
                textFormat: Text.PlainText
                font.pointSize: body.captionSize
                color: Kirigami.Theme.disabledTextColor
            }
            PC3.Label {
                Layout.preferredWidth: body.colWidth
                horizontalAlignment: Text.AlignRight
                text: "Without Eco"
                textFormat: Text.PlainText
                font.pointSize: body.captionSize
                color: Kirigami.Theme.disabledTextColor
            }
        }
        Repeater {
            model: body.rows
            delegate: RowLayout {
                id: row
                required property var modelData
                objectName: "limitRow"
                Layout.fillWidth: true
                spacing: Kirigami.Units.largeSpacing
                PC3.Label {
                    Layout.fillWidth: true
                    text: row.modelData.label
                    textFormat: Text.PlainText
                    elide: Text.ElideRight
                }
                PC3.Label {
                    Layout.preferredWidth: body.colWidth
                    horizontalAlignment: Text.AlignRight
                    text: row.modelData.now
                    textFormat: Text.PlainText
                    font.features: ({ "tnum": 1 })
                }
                PC3.Label {
                    Layout.preferredWidth: body.colWidth
                    horizontalAlignment: Text.AlignRight
                    text: row.modelData.without
                    textFormat: Text.PlainText
                    font.features: ({ "tnum": 1 })
                    color: row.modelData.without === row.modelData.now
                        ? Kirigami.Theme.disabledTextColor : Kirigami.Theme.textColor
                }
            }
        }
        RowLayout {
            objectName: "limitRow"
            Layout.fillWidth: true
            visible: !!body.st.cpu_avg_mhz
            spacing: Kirigami.Units.largeSpacing
            PC3.Label {
                Layout.fillWidth: true
                text: "Clock now"
                textFormat: Text.PlainText
            }
            PC3.Label {
                horizontalAlignment: Text.AlignRight
                text: body.st.cpu_avg_mhz ? body.st.cpu_avg_mhz + " MHz average" : ""
                textFormat: Text.PlainText
                font.features: ({ "tnum": 1 })
            }
        }
    }

    // What held the CPU back, from the sampler's records.
    PC3.Label {
        Layout.topMargin: Kirigami.Units.largeSpacing
        text: "What held it back, last 10 minutes"
        textFormat: Text.PlainText
        font.pointSize: body.captionSize
        color: Kirigami.Theme.disabledTextColor
    }
    Repeater {
        model: body.shares
        delegate: RowLayout {
            id: share
            required property var modelData
            objectName: "limitShare"
            Layout.fillWidth: true
            spacing: Kirigami.Units.largeSpacing
            PC3.Label {
                Layout.fillWidth: true
                text: Modes.CPU_LIMIT_WORDS[share.modelData.name] || share.modelData.name
                textFormat: Text.PlainText
                elide: Text.ElideRight
            }
            PC3.Label {
                text: share.modelData.pct + " %"
                textFormat: Text.PlainText
                font.features: ({ "tnum": 1 })
            }
        }
    }
    PC3.Label {
        objectName: "sharesNote"
        Layout.fillWidth: true
        visible: body.shares.length === 0
        wrapMode: Text.Wrap
        text: body.hasLimitData ? "Nothing held it back, running free"
            : body.hasRing ? "This CPU reports no limit in the watts record"
            : body.showWatts ? "No fresh reading" : "Turn on \"Show watts\" to see this live"
        textFormat: Text.PlainText
        color: Kirigami.Theme.disabledTextColor
    }

    PC3.Label {
        objectName: "ecLine"
        Layout.fillWidth: true
        Layout.topMargin: Kirigami.Units.largeSpacing
        visible: body.ec !== ""
        wrapMode: Text.Wrap
        text: body.ec
        textFormat: Text.PlainText
        font.pointSize: body.captionSize
        // Held off: positive; not held off while paused: neutral.
        color: {
            const tone = Modes.ecTone(body.st)
            return tone === "positive" ? Kirigami.Theme.positiveTextColor
                 : tone === "neutral" ? Kirigami.Theme.neutralTextColor : Kirigami.Theme.disabledTextColor
        }
    }
}
