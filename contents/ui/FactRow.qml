// SPDX-License-Identifier: GPL-2.0-or-later
import QtQuick
import QtQuick.Layouts
import org.kde.kirigami as Kirigami
import org.kde.plasma.components as PC3

// One fact in a section body: a muted name on the left, its value on the
// right (tabular figures, so numbers line up between rows).
RowLayout {
    id: fact
    property string label: ""
    property string value: ""
    property color valueColor: Kirigami.Theme.textColor
    property alias valueItem: valueLabel
    Layout.fillWidth: true
    spacing: Kirigami.Units.largeSpacing

    PC3.Label {
        Layout.alignment: Qt.AlignTop
        text: fact.label
        textFormat: Text.PlainText
        color: Kirigami.Theme.disabledTextColor
    }
    PC3.Label {
        id: valueLabel
        objectName: "value"
        Layout.fillWidth: true
        Layout.minimumWidth: 0
        horizontalAlignment: Text.AlignRight
        wrapMode: Text.Wrap
        text: fact.value
        textFormat: Text.PlainText
        color: fact.valueColor
        font.features: ({ "tnum": 1 })
    }
}
