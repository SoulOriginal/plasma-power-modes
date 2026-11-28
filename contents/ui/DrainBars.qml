// SPDX-License-Identifier: GPL-2.0-or-later
pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Layouts
import org.kde.kirigami as Kirigami
import org.kde.plasma.components as PC3
import "modes.js" as Modes

// What an hour on battery costs in each power mode, and asleep: one bar per
// row in the mode's colour (asleep in the held grey), each a share of the
// largest, the figure at its tip. A mode with under half an hour on battery
// says so instead. Then one hint line when sleep costs about as much as Eco.
ColumnLayout {
    id: bars
    objectName: "drainBars"
    property var drain: null            // drainPerMode()
    property real hours: 24             // what the history covers
    property string asleepNote: ""      // sleepDrainText, the asleep row's tooltip
    property var pal: ({})

    readonly property var rows: Modes.drainRows(drain)
    readonly property string hint: Modes.drainHint(drain)
    readonly property real captionSize: Kirigami.Theme.defaultFont.pointSize * 0.9
    readonly property real nameW: Math.ceil(nameProbe.advanceWidth) + Kirigami.Units.largeSpacing
    readonly property real tipW: Math.ceil(tipProbe.advanceWidth)

    spacing: Kirigami.Units.smallSpacing
    Layout.fillWidth: true

    TextMetrics { id: nameProbe; text: "Normal" }
    TextMetrics { id: tipProbe; text: "−00.0 %/h"; font.features: ({ "tnum": 1 }) }

    PC3.Label {
        objectName: "drainTitle"
        Layout.fillWidth: true
        text: "On battery, per hour, last " + (bars.hours > 24 ? "7 days" : "24 hours")
        textFormat: Text.PlainText
        elide: Text.ElideRight
        font.weight: Font.DemiBold
    }

    Repeater {
        model: bars.rows
        delegate: RowLayout {
            id: row
            required property var modelData
            objectName: "drainRow"
            readonly property string name: modelData.name
            readonly property bool known: modelData.value !== null
            Layout.fillWidth: true
            spacing: Kirigami.Units.smallSpacing

            Item {
                Layout.preferredWidth: Kirigami.Units.iconSizes.small
                Layout.preferredHeight: Kirigami.Units.iconSizes.small
                ModeGlyph {
                    anchors.fill: parent
                    visible: row.modelData.id !== "asleep"
                    mode: row.modelData.id
                    color: Kirigami.Theme.disabledTextColor
                }
                Kirigami.Icon {
                    anchors.fill: parent
                    visible: row.modelData.id === "asleep"
                    source: "system-suspend-symbolic"
                    color: Kirigami.Theme.disabledTextColor
                }
            }
            PC3.Label {
                Layout.preferredWidth: bars.nameW
                text: row.name
                textFormat: Text.PlainText
            }
            Item {
                id: track
                Layout.fillWidth: true
                implicitHeight: tip.implicitHeight
                readonly property real room: Math.max(0, width - bars.tipW - Kirigami.Units.smallSpacing)
                // Square at the start, round at the tip: a rounded bar 4 px
                // wider, its left end clipped (per-corner radii need Qt 6.7).
                Item {
                    id: bar
                    objectName: "drainBar"
                    visible: row.known
                    anchors.verticalCenter: parent.verticalCenter
                    width: row.known ? Math.max(2, Math.round(row.modelData.frac * track.room)) : 0
                    height: 10
                    clip: true
                    Rectangle {
                        objectName: "drainBarFill"
                        x: -4
                        width: bar.width + 4
                        height: bar.height
                        radius: 4
                        color: (row.modelData.id === "asleep" ? bars.pal.held : bars.pal[row.modelData.id])
                               || Kirigami.Theme.disabledTextColor
                    }
                }
                PC3.Label {
                    id: tip
                    objectName: "drainText"
                    x: row.known ? bar.width + Kirigami.Units.smallSpacing : 0
                    width: track.width - x
                    elide: Text.ElideRight
                    text: row.modelData.text
                    textFormat: Text.PlainText
                    font.features: ({ "tnum": 1 })
                    font.pointSize: row.known ? Kirigami.Theme.defaultFont.pointSize : bars.captionSize
                    color: row.known ? Kirigami.Theme.textColor : Kirigami.Theme.disabledTextColor
                }
                HoverHandler { id: hover; enabled: row.modelData.id === "asleep" && bars.asleepNote !== "" }
                PC3.ToolTip {
                    text: bars.asleepNote
                    textFormat: Text.PlainText
                    visible: hover.hovered && text !== ""
                }
            }
        }
    }

    PC3.Label {
        objectName: "drainHint"
        Layout.fillWidth: true
        visible: bars.hint !== ""
        text: bars.hint
        textFormat: Text.PlainText
        wrapMode: Text.Wrap
        font.pointSize: bars.captionSize
        color: Kirigami.Theme.disabledTextColor
    }
}
