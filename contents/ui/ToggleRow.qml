// SPDX-License-Identifier: GPL-2.0-or-later
import QtQuick
import QtQuick.Layouts
import org.kde.kirigami as Kirigami
import org.kde.plasma.components as PC3

// A labelled switch (the mockup's pill, PillSwitch) bound to a setting: it
// asks with toggled(want) and shows `on`, never the click.
RowLayout {
    id: tg
    property string text: ""
    property string hint: ""
    property bool hintError: false      // the hint says what went wrong
    property bool on: false
    signal toggled(bool want)
    Layout.fillWidth: true
    ColumnLayout {
        Layout.fillWidth: true
        spacing: 0
        PC3.Label {
            Layout.fillWidth: true
            text: tg.text
            textFormat: Text.PlainText
            elide: Text.ElideRight
        }
        PC3.Label {
            Layout.fillWidth: true
            visible: tg.hint !== ""
            text: tg.hint
            textFormat: Text.PlainText
            wrapMode: Text.WordWrap
            color: tg.hintError ? Kirigami.Theme.negativeTextColor : Kirigami.Theme.textColor
            opacity: tg.hintError ? 1 : 0.6
            font.pointSize: Kirigami.Theme.defaultFont.pointSize * 0.9
        }
    }
    PillSwitch {
        objectName: "switch"
        Layout.alignment: Qt.AlignVCenter
        checked: tg.on
        Accessible.name: tg.text
        onToggled: {
            const want = checked
            checked = Qt.binding(function() { return tg.on })
            tg.toggled(want)
        }
    }
}
