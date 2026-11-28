// SPDX-License-Identifier: GPL-2.0-or-later
pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Controls as QQC2
import QtQuick.Layouts
import org.kde.kirigami as Kirigami
import org.kde.plasma.components as PC3
import "modes.js" as Modes

// Three equal mode tiles: glyph, name and what the mode holds ("25 W
// limit", "55 W, factory", "130 W held" / "Paused"). The current mode is
// tinted in its colour with a border. While an action runs, the tile it
// switches to spins and says "Switching…", the others are off. Without Max
// on this laptop its tile is off and the reason stands under the tiles.
ColumnLayout {
    id: tiles
    property string mode: "normal"
    property var status: ({})
    property string level: "gentle"
    property int maxPct: 40
    property bool busy: false
    property string pendingMode: ""
    property bool animate: true         // the spinner turns only while the popup shows
    property var pal: Modes.palette(Kirigami.Theme.backgroundColor.hslLightness < 0.5)
    signal modeRequested(string id)

    readonly property var st: status || ({})
    // Whether a tile (and its key) may switch now.
    function allowed(id) { return !busy && (id !== "max" || st.max_supported === true) }

    spacing: Kirigami.Units.smallSpacing
    Layout.fillWidth: true

    RowLayout {
        id: row
        Layout.fillWidth: true
        spacing: Kirigami.Units.largeSpacing

        Repeater {
            model: ["eco", "normal", "max"]
            delegate: QQC2.AbstractButton {
                id: tile
                required property string modelData
                readonly property bool selected: tiles.mode === modelData
                readonly property bool pending: tiles.busy && tiles.pendingMode === modelData
                readonly property color tone: tiles.pal[modelData]
                readonly property string name: modelData === "eco" ? "Eco"
                                              : modelData === "max" ? "Max" : "Normal"
                readonly property string spec: pending ? "Switching…"
                    : Modes.modeTileSpec(modelData, tiles.st, { level: tiles.level, maxPct: tiles.maxPct })

                objectName: "tile-" + modelData
                Layout.fillWidth: true
                Layout.minimumWidth: 0
                Layout.preferredWidth: (row.width - 2 * row.spacing) / 3
                enabled: tiles.allowed(modelData)
                opacity: enabled || pending ? 1 : 0.5
                hoverEnabled: true
                padding: Kirigami.Units.largeSpacing * 1.5
                Accessible.role: Accessible.RadioButton
                Accessible.name: name
                Accessible.description: spec
                Accessible.checkable: true
                Accessible.checked: selected
                onClicked: tiles.modeRequested(modelData)

                background: Rectangle {
                    radius: Kirigami.Units.cornerRadius
                    color: tile.selected ? Qt.alpha(tile.tone, 0.12)
                         : Qt.alpha(Kirigami.Theme.textColor, tile.hovered ? 0.07 : 0.03)
                    border.width: tile.visualFocus ? 2 : 1
                    border.color: tile.visualFocus ? Kirigami.Theme.focusColor
                                : tile.selected ? tile.tone : Qt.alpha(Kirigami.Theme.textColor, 0.15)
                }
                contentItem: ColumnLayout {
                    spacing: 2
                    RowLayout {
                        spacing: Kirigami.Units.smallSpacing
                        Item {
                            implicitWidth: Kirigami.Units.iconSizes.small
                            implicitHeight: Kirigami.Units.iconSizes.small
                            ModeGlyph {
                                anchors.fill: parent
                                visible: !tile.pending
                                mode: tile.modelData
                                color: tile.tone
                            }
                            PC3.BusyIndicator {
                                objectName: "spinner"
                                anchors.fill: parent
                                padding: 0
                                visible: tile.pending
                                running: tile.pending && tiles.animate
                            }
                        }
                        PC3.Label {
                            objectName: "name"
                            Layout.fillWidth: true
                            Layout.minimumWidth: 0
                            text: tile.name
                            textFormat: Text.PlainText
                            elide: Text.ElideRight
                            font.weight: Font.DemiBold
                        }
                    }
                    PC3.Label {
                        objectName: "spec"
                        Layout.fillWidth: true
                        Layout.minimumWidth: 0
                        text: tile.spec
                        textFormat: Text.PlainText
                        elide: Text.ElideRight
                        font.pointSize: Kirigami.Theme.defaultFont.pointSize * 0.9
                        color: Kirigami.Theme.disabledTextColor
                    }
                }
            }
        }
    }

    PC3.Label {
        objectName: "maxUnsupported"
        Layout.fillWidth: true
        visible: tiles.st.max_supported === false
        text: "Max unavailable: " + (Modes.maxUnsupportedText(tiles.st) || "unknown reason")
        textFormat: Text.PlainText
        wrapMode: Text.WordWrap
        font.pointSize: Kirigami.Theme.defaultFont.pointSize * 0.9
        color: Kirigami.Theme.disabledTextColor
    }
}
