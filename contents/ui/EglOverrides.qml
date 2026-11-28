// SPDX-License-Identifier: GPL-2.0-or-later
pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Layouts
import org.kde.kirigami as Kirigami
import org.kde.plasma.components as PC3

// The Flatpak apps an earlier "Keep on Intel GPU" (or the command line) set
// to load Mesa only, each with its Undo: once the fix works the app no
// longer holds the card, so this is where it can be taken back. The ids come
// validated (Modes.eglOverrides) and are shown as plain text.
ColumnLayout {
    id: list
    objectName: "eglOverrides"
    property var ids: []
    property bool busy: false
    signal undoRequested(string appId)

    visible: ids.length > 0
    spacing: Kirigami.Units.smallSpacing
    Layout.fillWidth: true

    Repeater {
        model: list.ids
        delegate: RowLayout {
            id: row
            required property string modelData
            objectName: "eglOverride"
            Layout.fillWidth: true
            spacing: Kirigami.Units.largeSpacing
            PC3.Label {
                objectName: "eglOverrideText"
                Layout.fillWidth: true
                Layout.minimumWidth: 0
                text: "Kept on the Intel GPU: " + row.modelData
                textFormat: Text.PlainText
                elide: Text.ElideRight
            }
            PC3.Button {
                objectName: "eglOverrideUndo"
                text: "Undo"
                enabled: !list.busy
                Accessible.name: "Undo: let " + row.modelData + " use the NVIDIA GPU again"
                onClicked: list.undoRequested(row.modelData)
            }
        }
    }
}
