// SPDX-License-Identifier: GPL-2.0-or-later
import QtQuick
import QtQuick.Controls as QQC2
import QtQuick.Layouts
import org.kde.kirigami as Kirigami
import org.kde.plasma.components as PC3
import "modes.js" as Modes

// The popup's top line: the mode's glyph in its colour and its name, the
// Eco level, a "Paused" chip while Max is paused (its tooltip says why), and
// the button to the Settings page. An error never recolours the glyph; it
// has the alert bar. While an action other than a mode switch runs (Wi-Fi,
// Battery care, the log, a GPU fix), a spinner turns in a slot of its own
// before the settings button.
RowLayout {
    id: header
    property string mode: "normal"
    property string level: ""           // the level's short name, shown in Eco
    property bool paused: false
    property string pauseReason: ""
    property bool working: false        // busy, and not with a mode switch
    property bool animate: true         // the spinner turns only while the popup shows
    property var pal: Modes.palette(Kirigami.Theme.backgroundColor.hslLightness < 0.5)
    signal settingsRequested()

    // Back from the Settings page: the keyboard lands here; `reason` decides
    // whether the focus ring shows (a Tab-like reason) or not (a click).
    function focusSettings(reason) { settingsButton.forceActiveFocus(reason) }

    spacing: Kirigami.Units.smallSpacing

    ModeGlyph {
        objectName: "glyph"
        Layout.preferredWidth: Kirigami.Units.gridUnit
        Layout.preferredHeight: Kirigami.Units.gridUnit
        mode: header.mode
        color: header.pal[header.mode] || header.pal.normal
    }
    PC3.Label {
        objectName: "modeName"
        Layout.leftMargin: Kirigami.Units.smallSpacing
        text: header.mode === "eco" ? "Eco" : header.mode === "max" ? "Max" : "Normal"
        textFormat: Text.PlainText
        font.weight: Font.DemiBold
    }
    PC3.Label {
        objectName: "level"
        visible: header.mode === "eco" && text !== ""
        text: header.level
        textFormat: Text.PlainText
        color: Kirigami.Theme.disabledTextColor
    }
    Rectangle {
        objectName: "pausedChip"
        visible: header.paused
        Layout.leftMargin: Kirigami.Units.smallSpacing
        implicitWidth: chipLabel.implicitWidth + Kirigami.Units.largeSpacing * 2
        implicitHeight: chipLabel.implicitHeight + Kirigami.Units.smallSpacing
        radius: height / 2
        color: Qt.alpha(Kirigami.Theme.neutralTextColor, 0.12)
        border.width: 1
        border.color: Qt.alpha(Kirigami.Theme.neutralTextColor, 0.5)
        Accessible.role: Accessible.StaticText
        Accessible.name: "Paused"
        Accessible.description: header.pauseReason

        PC3.Label {
            id: chipLabel
            anchors.centerIn: parent
            text: "Paused"
            textFormat: Text.PlainText
            font.pointSize: Kirigami.Theme.defaultFont.pointSize * 0.9
            color: Kirigami.Theme.neutralTextColor
        }
        HoverHandler { id: chipHover }
        PC3.ToolTip {
            objectName: "pausedTip"
            text: header.pauseReason
            textFormat: Text.PlainText
            visible: chipHover.hovered && text !== ""
        }
    }
    Item { Layout.fillWidth: true }
    Item {
        implicitWidth: Kirigami.Units.iconSizes.small
        implicitHeight: Kirigami.Units.iconSizes.small
        PC3.BusyIndicator {
            objectName: "headerSpinner"
            anchors.fill: parent
            padding: 0
            visible: header.working
            running: header.working && header.animate
        }
    }
    PC3.ToolButton {
        id: settingsButton
        objectName: "settingsButton"
        icon.name: "configure"
        text: "Settings"
        display: QQC2.AbstractButton.IconOnly
        Accessible.name: "Settings"
        PC3.ToolTip.text: text
        PC3.ToolTip.visible: hovered
        PC3.ToolTip.delay: Kirigami.Units.toolTipDelay
        onClicked: header.settingsRequested()
    }
}
