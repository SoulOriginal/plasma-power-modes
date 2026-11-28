// SPDX-License-Identifier: GPL-2.0-or-later
pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Layouts
import org.kde.kirigami as Kirigami
import org.kde.plasma.components as PC3
import "modes.js" as Modes

// Temperature and fans: the package temperature over the last ten minutes
// with the throttling line, the fans, who controls them, the minutes spent
// throttled since boot and what the fan watch found.
ColumnLayout {
    id: body
    property var status: ({})
    property var ring: []
    property real now: 0
    property bool live: false
    property var pal: ({})

    readonly property var st: status || ({})
    readonly property var cpu: st.cpu || ({})
    readonly property var fans: st.fans || ({})
    readonly property real captionSize: Kirigami.Theme.defaultFont.pointSize * 0.9
    readonly property var throttle: Modes.throttleAt(st)
    readonly property var series: Modes.ringSeries(ring, "temp")
    readonly property bool hasTemp: series.some(function(p) { return p[1] !== null })
    readonly property string driverNote: Modes.fanDriverWarning(st)
    // pwm1_enable is read only with --deep (the popup open): a plain status,
    // read while it was closed, says nothing about it, so the hold line keeps
    // what the last live read said (no line coming or going) until the next.
    // fans.live tells a read that failed (the line goes) from none; a helper
    // without it read them when it gave pwm_enable.
    readonly property bool fansLive: fans.available !== true
        || (typeof fans.live === "boolean" ? fans.live
                                            : fans.pwm_enable !== null && fans.pwm_enable !== undefined)
    readonly property string liveHold: fansLive ? Modes.fanHoldText(st, now) : ""
    property string hold: ""
    onLiveHoldChanged: if (fansLive) hold = liveHold
    onFansLiveChanged: if (fansLive) hold = liveHold
    Component.onCompleted: hold = liveHold
    readonly property string watch: Modes.fanStallText(st)
    readonly property bool hasRpm: (fans.rpm || []).length > 0
    readonly property bool hasThrottled: typeof cpu.throttle_ms === "number"
    // A round top over the throttling line and the hottest reading.
    readonly property real chartMax: {
        let top = Math.max(60, typeof throttle === "number" ? throttle : 0)
        for (const p of series) if (p[1] !== null) top = Math.max(top, p[1])
        return Math.ceil((top + 5) / 10) * 10
    }

    function tipAt(t) {
        let best = null
        for (const r of ring || [])
            if (typeof r.temp_c === "number" && (best === null || Math.abs(r.at - t) < Math.abs(best.at - t))) best = r
        if (best === null || Math.abs(best.at - t) > 3 * (best.interval || 3) + 1) return ""
        const ago = Math.max(0, Math.round(body.now - best.at))
        const when = ago < 1 ? "now"
            : (ago >= 60 ? Math.floor(ago / 60) + " min " : "") + (ago % 60) + " s ago"
        return when + "\n" + Math.round(best.temp_c) + " °C"
    }

    spacing: Kirigami.Units.smallSpacing
    Layout.fillWidth: true

    // This kernel's driver can stop the fans after a profile change.
    PC3.Label {
        objectName: "driverNote"
        Layout.fillWidth: true
        visible: body.driverNote !== ""
        wrapMode: Text.Wrap
        text: body.driverNote
        textFormat: Text.PlainText
        font.pointSize: body.captionSize
        color: Kirigami.Theme.neutralTextColor
    }

    // The chart keeps its height with or without a reading.
    Item {
        Layout.fillWidth: true
        Layout.preferredHeight: 120
        Layout.topMargin: Kirigami.Units.smallSpacing
        TimeChart {
            objectName: "heatChart"
            anchors.fill: parent
            visible: body.hasTemp
            spanSec: Modes.RING_SECS
            now: body.now
            yMax: body.chartMax
            unit: "°C"
            live: body.live && visible
            threshold: typeof body.throttle === "number"
                ? { value: body.throttle, label: "Throttles at " + body.throttle + " °C" } : null
            series: [{ points: body.series, color: body.pal.battery, area: true }]
            tooltipFor: function(t) { return body.tipAt(t) }
        }
        PC3.Label {
            objectName: "heatEmpty"
            anchors.centerIn: parent
            visible: !body.hasTemp
            text: "No temperature in the watts record yet"
            textFormat: Text.PlainText
            font.pointSize: body.captionSize
            color: Kirigami.Theme.disabledTextColor
        }
    }

    // "—" until the --deep status reads them, so the body keeps its height.
    FactRow {
        Layout.topMargin: Kirigami.Units.smallSpacing
        visible: body.hasRpm || body.fans.available === true
        label: "Fans"
        value: !body.hasRpm ? "—" : (body.fans.rpm || []).join(" / ") + " RPM"
               + (body.fans.pwm_enable === "0" ? "  (full speed)" : "")
        valueItem.objectName: "fansFact"
    }
    FactRow {
        visible: body.fans.available === true || body.hasRpm
        label: "Control"
        value: Modes.fanControlText(body.st)
        valueItem.objectName: "controlFact"
    }
    PC3.Label {
        objectName: "holdText"
        Layout.fillWidth: true
        visible: body.hold !== ""
        wrapMode: Text.Wrap
        text: body.hold
        textFormat: Text.PlainText
        font.pointSize: body.captionSize
        color: Kirigami.Theme.disabledTextColor
    }
    FactRow {
        visible: body.hasThrottled
        label: "Hot since boot"
        value: body.hasThrottled ? Math.round(body.cpu.throttle_ms / 60000) + " min thermally throttled" : ""
        valueItem.objectName: "hotFact"
    }
    FactRow {
        visible: body.watch !== ""
        label: "Fan watch"
        value: body.watch
        valueItem.objectName: "fanWatchFact"
    }
}
