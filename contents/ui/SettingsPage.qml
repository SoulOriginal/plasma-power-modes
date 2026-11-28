// SPDX-License-Identifier: GPL-2.0-or-later
import QtQuick
import QtQuick.Controls as QQC2
import QtQuick.Layouts
import org.kde.kirigami as Kirigami
import org.kde.plasma.components as PC3

// The settings that live in the popup (the same keys as the "Configure
// Power Modes…" dialog, which keeps all of them): following the KDE power
// profile both ways, watts in the panel, the Battery care log and middle
// click. Back with the arrow or Esc.
ColumnLayout {
    id: page
    property bool followProfile: false
    property bool syncProfile: false
    property bool canFollow: true
    property string profile: ""         // the KDE power profile now
    property bool showWatts: false
    property bool wattsGpu: true
    property bool hasBattery: false
    property bool careOn: false         // the log belongs to Battery care
    property bool chargeLog: false
    property string middleClick: "last"
    property bool busy: false
    signal backRequested(bool byKey)    // byKey: left with the keyboard
    signal followRequested(bool on)
    signal syncRequested(bool on)
    signal showWattsRequested(bool on)
    signal wattsGpuRequested(bool on)
    signal chargeLogRequested(bool on)
    signal middleClickRequested(string id)
    signal configureRequested()

    function focusBack() { back.forceActiveFocus() }

    readonly property real padX: Kirigami.Units.largeSpacing * 2
    spacing: 0

    component Rule: Rectangle {
        Layout.fillWidth: true
        implicitHeight: 1
        color: Qt.alpha(Kirigami.Theme.textColor, 0.12)
    }

    RowLayout {
        Layout.fillWidth: true
        Layout.leftMargin: page.padX - Kirigami.Units.smallSpacing
        Layout.rightMargin: page.padX
        Layout.topMargin: Kirigami.Units.smallSpacing
        Layout.bottomMargin: Kirigami.Units.smallSpacing
        spacing: Kirigami.Units.smallSpacing
        PC3.ToolButton {
            id: back
            objectName: "backButton"
            icon.name: page.LayoutMirroring.enabled ? "go-next" : "go-previous"
            text: "Back"
            display: QQC2.AbstractButton.IconOnly
            Accessible.name: "Back"
            // Space clicks a button on its release; a key seen first means
            // the keyboard clicked it.
            property bool keyed: false
            Keys.onPressed: function(event) { back.keyed = event.key === Qt.Key_Space }
            onClicked: {
                const byKey = back.keyed || back.visualFocus
                back.keyed = false
                page.backRequested(byKey)
            }
        }
        Kirigami.Heading {
            Layout.fillWidth: true
            level: 4
            text: "Settings"
            textFormat: Text.PlainText
        }
    }
    Rule {}

    ColumnLayout {
        Layout.fillWidth: true
        Layout.leftMargin: page.padX
        Layout.rightMargin: page.padX
        Layout.topMargin: Kirigami.Units.largeSpacing
        spacing: Kirigami.Units.largeSpacing

        ToggleRow {
            objectName: "followToggle"
            enabled: page.canFollow
            text: "Follow the KDE power profile"
            hint: (page.canFollow ? "Power Save → Eco, Balanced → Normal, Performance → Max"
                                  : "Needs Plasma's D-Bus QML module (newer Plasma 6)")
                  + "\nKDE profile: " + (page.profile || "?")
                  + (page.followProfile ? "  ·  following" : "")
            on: page.followProfile
            onToggled: function(want) { page.followRequested(want) }
        }
        Rule {}
        ToggleRow {
            objectName: "syncToggle"
            enabled: page.followProfile
            text: "Move the KDE slider too"
            hint: "Two-way: Eco here moves the slider to Power Save, Normal to Balanced"
            on: page.syncProfile
            onToggled: function(want) { page.syncRequested(want) }
        }
        Rule {}
        ToggleRow {
            objectName: "wattsToggle"
            text: "Show watts"
            hint: "In the panel and here; runs a small root sampler"
            on: page.showWatts
            onToggled: function(want) { page.showWattsRequested(want) }
        }
        Rule {}
        ToggleRow {
            objectName: "wattsGpuToggle"
            enabled: page.showWatts
            text: "Add the GPU's watts"
            hint: "Only while another app keeps the GPU awake."
            on: page.wattsGpu
            onToggled: function(want) { page.wattsGpuRequested(want) }
        }
        Rule { visible: page.hasBattery }
        ToggleRow {
            objectName: "logToggle"
            visible: page.hasBattery
            enabled: !page.busy && page.careOn
            text: "Battery care log"
            hint: page.chargeLog
                ? "Every decision and its reason goes to journalctl -t ecomode-charge; "
                  + "7 days are kept for the chart"
                : "Off: only the stop and resume lines are logged"
            on: page.chargeLog
            onToggled: function(want) { page.chargeLogRequested(want) }
        }
        Rule {}
        PC3.Label {
            text: "Middle click"
            textFormat: Text.PlainText
        }
        Segments {
            objectName: "middleSegments"
            options: [{ id: "last", text: "Last mode" }, { id: "eco", text: "Eco" },
                      { id: "max", text: "Max" }]
            current: page.middleClick
            onPicked: function(id) { page.middleClickRequested(id) }
        }
        PC3.Button {
            objectName: "configureButton"
            Layout.topMargin: Kirigami.Units.largeSpacing
            icon.name: "configure"
            text: "Configure Power Modes…"
            onClicked: page.configureRequested()
        }
    }
    Item { Layout.fillHeight: true }
}
