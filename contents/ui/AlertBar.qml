// SPDX-License-Identifier: GPL-2.0-or-later
import QtQuick
import QtQuick.Layouts
import org.kde.kirigami as Kirigami
import org.kde.plasma.components as PC3

// The one alert the popup shows (Modes.alertFor): an action or status error
// in the negative colour, a fan stall in the neutral one. A 1 px border and
// a 10 % tint, no coloured edge. The first sentence carries the weight; an
// action with a known target offers "Try again". The bar stays small: the
// first sentence takes at most 2 lines and the rest 3; whatever does not
// fit is in the tooltip.
// It floats over the content (the popup puts it at the bottom of the
// scrolling area), so it is opaque and takes its own clicks: nothing under
// it moves when it comes or goes, and nothing under it gets clicked.
Rectangle {
    id: bar
    property var alert: null            // { kind: "error" | "stall", text, retry } or null
    signal retryRequested()

    readonly property string text: alert ? alert.text : ""
    readonly property string kind: alert ? alert.kind : ""
    readonly property color tone: kind === "stall" ? Kirigami.Theme.neutralTextColor
                                                   : Kirigami.Theme.negativeTextColor
    // [first sentence, the rest]; the rest may span lines.
    readonly property var parts: {
        const m = /^([^\n]*?[.!?])\s+(\S[\s\S]*)$/.exec(text)
        return m ? [m[1], m[2]] : [text, ""]
    }
    readonly property bool cut: head.truncated || rest.truncated
    readonly property real pad: Kirigami.Units.largeSpacing * 1.5

    visible: alert !== null
    implicitHeight: row.implicitHeight + 2 * pad
    radius: Kirigami.Units.cornerRadius
    color: Kirigami.Theme.backgroundColor
    Accessible.role: Accessible.AlertMessage
    Accessible.name: text

    MouseArea {
        id: area
        anchors.fill: parent
        acceptedButtons: Qt.AllButtons
        hoverEnabled: true
    }
    PC3.ToolTip {
        objectName: "alertTip"
        text: bar.text
        textFormat: Text.PlainText
        visible: area.containsMouse && bar.cut
    }
    Rectangle {
        anchors.fill: parent
        radius: bar.radius
        color: Qt.alpha(bar.tone, 0.10)
        border.width: 1
        border.color: bar.tone
    }

    RowLayout {
        id: row
        x: bar.pad
        y: bar.pad
        width: parent.width - 2 * bar.pad
        spacing: Kirigami.Units.largeSpacing

        Kirigami.Icon {
            Layout.alignment: Qt.AlignTop
            Layout.preferredWidth: Kirigami.Units.iconSizes.small
            Layout.preferredHeight: Kirigami.Units.iconSizes.small
            source: bar.kind === "stall" ? "dialog-warning" : "dialog-error"
            color: bar.tone
        }
        ColumnLayout {
            Layout.fillWidth: true
            spacing: 2
            PC3.Label {
                id: head
                objectName: "alertHead"
                Layout.fillWidth: true
                text: bar.parts[0]
                textFormat: Text.PlainText
                wrapMode: Text.Wrap
                maximumLineCount: 2
                elide: Text.ElideRight
                font.weight: Font.DemiBold
            }
            PC3.Label {
                id: rest
                objectName: "alertRest"
                Layout.fillWidth: true
                visible: text !== ""
                text: bar.parts[1]
                textFormat: Text.PlainText
                wrapMode: Text.Wrap
                maximumLineCount: 3
                elide: Text.ElideRight
            }
        }
        PC3.ToolButton {
            objectName: "retryButton"
            Layout.alignment: Qt.AlignTop
            visible: !!bar.alert && bar.alert.retry === true
            text: "Try again"
            onClicked: bar.retryRequested()
        }
    }
}
