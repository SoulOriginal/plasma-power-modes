// SPDX-License-Identifier: GPL-2.0-or-later
import QtQuick
import QtQuick.Layouts
import org.kde.plasma.plasmoid
import org.kde.kirigami as Kirigami
import "modes.js" as Modes

Item {
    id: compact

    readonly property bool horizontal: Plasmoid.formFactor === 2
    readonly property real cellH: horizontal ? parent.height : Kirigami.Units.iconSizes.smallMedium
    // Re-evaluated whenever a new watts record or status arrives.
    readonly property real nowSec: { root.watts; root.status; return Date.now() / 1000 }
    readonly property var label: Modes.withWatts(
        Modes.compactLabel(root.status, root.lastError !== ""),
        root.showWatts, root.watts, compact.nowSec, root.wattsGpu)
    readonly property bool gpuShown: root.showWatts && root.wattsGpu
                                     && Modes.gpuWatts(root.watts, compact.nowSec) !== null

    // A vertical or narrow panel has no room for text: the glyph stands alone.
    readonly property bool labelFits: horizontal
        || parent.width >= Math.round(cellH * 0.7) + labelText.implicitWidth + Kirigami.Units.smallSpacing * 2

    Layout.preferredWidth: horizontal ? row.implicitWidth + Kirigami.Units.smallSpacing * 2
                                      : parent.width
    Layout.preferredHeight: horizontal ? parent.height
                                       : row.implicitHeight + Kirigami.Units.smallSpacing
    Layout.minimumWidth: Layout.preferredWidth
    Layout.maximumWidth: Layout.preferredWidth

    MouseArea {
        anchors.fill: parent
        acceptedButtons: Qt.LeftButton | Qt.MiddleButton
        onClicked: function(e) {
            if (e.button === Qt.MiddleButton) {
                root.toggle()          // middle click = Normal <-> chosen mode
            } else {
                root.expanded = !root.expanded
            }
        }
    }

    RowLayout {
        id: row
        anchors.centerIn: parent
        spacing: Kirigami.Units.smallSpacing / 2
        opacity: root.busy ? 0.45 : 1.0

        Behavior on opacity {
            NumberAnimation { duration: Kirigami.Units.shortDuration }
        }

        ModeGlyph {
            mode: compact.label.mode
            color: compact.label.color === "error" ? Kirigami.Theme.negativeTextColor
                 : Modes.palette(Kirigami.Theme.backgroundColor.hslLightness < 0.5)[compact.label.mode]
            implicitWidth: Math.round(compact.cellH * 0.7)
            opacity: compact.label.dim ? 0.5 : 1.0
        }

        Text {
            id: labelText
            // Mode names and watts only, but the text still comes off a
            // process state: never rich text.
            textFormat: Text.PlainText
            visible: compact.labelFits
            text: compact.label.text
            color: Kirigami.Theme.textColor
            font.pixelSize: Math.round(compact.cellH * 0.45)
            font.family: Kirigami.Theme.smallFont.family
            verticalAlignment: Text.AlignVCenter
            horizontalAlignment: Text.AlignHCenter
            // With watts shown the label is a number that keeps changing
            // (9 W, 10 W, 100 W, "—"); room for three digits keeps the panel
            // from shifting its neighbours on every reading.
            Layout.minimumWidth: root.showWatts ? Math.ceil(widest.advanceWidth) : 0
        }
    }

    TextMetrics {
        id: widest
        font: labelText.font
        // "CPU · GPU" while the GPU's draw is shown, CPU alone otherwise.
        text: compact.gpuShown ? "188 W \u00b7 88 W" : "888 W"
    }
}
