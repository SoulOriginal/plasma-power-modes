// SPDX-License-Identifier: GPL-2.0-or-later
import QtQuick
import QtQuick.Layouts
import org.kde.kirigami as Kirigami
import org.kde.plasma.components as PC3
import "modes.js" as Modes

// "Keep <app> on the Intel GPU" for a Flatpak that loaded NVIDIA's EGL
// library without drawing on the card. Shown only when flatpakFixable(holder);
// the one thing it can ask for is fixRequested("set"|"undo", holder.app),
// and the owner builds the command from a validated app id. Names and ids
// are data: plain text only. Native apps get no block.
ColumnLayout {
    id: fix
    objectName: "flatpakFix"
    property var holder: null
    property bool busy: false
    signal fixRequested(string action, string appId)

    readonly property bool fixable: Modes.flatpakFixable(holder)
    readonly property string appName: holder && holder.name ? String(holder.name) : ""
    readonly property string appId: fixable ? holder.app : ""
    readonly property real captionSize: Kirigami.Theme.defaultFont.pointSize * 0.9

    visible: fixable
    spacing: Kirigami.Units.smallSpacing
    Layout.fillWidth: true

    PC3.Label {
        objectName: "fixTitle"
        Layout.fillWidth: true
        text: "Keep " + fix.appName + " on the Intel GPU"
        textFormat: Text.PlainText
        elide: Text.ElideRight
        font.weight: Font.Medium
    }
    PC3.Label {
        objectName: "fixText"
        Layout.fillWidth: true
        text: fix.appName + " runs as a Flatpak (" + fix.appId + ") and has no work on the NVIDIA GPU. "
              + "One Flatpak setting makes it load Mesa only, so the NVIDIA GPU can sleep. "
              + "It takes effect the next time " + fix.appName + " starts; undo it here."
        textFormat: Text.PlainText
        wrapMode: Text.Wrap
        font.pointSize: fix.captionSize
        color: Kirigami.Theme.disabledTextColor
    }
    RowLayout {
        Layout.fillWidth: true
        spacing: Kirigami.Units.largeSpacing
        visible: !(fix.holder && fix.holder.egl_override === true)
        PC3.Button {
            objectName: "fixSet"
            text: "Keep on Intel GPU"
            enabled: !fix.busy
            onClicked: fix.fixRequested("set", fix.appId)
        }
        PC3.Label {
            objectName: "fixHint"
            Layout.fillWidth: true
            text: "no root, one file in ~/.local/share/flatpak/overrides"
            textFormat: Text.PlainText
            wrapMode: Text.Wrap
            font.pointSize: fix.captionSize
            color: Kirigami.Theme.disabledTextColor
        }
    }
    RowLayout {
        Layout.fillWidth: true
        spacing: Kirigami.Units.largeSpacing
        visible: !!fix.holder && fix.holder.egl_override === true
        PC3.Label {
            objectName: "fixDone"
            Layout.fillWidth: true
            text: "Set. Restart " + fix.appName + " to apply."
            textFormat: Text.PlainText
            wrapMode: Text.Wrap
            color: Kirigami.Theme.positiveTextColor
        }
        PC3.Button {
            objectName: "fixUndo"
            text: "Undo"
            enabled: !fix.busy
            onClicked: fix.fixRequested("undo", fix.appId)
        }
    }
}
