// SPDX-License-Identifier: GPL-2.0-or-later
import QtQuick
import QtQuick.Layouts
import org.kde.kirigami as Kirigami
import org.kde.plasma.components as PC3

// One column of the power hero: a key mark in the series colour with the
// chip's name, the big number with a smaller "W" (or a word such as
// "Asleep"), a bullet meter, and one caption line: the cause on the left,
// the scale's end on the right. The number row and the caption keep their
// height whatever they show, so nothing below moves.
ColumnLayout {
    id: col
    property string label: ""
    property color keyColor: Kirigami.Theme.textColor
    property string value: "—"          // the number; ignored while `word` is set
    property string word: ""            // "Asleep", "No GPU"
    property real meterTo: 100
    property var meterValue: null
    property var zones: []
    property var ticks: []
    property var peak: null
    property string peakText: ""
    property bool dotted: false
    property string cause: ""
    property bool causeStrong: false    // a real limit: full ink
    property string end: ""

    spacing: 0
    Layout.fillWidth: true
    Layout.preferredWidth: Kirigami.Units.gridUnit * 10
    Layout.minimumWidth: 0

    readonly property real captionSize: Kirigami.Theme.defaultFont.pointSize * 0.9

    RowLayout {
        spacing: Kirigami.Units.smallSpacing
        Rectangle {
            Layout.alignment: Qt.AlignVCenter
            implicitWidth: 10
            implicitHeight: 3
            radius: 1.5
            color: col.keyColor
        }
        PC3.Label {
            text: col.label
            textFormat: Text.PlainText
            font.pointSize: col.captionSize
            color: Kirigami.Theme.disabledTextColor
        }
    }

    Item {
        id: numberRow
        Layout.fillWidth: true
        implicitHeight: Math.ceil(bigMetrics.height)
        baselineOffset: Math.ceil(bigMetrics.ascent)

        FontMetrics {
            id: bigMetrics
            font: big.font
        }
        PC3.Label {
            id: big
            objectName: "value"
            visible: col.word === ""
            anchors.left: parent.left
            anchors.baseline: parent.baseline
            text: col.value
            textFormat: Text.PlainText
            font.pixelSize: Math.round(Kirigami.Units.gridUnit * 2.55)
            font.weight: Font.DemiBold
            font.features: ({ "pnum": 1 })
        }
        PC3.Label {
            objectName: "unit"
            visible: col.word === "" && col.value !== "—"
            anchors.left: big.right
            anchors.leftMargin: 2
            anchors.baseline: parent.baseline
            text: "W"
            textFormat: Text.PlainText
            font.pixelSize: Math.round(Kirigami.Units.gridUnit * 1.2)
            font.weight: Font.Medium
        }
        PC3.Label {
            objectName: "word"
            visible: col.word !== ""
            anchors.left: parent.left
            anchors.right: parent.right
            anchors.baseline: parent.baseline
            text: col.word
            textFormat: Text.PlainText
            elide: Text.ElideRight
            font.pixelSize: Math.round(Kirigami.Units.gridUnit * 1.65)
            font.weight: Font.Medium
            color: Kirigami.Theme.disabledTextColor
        }
    }

    BulletMeter {
        objectName: "meter"
        Layout.fillWidth: true
        Layout.topMargin: Kirigami.Units.smallSpacing
        from: 0
        to: col.meterTo
        value: col.meterValue
        fillColor: col.keyColor
        zones: col.zones
        ticks: col.ticks
        peak: col.peak
        peakText: col.peakText
        dotted: col.dotted
    }

    RowLayout {
        Layout.fillWidth: true
        Layout.topMargin: Kirigami.Units.smallSpacing
        spacing: Kirigami.Units.smallSpacing
        PC3.Label {
            objectName: "cause"
            Layout.fillWidth: true
            Layout.minimumWidth: 0
            text: col.cause
            textFormat: Text.PlainText
            elide: Text.ElideRight
            font.pointSize: col.captionSize
            color: col.causeStrong ? Kirigami.Theme.textColor : Kirigami.Theme.disabledTextColor
        }
        PC3.Label {
            objectName: "end"
            text: col.end
            textFormat: Text.PlainText
            font.pointSize: col.captionSize
            color: Kirigami.Theme.disabledTextColor
        }
    }
}
