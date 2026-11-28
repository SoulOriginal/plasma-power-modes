// SPDX-License-Identifier: GPL-2.0-or-later
pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Layouts
import QtQuick.Templates as T
import org.kde.kirigami as Kirigami
import org.kde.plasma.components as PC3

// A segmented control bound to real state, drawn like the mockup's: one
// rounded container on a slightly raised surface with a hairline border,
// flat segments of equal width inside, muted labels that brighten on hover;
// the selected segment is filled (dark themes) or lifted onto the view
// background with a ring (light themes). `enabled` turns the whole control
// off; `isEnabled` single options. Labels are constants (plain text).
Rectangle {
    id: seg
    property var options: []          // [{ id, text }]
    property string current: ""
    property var isEnabled: function(id) { return true }
    property bool compact: false      // 4 px above and below the labels (not 6), none at the sides
    signal picked(string id)

    readonly property bool dark: Kirigami.Theme.backgroundColor.hslLightness < 0.5
    readonly property color ink: Kirigami.Theme.textColor
    readonly property real inset: border.width + 2
    readonly property real vpad: compact ? 4 : 6

    Layout.fillWidth: true
    implicitWidth: Math.max(1, options.length) * Kirigami.Units.gridUnit * 3 + 2 * inset
    implicitHeight: Math.ceil(probe.implicitHeight) + 2 * vpad + 2 * inset
    radius: 7
    color: Qt.alpha(ink, dark ? 0.07 : 0.06)
    border.width: 1
    border.color: Qt.alpha(ink, dark ? 0.10 : 0.11)
    Accessible.role: Accessible.Grouping

    PC3.Label { id: probe; visible: false; text: "Ag"; textFormat: Text.PlainText }
    // The view background, for the selected segment in light themes.
    Item {
        id: viewTheme
        Kirigami.Theme.colorSet: Kirigami.Theme.View
        Kirigami.Theme.inherit: false
        readonly property color background: Kirigami.Theme.backgroundColor
    }

    Row {
        id: row
        anchors.fill: parent
        anchors.margins: seg.inset
        spacing: 2
        Repeater {
            id: rep
            model: seg.options
            delegate: T.AbstractButton {
                id: button
                required property var modelData
                objectName: "segment-" + modelData.id
                width: (row.width - row.spacing * Math.max(0, rep.count - 1)) / Math.max(1, rep.count)
                height: row.height
                text: modelData.text
                checkable: true
                checked: seg.current === modelData.id
                enabled: seg.isEnabled(modelData.id)
                hoverEnabled: true
                focusPolicy: Qt.StrongFocus
                opacity: enabled ? 1 : 0.45
                leftPadding: seg.compact ? 0 : Kirigami.Units.smallSpacing * 2
                rightPadding: seg.compact ? 0 : Kirigami.Units.smallSpacing * 2
                Accessible.name: text
                Accessible.checkable: true
                Accessible.checked: checked
                onClicked: {
                    // Keep the visual bound to real state, not to the click.
                    checked = Qt.binding(function() { return seg.current === button.modelData.id })
                    seg.picked(button.modelData.id)
                }
                background: Rectangle {
                    objectName: "segmentFill"
                    radius: 5
                    color: !button.checked ? "transparent"
                         : seg.dark ? Qt.alpha(seg.ink, 0.13) : viewTheme.background
                    border.width: button.checked && !seg.dark ? 1 : 0
                    border.color: Qt.alpha(seg.ink, 0.18)
                    Rectangle {
                        anchors.fill: parent
                        visible: button.visualFocus
                        color: "transparent"
                        radius: parent.radius
                        border.width: 2
                        border.color: Kirigami.Theme.focusColor
                    }
                }
                contentItem: PC3.Label {
                    objectName: "segmentLabel"
                    text: button.text
                    textFormat: Text.PlainText
                    horizontalAlignment: Text.AlignHCenter
                    verticalAlignment: Text.AlignVCenter
                    elide: Text.ElideRight
                    color: button.checked || button.hovered ? Kirigami.Theme.textColor
                                                            : Kirigami.Theme.disabledTextColor
                }
            }
        }
    }
}
