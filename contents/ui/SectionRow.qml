// SPDX-License-Identifier: GPL-2.0-or-later
import QtQuick
import QtQuick.Layouts
import org.kde.kirigami as Kirigami
import org.kde.plasma.components as PC3

// One accordion section: a header button (icon, title, value, chevron; an
// optional meter under it; a caption) and a body that exists only while
// open. The row asks with toggleRequested(); its owner sets `open`. The
// height is never animated: the body appears at full size and fades in
// (opacity and a 6 px shift).
Item {
    id: section
    property string sectionId: ""
    property string iconName: ""
    property string title: ""
    property string value: ""
    property string sub: ""
    // > 0: the caption keeps exactly this many lines (longer text is elided),
    // so a value that changes every few seconds never moves the rows below.
    property int subLines: 0
    property color tint: "transparent"  // transparent = no tint
    property bool open: false
    property Component header: null     // the meter under the title
    property Component body: null
    signal toggleRequested()
    // A body loaded because the section was opened (not one open from the
    // start): the Accordion scrolls it into view.
    signal bodyLoaded(Item section)
    // The header took the keyboard focus: the Accordion scrolls it into view.
    signal headerFocused(Item section)
    readonly property Item headerItem: head

    // Metrics shared with the Accordion's sticky copy of the title row.
    readonly property real padX: Kirigami.Units.largeSpacing * 2
    readonly property real padTop: Kirigami.Units.largeSpacing + Kirigami.Units.smallSpacing / 2
    readonly property real stickyHeight: titleRow.implicitHeight + 2 * padTop
    readonly property real bodyTop: Kirigami.Units.smallSpacing
    readonly property real bodyBottom: Kirigami.Units.largeSpacing * 2
    readonly property bool tinted: tint.a > 0
    // The meter and the caption line up with the title, not the icon.
    readonly property real inset: Kirigami.Units.iconSizes.small + Kirigami.Units.largeSpacing

    Layout.fillWidth: true
    implicitWidth: Kirigami.Units.gridUnit * 20
    implicitHeight: head.height + (bodyLoader.item ? bodyTop + bodyLoader.height + bodyBottom : 0)

    QtObject {
        id: priv
        property bool completed: false
    }
    Component.onCompleted: priv.completed = true

    // Icon, title, value (semibold), chevron. Also drawn by the Accordion's
    // sticky header, so both stay identical.
    component TitleRow: RowLayout {
        id: row
        property string iconName: ""
        property string title: ""
        property string value: ""
        property bool open: false
        property color tint: "transparent"
        spacing: Kirigami.Units.largeSpacing
        Kirigami.Icon {
            Layout.preferredWidth: Kirigami.Units.iconSizes.small
            Layout.preferredHeight: Kirigami.Units.iconSizes.small
            source: row.iconName
            color: row.tint.a > 0 ? row.tint : Kirigami.Theme.disabledTextColor
        }
        PC3.Label {
            objectName: "title"
            Layout.fillWidth: true
            text: row.title
            textFormat: Text.PlainText
            elide: Text.ElideRight
            font.weight: Font.Medium
        }
        PC3.Label {
            objectName: "value"
            visible: text !== ""
            text: row.value
            textFormat: Text.PlainText
            font.weight: Font.DemiBold
        }
        Kirigami.Icon {
            Layout.preferredWidth: Kirigami.Units.iconSizes.small
            Layout.preferredHeight: Kirigami.Units.iconSizes.small
            source: "arrow-down"
            color: Kirigami.Theme.disabledTextColor
            rotation: row.open ? 180 : 0
            Behavior on rotation {
                NumberAnimation { duration: Kirigami.Units.longDuration; easing.type: Easing.OutCubic }
            }
        }
    }

    Item {
        id: head
        width: section.width
        height: headCol.implicitHeight + section.padTop * 2
        activeFocusOnTab: true
        onActiveFocusChanged: if (activeFocus) section.headerFocused(section)

        Accessible.role: Accessible.Button
        Accessible.name: section.title
        Accessible.description: [section.value, section.sub].filter(function(s) { return s !== "" }).join(". ")
        Accessible.checkable: true
        Accessible.checked: section.open
        Accessible.onPressAction: section.toggleRequested()
        Keys.onPressed: function(event) {
            if (event.key !== Qt.Key_Space && event.key !== Qt.Key_Return && event.key !== Qt.Key_Enter)
                return
            event.accepted = true
            if (!event.isAutoRepeat) section.toggleRequested()
        }

        Rectangle {
            anchors.fill: parent
            color: section.tinted ? Qt.alpha(section.tint, hover.hovered ? 0.12 : 0.08)
                 : hover.hovered ? Qt.alpha(Kirigami.Theme.textColor, 0.04) : "transparent"
        }
        Rectangle {
            width: parent.width
            height: 1
            color: Qt.alpha(Kirigami.Theme.textColor, 0.12)
        }
        Rectangle {
            anchors.fill: parent
            anchors.margins: 1
            visible: head.activeFocus
            color: "transparent"
            radius: Kirigami.Units.cornerRadius
            border.width: 2
            border.color: Kirigami.Theme.focusColor
        }

        ColumnLayout {
            id: headCol
            x: section.padX
            y: section.padTop
            width: parent.width - 2 * section.padX
            spacing: 0
            TitleRow {
                id: titleRow
                Layout.fillWidth: true
                iconName: section.iconName
                title: section.title
                value: section.value
                open: section.open
                tint: section.tint
            }
            Loader {
                Layout.fillWidth: true
                Layout.leftMargin: section.inset
                Layout.rightMargin: section.inset
                Layout.topMargin: Kirigami.Units.largeSpacing
                active: section.header !== null
                visible: active
                sourceComponent: section.header
            }
            PC3.Label {
                id: subLabel
                Layout.fillWidth: true
                Layout.leftMargin: section.inset
                Layout.rightMargin: section.inset
                Layout.topMargin: Kirigami.Units.smallSpacing + 2
                // A caption of fixed lines keeps them while it is empty too.
                visible: text !== "" || section.subLines > 0
                Layout.preferredHeight: section.subLines > 0
                    ? Math.ceil(subMetrics.lineSpacing) * section.subLines : implicitHeight
                text: section.sub
                textFormat: Text.PlainText
                wrapMode: Text.Wrap
                maximumLineCount: section.subLines > 0 ? section.subLines : 2147483647
                elide: section.subLines > 0 ? Text.ElideRight : Text.ElideNone
                FontMetrics { id: subMetrics; font: subLabel.font }
                font.pointSize: Kirigami.Theme.defaultFont.pointSize * 0.9
                color: Kirigami.Theme.disabledTextColor
            }
        }

        HoverHandler { id: hover }
        TapHandler { onTapped: section.toggleRequested() }
    }

    Loader {
        id: bodyLoader
        objectName: "body"
        x: section.padX
        y: head.height + section.bodyTop
        width: section.width - 2 * section.padX
        active: section.open && section.body !== null
        sourceComponent: section.body
        transform: Translate { id: shift }
        onLoaded: {
            if (!priv.completed) return
            opacity = 0
            shift.y = 6
            fadeIn.restart()
            section.bodyLoaded(section)
        }
        onActiveChanged: {
            if (active) return
            fadeIn.stop()
            opacity = 1
            shift.y = 0
        }
    }
    ParallelAnimation {
        id: fadeIn
        objectName: "fadeIn"
        NumberAnimation {
            target: bodyLoader; property: "opacity"; to: 1
            duration: Kirigami.Units.longDuration; easing.type: Easing.OutCubic
        }
        NumberAnimation {
            target: shift; property: "y"; to: 0
            duration: Kirigami.Units.longDuration; easing.type: Easing.OutCubic
        }
    }
}
