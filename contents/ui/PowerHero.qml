// SPDX-License-Identifier: GPL-2.0-or-later
pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Layouts
import org.kde.kirigami as Kirigami
import org.kde.plasma.components as PC3
import "modes.js" as Modes

// The pinned top of the popup: CPU and GPU side by side (big watts, a bullet
// meter, the cause), on battery the whole laptop's draw, and the last ten
// minutes as a chart. Without the watts sampler there is nothing live to
// show: both numbers read "—" and one line offers to turn it on.
ColumnLayout {
    id: hero
    property var status: ({})
    property var watts: null           // the sampler's last record
    property var wattsRing: []
    property bool showWatts: false
    property real now: 0               // seconds
    property var pal: Modes.palette(Kirigami.Theme.backgroundColor.hslLightness < 0.5)
    property bool live: false          // expanded and on screen: the chart paints
    property var awake: null           // the popup's word on the GPU (bool); null: the status's
    signal showWattsRequested(bool on)

    spacing: Kirigami.Units.largeSpacing

    readonly property var st: status || ({})
    readonly property var rec: showWatts && Modes.wattsFresh(watts, now) ? watts : null
    // Only the last ten minutes: an old ring (the sampler stopped) is not.
    readonly property var ring: showWatts ? Modes.ringWindow(wattsRing, now, Modes.RING_SECS) : []
    readonly property var dgpu: st.dgpu || ({})
    readonly property bool gpuPresent: dgpu.present === true
    readonly property bool gpuAwake: typeof awake === "boolean" ? awake
                                     : gpuPresent && dgpu.runtime_status === "active"
    readonly property real captionSize: Kirigami.Theme.defaultFont.pointSize * 0.9

    // CPU: PL1 does not depend on the peak; the scale (AMD) does.
    readonly property var pl1: Modes.cpuScale(st.cpu, st.cpu_eco, 0).pl1
    readonly property var stats: Modes.ringStats(ring, pl1)
    readonly property var cpuW: rec && typeof rec.cpu_w === "number" ? rec.cpu_w : null
    readonly property var cpuScale: Modes.cpuScale(st.cpu, st.cpu_eco,
                                                stats ? stats.hi : (cpuW !== null ? cpuW : 0))
    readonly property var cause: Modes.cpuCause(rec ? rec.cpu_limit : null, st,
        rec && typeof rec.temp_c === "number" ? rec.temp_c : st.pkg_temp_c)
    // Watts on but no fresh record (sampler starting, stopped or stuck): say so.
    readonly property string causeText: cause.text
        || (showWatts && rec === null ? "No fresh reading" : "")
    readonly property string batteryText: Modes.heroBatteryLine(st.on_ac, rec ? rec.battery_w : null,
                                                                st.battery ? st.battery.minutes_left : null)

    // GPU: the sampler's reading while it holds one, else the popup's own
    // status read (it asks the driver only while the card is awake anyway).
    readonly property var gpuReading: rec && rec.gpu && rec.gpu.held === true ? rec.gpu
                                                                             : (dgpu.gpu || null)
    readonly property var gpuW: {
        if (!showWatts || !gpuAwake) return null
        const g = Modes.gpuWatts(watts, now)
        if (g !== null) return g
        return dgpu.gpu && typeof dgpu.gpu.power_w === "number" ? dgpu.gpu.power_w : null
    }
    readonly property var gpuScale: Modes.gpuScale(gpuReading)

    // A round top for the chart over everything in it, the PL1 line included.
    readonly property real chartMax: {
        let top = Math.max(20, typeof pl1 === "number" ? pl1 : 0)
        for (const r of ring) {
            if (typeof r.cpu_w === "number") top = Math.max(top, r.cpu_w)
            const g = r.gpu
            if (g && g.state === "active" && typeof g.power_w === "number") top = Math.max(top, g.power_w)
        }
        return Math.ceil(top * 1.1 / 20) * 20
    }
    readonly property var lastRec: ring.length ? ring[ring.length - 1] : null

    function rounded(v) { return v === null ? "—" : String(Math.round(v)) }

    // The chart's tooltip: the reading nearest to `t`.
    function tipAt(t) {
        let best = null
        for (const r of ring)
            if (best === null || Math.abs(r.at - t) < Math.abs(best.at - t)) best = r
        if (best === null || Math.abs(best.at - t) > 3 * (best.interval || 3) + 1) return ""
        const ago = Math.max(0, Math.round(hero.now - best.at))
        const when = ago < 1 ? "now"
            : (ago >= 60 ? Math.floor(ago / 60) + " min " : "") + (ago % 60) + " s ago"
        const lines = [when, "CPU " + (typeof best.cpu_w === "number" ? Math.round(best.cpu_w) + " W" : "—")]
        if (gpuPresent) {
            const g = best.gpu
            lines.push("GPU " + (g && g.state === "active" && typeof g.power_w === "number"
                                 ? Math.round(g.power_w) + " W"
                                 : g && g.state && g.state !== "active" ? "asleep" : "—"))
        }
        return lines.join("\n")
    }

    RowLayout {
        Layout.fillWidth: true
        spacing: Kirigami.Units.largeSpacing * 2

        PowerColumn {
            objectName: "cpuColumn"
            label: "CPU"
            keyColor: hero.pal.cpu
            value: hero.rounded(hero.cpuW)
            meterTo: hero.cpuScale.max
            meterValue: hero.cpuW
            zones: {
                const c = hero.pal.cpu
                const s = hero.cpuScale
                if (s.pl1 === null)          // no limits to show (AMD): the track alone
                    return [{ from: 0, to: s.max, color: Qt.alpha(c, 0.07) }]
                const out = [{ from: 0, to: s.pl1, color: Qt.alpha(c, 0.16) }]
                if (s.pl1 < s.pl2) out.push({ from: s.pl1, to: s.pl2, color: Qt.alpha(c, 0.07) })
                return out
            }
            ticks: hero.cpuScale.pl1 !== null && hero.cpuScale.pl1 < hero.cpuScale.pl2 ? [hero.cpuScale.pl1] : []
            peak: hero.stats ? hero.stats.hi : null
            peakText: hero.stats ? "Peak in the last 10 min: " + hero.stats.hi + " W" : ""
            cause: hero.causeText
            causeStrong: hero.cause.strong
            end: hero.cpuScale.end
        }

        PowerColumn {
            objectName: "gpuColumn"
            label: "GPU"
            keyColor: hero.pal.gpu
            word: !hero.gpuPresent ? "No GPU" : !hero.gpuAwake ? "Asleep" : ""
            value: hero.rounded(hero.gpuW)
            dotted: !hero.gpuAwake
            meterTo: hero.gpuScale.max
            meterValue: hero.gpuW
            zones: {
                const c = hero.pal.gpu
                const g = hero.gpuScale
                return [{ from: 0, to: g.base, color: Qt.alpha(c, 0.16) },
                        { from: g.base, to: g.max, color: Qt.alpha(c, 0.07) }]
            }
            cause: hero.gpuPresent ? Modes.gpuCause(hero.dgpu) : ""
            end: hero.gpuAwake ? hero.gpuScale.end : ""
        }
    }

    // On battery: the whole laptop's draw and the time left. The row is kept
    // (empty) on AC while "Show watts" is on, and while the reading is
    // missing, so plugging in or out never moves what is under the hero.
    RowLayout {
        readonly property bool onBattery: hero.st.on_ac === false
        Layout.fillWidth: true
        visible: hero.showWatts
        spacing: Kirigami.Units.smallSpacing
        Kirigami.Icon {
            Layout.preferredWidth: Kirigami.Units.iconSizes.small
            Layout.preferredHeight: Kirigami.Units.iconSizes.small
            opacity: parent.onBattery ? 1 : 0
            source: "battery-good"
            color: Kirigami.Theme.disabledTextColor
        }
        PC3.Label {
            id: battery
            objectName: "batteryLine"
            Layout.fillWidth: true
            Layout.minimumWidth: 0
            elide: Text.ElideRight
            textFormat: Text.PlainText
            text: !parent.onBattery ? "" : hero.batteryText || "Whole laptop: no reading yet"
            color: hero.batteryText ? Kirigami.Theme.textColor : Kirigami.Theme.disabledTextColor
        }
    }

    // The last ten minutes.
    ColumnLayout {
        Layout.fillWidth: true
        visible: hero.showWatts
        spacing: Kirigami.Units.smallSpacing

        RowLayout {
            Layout.fillWidth: true
            spacing: Kirigami.Units.smallSpacing
            PC3.Label {
                Layout.fillWidth: true
                text: "Last 10 minutes"
                textFormat: Text.PlainText
                font.pointSize: hero.captionSize
                color: Kirigami.Theme.disabledTextColor
            }
            Rectangle {
                implicitWidth: 10
                implicitHeight: 3
                radius: 1.5
                color: hero.pal.cpu
            }
            PC3.Label {
                text: "CPU"
                textFormat: Text.PlainText
                font.pointSize: hero.captionSize
                color: Kirigami.Theme.disabledTextColor
            }
            Rectangle {
                Layout.leftMargin: Kirigami.Units.smallSpacing
                visible: legendGpu.text === "GPU"
                implicitWidth: 10
                implicitHeight: 3
                radius: 1.5
                color: hero.pal.gpu
            }
            PC3.Label {
                id: legendGpu
                objectName: "legendGpu"
                visible: hero.gpuPresent
                Layout.leftMargin: visible && text !== "GPU" ? Kirigami.Units.smallSpacing : 0
                text: Modes.chartLegendGpu(hero.lastRec)
                textFormat: Text.PlainText
                font.pointSize: hero.captionSize
                color: Kirigami.Theme.disabledTextColor
            }
        }

        TimeChart {
            objectName: "heroChart"
            Layout.fillWidth: true
            Layout.preferredHeight: 84
            spanSec: Modes.RING_SECS
            now: hero.now
            yMax: hero.chartMax
            unit: "W"
            live: hero.live && hero.showWatts
            threshold: typeof hero.pl1 === "number" ? { value: hero.pl1, label: "PL1 " + hero.pl1 + " W" } : null
            series: [{ points: Modes.ringSeries(hero.ring, "cpu"), color: hero.pal.cpu, area: true },
                     { points: Modes.ringSeries(hero.ring, "gpu"), color: hero.pal.gpu, area: false }]
            tooltipFor: function(t) { return hero.tipAt(t) }
        }
    }

    // No sampler: nothing live to show.
    RowLayout {
        Layout.fillWidth: true
        visible: !hero.showWatts
        spacing: Kirigami.Units.largeSpacing
        PC3.Label {
            objectName: "wattsHint"
            Layout.fillWidth: true
            Layout.minimumWidth: 0
            text: "Turn on \"Show watts\" to see CPU and GPU power"
            textFormat: Text.PlainText
            wrapMode: Text.WordWrap
            color: Kirigami.Theme.disabledTextColor
        }
        PC3.Button {
            objectName: "wattsButton"
            text: "Turn on"
            onClicked: hero.showWattsRequested(true)
        }
    }
}
