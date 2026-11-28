// SPDX-License-Identifier: GPL-2.0-or-later
pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Layouts
import org.kde.kirigami as Kirigami
import org.kde.plasma.components as PC3

// Every process with the GPU open: its name and pid, the helper's note under
// it; the ones that do not keep it awake are dimmed, and with `asleep` all
// of them. Names and notes come from /proc and the helper: plain text only.
ColumnLayout {
    id: list
    property var holders: []
    property bool asleep: false
    readonly property real captionSize: Kirigami.Theme.defaultFont.pointSize * 0.9

    visible: (holders || []).length > 0
    spacing: Kirigami.Units.smallSpacing
    Layout.fillWidth: true

    PC3.Label {
        objectName: "holdersTitle"
        text: list.asleep ? "Open on it, not keeping it awake" : "Holders"
        textFormat: Text.PlainText
        color: Kirigami.Theme.disabledTextColor
    }
    Repeater {
        model: list.holders || []
        delegate: ColumnLayout {
            id: row
            objectName: "holder"
            required property var modelData
            readonly property bool dim: list.asleep || modelData.awake === false
            readonly property string note: typeof modelData.note === "string" && modelData.note !== ""
                ? modelData.note : modelData.awake === false ? "display only, does not keep it awake" : ""
            Layout.fillWidth: true
            spacing: 0
            opacity: dim ? 0.55 : 1
            RowLayout {
                Layout.fillWidth: true
                PC3.Label {
                    objectName: "holderName"
                    Layout.fillWidth: true
                    text: String(row.modelData.name || "")
                    textFormat: Text.PlainText
                    elide: Text.ElideRight
                }
                PC3.Label {
                    objectName: "holderPid"
                    visible: typeof row.modelData.pid === "number"
                    text: "pid " + row.modelData.pid
                    textFormat: Text.PlainText
                    font.pointSize: list.captionSize
                    font.features: ({ "tnum": 1 })
                    color: Kirigami.Theme.disabledTextColor
                }
            }
            PC3.Label {
                objectName: "holderNote"
                Layout.fillWidth: true
                visible: row.note !== ""
                text: row.note
                textFormat: Text.PlainText
                wrapMode: Text.Wrap
                font.pointSize: list.captionSize
                color: Kirigami.Theme.disabledTextColor
            }
        }
    }
}
