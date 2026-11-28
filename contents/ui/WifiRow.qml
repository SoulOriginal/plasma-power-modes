// SPDX-License-Identifier: GPL-2.0-or-later
import QtQuick
import QtQuick.Layouts
import org.kde.kirigami as Kirigami
import "modes.js" as Modes

// Wi-Fi power save: the card's real state, set by hand (the kernel turns it
// back on at boot). A row among the sections, with its switch and one line.
Item {
    id: row
    property var wifi: null             // status.wifi
    property bool busy: false
    signal wifiRequested(bool on)

    readonly property string hint: Modes.wifiHint(wifi)
    readonly property bool on: Modes.wifiPowerSaveOn(wifi)
    readonly property real padX: Kirigami.Units.largeSpacing * 2
    readonly property real padTop: Kirigami.Units.largeSpacing + Kirigami.Units.smallSpacing / 2

    Layout.fillWidth: true
    implicitWidth: Kirigami.Units.gridUnit * 20
    implicitHeight: content.implicitHeight + 2 * padTop

    Rectangle {
        width: parent.width
        height: 1
        color: Qt.alpha(Kirigami.Theme.textColor, 0.12)
    }
    RowLayout {
        id: content
        x: row.padX
        y: row.padTop
        width: parent.width - 2 * row.padX
        spacing: Kirigami.Units.largeSpacing
        Kirigami.Icon {
            Layout.alignment: Qt.AlignTop
            Layout.preferredWidth: Kirigami.Units.iconSizes.small
            Layout.preferredHeight: Kirigami.Units.iconSizes.small
            source: "network-wireless"
            color: Kirigami.Theme.disabledTextColor
        }
        ToggleRow {
            Layout.fillWidth: true
            enabled: !row.busy && !!(row.wifi && row.wifi.iw)
            text: "Wi-Fi power save"
            hint: row.hint
            on: row.on
            onToggled: function(want) { row.wifiRequested(want) }
        }
    }
}
