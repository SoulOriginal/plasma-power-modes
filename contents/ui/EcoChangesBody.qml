// SPDX-License-Identifier: GPL-2.0-or-later
pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Layouts
import org.kde.kirigami as Kirigami
import org.kde.plasma.components as PC3
import "modes.js" as Modes

// What Eco set: the draw measured at apply time, one row per knob (a dot,
// the setting, its value now, what it was before Eco and Eco's target when
// it differs; hover for what it does), and the self-test.
ColumnLayout {
    id: body
    property var status: ({})
    property var lastTest: null
    property bool busy: false
    signal selfTestRequested()

    readonly property var st: status || ({})
    readonly property real captionSize: Kirigami.Theme.defaultFont.pointSize * 0.9
    function has(v) { return v !== null && v !== undefined }

    spacing: Kirigami.Units.smallSpacing
    Layout.fillWidth: true

    // Measured at apply time, one second apart under the same load.
    RowLayout {
        Layout.fillWidth: true
        Layout.bottomMargin: Kirigami.Units.smallSpacing
        visible: body.has(body.st.power_before) && body.has(body.st.power_after)
        spacing: Kirigami.Units.largeSpacing
        PC3.Label {
            text: "At apply"
            textFormat: Text.PlainText
            color: Kirigami.Theme.disabledTextColor
        }
        PC3.Label {
            objectName: "atApply"
            Layout.fillWidth: true
            text: body.has(body.st.power_before)
                ? body.st.power_before + " W → " + body.st.power_after + " W" : ""
            textFormat: Text.PlainText
            font.features: ({ "tnum": 1 })
        }
    }

    Repeater {
        model: body.st.knobs || []
        delegate: Item {
            id: knob
            required property var modelData
            Layout.fillWidth: true
            implicitHeight: krow.implicitHeight + 4

            HoverHandler { id: hover }
            PC3.ToolTip {
                text: knob.modelData.desc || ""
                textFormat: Text.PlainText
                delay: 600
                visible: hover.hovered && text !== ""
            }

            RowLayout {
                id: krow
                anchors.left: parent.left
                anchors.right: parent.right
                anchors.verticalCenter: parent.verticalCenter
                spacing: Kirigami.Units.smallSpacing

                // green = at eco target, blue = PPD's, grey = idle
                Rectangle {
                    Layout.preferredWidth: 6
                    Layout.preferredHeight: 6
                    radius: 3
                    color: knob.modelData.managed
                        ? Kirigami.Theme.linkColor
                        : (knob.modelData.at_eco ? Kirigami.Theme.positiveTextColor
                                                 : Kirigami.Theme.disabledTextColor)
                }
                ColumnLayout {
                    Layout.fillWidth: true
                    spacing: 0
                    PC3.Label {
                        Layout.fillWidth: true
                        elide: Text.ElideRight
                        text: knob.modelData.label || ""
                        textFormat: Text.PlainText
                    }
                    PC3.Label {
                        Layout.fillWidth: true
                        elide: Text.ElideRight
                        visible: knob.modelData.managed || !knob.modelData.in_level
                        font.pointSize: body.captionSize
                        color: Kirigami.Theme.disabledTextColor
                        text: knob.modelData.managed
                            ? "managed by power-profiles-daemon"
                            : "used by the Deep levels"
                        textFormat: Text.PlainText
                    }
                }
                PC3.Label {
                    text: knob.modelData.current_human || ""
                    textFormat: Text.PlainText
                    font.features: ({ "tnum": 1 })
                    color: !knob.modelData.managed && knob.modelData.at_eco
                        ? Kirigami.Theme.positiveTextColor : Kirigami.Theme.textColor
                }
                // The value Eco found, small and muted after the one now.
                PC3.Label {
                    objectName: "knobWas"
                    visible: text !== ""
                    text: Modes.knobWas(body.st, knob.modelData)
                    textFormat: Text.PlainText
                    font.pointSize: body.captionSize
                    font.features: ({ "tnum": 1 })
                    color: Kirigami.Theme.disabledTextColor
                }
                PC3.Label {
                    visible: !knob.modelData.managed && !knob.modelData.at_eco
                             && !!knob.modelData.eco_target_human
                    color: Kirigami.Theme.disabledTextColor
                    font.features: ({ "tnum": 1 })
                    text: "→ " + (knob.modelData.eco_target_human || "")
                    textFormat: Text.PlainText
                }
            }
        }
    }

    // ── Self-test ────────────────────────────────────────────────────────────
    RowLayout {
        Layout.fillWidth: true
        Layout.topMargin: Kirigami.Units.smallSpacing
        spacing: Kirigami.Units.smallSpacing

        Kirigami.Icon {
            visible: body.lastTest !== null
            Layout.preferredWidth: Kirigami.Units.iconSizes.small
            Layout.preferredHeight: Kirigami.Units.iconSizes.small
            source: {
                if (!body.lastTest || body.lastTest.applicable === false)
                    return "dialog-information"
                return body.lastTest.pass ? "dialog-ok" : "dialog-warning"
            }
        }
        PC3.Label {
            objectName: "selfTestText"
            Layout.fillWidth: true
            wrapMode: Text.WordWrap
            textFormat: Text.PlainText
            font.pointSize: body.captionSize
            color: Kirigami.Theme.disabledTextColor
            text: {
                const t = body.lastTest
                if (!t) return "no self-test run yet"
                if (t.applicable === false)
                    return t.note || "eco is off; nothing to verify"
                const checks = t.checks || []
                const bad = checks.filter(function(c) { return c.status === "fail" })
                const skipped = checks.filter(function(c) { return c.status === "skipped" })
                if (bad.length)
                    return "self-test FAILED: " + bad.map(function(c) {
                        return c.label + (c.note ? " (" + c.note + ")" : "")
                    }).join(", ")
                let msg = "self-test passed: " + checks.length + " checks"
                if (skipped.length) msg += ", " + skipped.length + " skipped"
                return msg
            }
        }
        PC3.Button {
            objectName: "selfTestButton"
            text: "Self-test"
            icon.name: "checkmark"
            enabled: !body.busy
            onClicked: body.selfTestRequested()
        }
    }
}
