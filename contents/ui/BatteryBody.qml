// SPDX-License-Identifier: GPL-2.0-or-later
pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Layouts
import org.kde.kirigami as Kirigami
import org.kde.plasma.components as PC3
import "modes.js" as Modes

// The Battery section's body: Battery care on top, then what the Battery
// care log saw over the last day or week (a 2 x 2 summary, the day's chart or
// the week's rows, the drain per mode), then the battery's health. With care
// off, the log off, or nothing in it yet, one empty-state box in its place.
// Property-driven; the owner turns the signals into commands.
ColumnLayout {
    id: body
    objectName: "batteryBody"
    property var battery: null          // status.battery
    property var status: ({})
    property var history: null          // `ecomode --json charge-history`
    property int hours: 24              // the range picked (the button)
    property var stop: null             // the care stop shown: a pending pick first
    property bool busy: false
    property bool live: false
    property var pal: ({})
    signal careRequested(bool on)
    signal stopPicked(int stop)
    signal logRequested(bool on)
    signal rangeRequested(int hours)

    readonly property var bat: battery || ({})
    readonly property bool supported: bat.charge_supported === true
    readonly property bool careOn: !!bat.limit
    readonly property bool logOn: bat.limit_log === true
    readonly property var realStop: bat.limit && typeof bat.limit.stop === "number" ? bat.limit.stop : null
    // What the data covers, not the button just pressed: they differ for one
    // round trip after a range switch.
    readonly property real span: history && typeof history.hours === "number" && history.hours > 0
                                 ? history.hours : hours
    readonly property bool week: span > 24
    readonly property real now: history && typeof history.now === "number" ? history.now : 0
    // The rows inside the window shown.
    readonly property var points: {
        if (!history) return []
        const from = now - span * 3600
        return (history.points || []).filter(function(r) {
            return !!r && typeof r[0] === "number" && r[0] >= from
        })
    }
    readonly property bool hasData: Modes.batteryRows(points).length > 0
    readonly property bool showHistory: supported && logOn && hasData
    readonly property var facts: Modes.summaryFacts(Modes.batterySummary(points, now, span, realStop),
                                                    span, careOn ? realStop : null)
    readonly property var drain: Modes.drainPerMode(points, now)
    readonly property real captionSize: Kirigami.Theme.defaultFont.pointSize * 0.9
    readonly property real gap: Kirigami.Units.largeSpacing * 1.5
    readonly property real cellW: Math.max(0, (width - Kirigami.Units.largeSpacing * 2) / 2)

    spacing: Kirigami.Units.smallSpacing
    Layout.fillWidth: true

    component Caption: PC3.Label {
        Layout.fillWidth: true
        textFormat: Text.PlainText
        wrapMode: Text.Wrap
        font.pointSize: body.captionSize
        color: Kirigami.Theme.disabledTextColor
    }
    component Heading: PC3.Label {
        Layout.fillWidth: true
        Layout.topMargin: body.gap
        textFormat: Text.PlainText
        elide: Text.ElideRight
        font.weight: Font.DemiBold
    }

    // ── Battery care ─────────────────────────────────────────────────────────
    // Only where the battery's driver offers charge_behaviour with
    // inhibit-charge; elsewhere the reason replaces the switch.
    Caption {
        objectName: "careUnsupported"
        visible: !body.supported
        text: "This battery's driver offers no charge control"
              + (body.status && body.status.max_supported ? ". On this OMEN, install kernel/hp-wmi-charge" : "")
    }
    // One row: the switch, "Battery care", the stop levels at the right edge.
    // The switch shows the setting, never the click.
    RowLayout {
        objectName: "careToggle"
        readonly property bool on: body.careOn
        visible: body.supported
        Layout.fillWidth: true
        Layout.minimumHeight: stopSegments.implicitHeight
        spacing: Kirigami.Units.largeSpacing
        PillSwitch {
            objectName: "switch"
            Layout.alignment: Qt.AlignVCenter
            enabled: !body.busy
            checked: body.careOn
            Accessible.name: "Battery care"
            onToggled: {
                const want = checked
                checked = Qt.binding(function() { return body.careOn })
                body.careRequested(want)
            }
        }
        PC3.Label {
            objectName: "careLabel"
            Layout.fillWidth: true
            text: "Battery care"
            textFormat: Text.PlainText
            elide: Text.ElideRight
            font.weight: Font.Medium
        }
        Segments {
            id: stopSegments
            objectName: "stopSegments"
            visible: body.careOn
            compact: true
            Layout.fillWidth: false
            Layout.preferredWidth: Kirigami.Units.gridUnit * 9.75
            options: [{ id: "60", text: "60 %" }, { id: "70", text: "70 %" },
                      { id: "80", text: "80 %" }, { id: "90", text: "90 %" }]
            current: typeof body.stop === "number" ? String(body.stop) : ""
            enabled: !body.busy
            onPicked: function(id) { body.stopPicked(parseInt(id)) }
        }
    }
    Caption {
        objectName: "careLine"
        visible: body.supported && text !== ""
        text: body.careOn ? Modes.careLine(body.stop) : "Charge to 100 % (off)"
    }

    // ── The log: range, summary, chart, drain ────────────────────────────────
    RowLayout {
        visible: body.supported && body.logOn
        Layout.fillWidth: true
        Layout.topMargin: body.gap
        spacing: Kirigami.Units.largeSpacing
        PC3.Label {
            objectName: "rangeTitle"
            Layout.fillWidth: true
            text: body.week ? "Last 7 days" : "Last 24 hours"
            textFormat: Text.PlainText
            elide: Text.ElideRight
            font.weight: Font.DemiBold
        }
        Segments {
            objectName: "rangeSegments"
            compact: true
            Layout.fillWidth: false
            Layout.preferredWidth: Kirigami.Units.gridUnit * 8.25
            options: [{ id: "24", text: "24 h" }, { id: "168", text: "7 days" }]
            current: String(body.hours)
            onPicked: function(id) { body.rangeRequested(parseInt(id)) }
        }
    }

    // Care off, log off, or nothing logged in the window yet: one box, saying why.
    Rectangle {
        objectName: "batteryEmpty"
        visible: body.supported && !body.showHistory
        Layout.fillWidth: true
        Layout.topMargin: body.logOn ? 0 : body.gap
        implicitHeight: emptyCol.implicitHeight + 2 * Kirigami.Units.largeSpacing
        color: "transparent"
        radius: Kirigami.Units.cornerRadius
        border.width: 1
        border.color: Qt.alpha(Kirigami.Theme.textColor, 0.2)
        ColumnLayout {
            id: emptyCol
            x: Kirigami.Units.largeSpacing
            y: Kirigami.Units.largeSpacing
            width: parent.width - 2 * Kirigami.Units.largeSpacing
            spacing: Kirigami.Units.smallSpacing
            PC3.Label {
                Layout.fillWidth: true
                text: "No history yet"
                textFormat: Text.PlainText
                font.weight: Font.Medium
            }
            // The service that keeps the log runs only with Battery care on.
            Caption {
                text: !body.careOn ? "Nothing is recorded while Battery care is off."
                    : body.logOn ? "It fills in as the battery changes."
                    : "The Battery care log records every change of charge and power source. "
                      + "Turn it on to see the last day and week here."
            }
            PC3.Button {
                objectName: "logButton"
                visible: body.careOn && !body.logOn
                Layout.topMargin: Kirigami.Units.smallSpacing
                enabled: !body.busy
                text: "Turn on the log"
                onClicked: body.logRequested(true)
            }
        }
    }

    GridLayout {
        id: summary
        visible: body.showHistory
        Layout.fillWidth: true
        columns: 2
        columnSpacing: Kirigami.Units.largeSpacing * 2
        rowSpacing: Kirigami.Units.largeSpacing
        Repeater {
            model: body.facts
            delegate: ColumnLayout {
                id: fact
                required property var modelData
                objectName: "summaryFact"
                readonly property string label: modelData[0]
                Layout.preferredWidth: body.cellW
                Layout.maximumWidth: body.cellW
                spacing: 0
                PC3.Label {
                    Layout.fillWidth: true
                    text: fact.label
                    textFormat: Text.PlainText
                    elide: Text.ElideRight
                    font.pointSize: body.captionSize
                    color: Kirigami.Theme.disabledTextColor
                }
                RowLayout {
                    Layout.fillWidth: true
                    spacing: Kirigami.Units.smallSpacing
                    // One point over the body text, as the mockup's 14 px over 13.
                    PC3.Label {
                        objectName: "factValue"
                        Layout.maximumWidth: body.cellW
                        text: fact.modelData[1]
                        textFormat: Text.PlainText
                        elide: Text.ElideRight
                        font.pointSize: Kirigami.Theme.defaultFont.pointSize + 1
                        font.weight: Font.Medium
                        font.features: ({ "tnum": 1 })
                    }
                    PC3.Label {
                        objectName: "factNote"
                        Layout.fillWidth: true
                        visible: text !== ""
                        text: fact.modelData[2]
                        textFormat: Text.PlainText
                        elide: Text.ElideRight
                        font.pointSize: body.captionSize
                        font.features: ({ "tnum": 1 })
                        color: Kirigami.Theme.disabledTextColor
                    }
                }
            }
        }
    }

    // One chart at a time, as the data covers a day or a week.
    Loader {
        id: dayChart
        Layout.fillWidth: true
        Layout.topMargin: Kirigami.Units.smallSpacing
        visible: active
        active: body.showHistory && !body.week
        sourceComponent: BatteryChart24 {
            points: body.points
            now: body.now
            hours: body.span
            stop: body.careOn ? body.stop : null
            live: body.live && dayChart.visible
            pal: body.pal
        }
    }
    Loader {
        id: weekChart
        Layout.fillWidth: true
        Layout.topMargin: Kirigami.Units.smallSpacing
        visible: active
        active: body.showHistory && body.week
        sourceComponent: BatteryWeek {
            points: body.points
            now: body.now
            stop: body.careOn ? body.stop : null
            live: body.live && weekChart.visible
            pal: body.pal
        }
    }

    DrainBars {
        visible: body.showHistory
        Layout.topMargin: body.gap
        drain: body.drain
        hours: body.span
        asleepNote: Modes.sleepDrainText(body.history ? body.history.sleeps : null)
        pal: body.pal
    }

    // ── Health ───────────────────────────────────────────────────────────────
    Heading { text: "Health" }
    FactRow {
        label: "Capacity"
        // The cycles have their own row.
        value: Modes.healthText(Object.assign({}, body.bat, { cycles: null })) || "not reported by this battery"
        valueColor: typeof body.bat.health_pct === "number" && body.bat.health_pct < 80
                    ? Kirigami.Theme.neutralTextColor : Kirigami.Theme.textColor
        valueItem.objectName: "capacityFact"
    }
    FactRow {
        label: "Cycles"
        value: typeof body.bat.cycles === "number" ? String(body.bat.cycles) : "not reported by this battery"
        valueItem.objectName: "cyclesFact"
    }
    // From the Battery care log's capacity record and sleep lines.
    FactRow {
        visible: body.supported && body.logOn
        label: "Trend"
        value: Modes.healthTrend(body.history ? body.history.health : null) || "needs a day of records"
        valueItem.objectName: "trendFact"
    }
    FactRow {
        visible: body.supported && body.logOn
        label: "Last sleep"
        value: Modes.lastSleepText(body.history ? body.history.sleeps : null) || "none logged"
        valueItem.objectName: "lastSleepFact"
    }

    Caption {
        objectName: "journalFooter"
        Layout.topMargin: Kirigami.Units.largeSpacing
        visible: body.supported && body.logOn
        text: "Every decision, with its reason: journalctl -t ecomode-charge"
    }
}
