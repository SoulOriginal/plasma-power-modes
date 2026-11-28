// SPDX-License-Identifier: GPL-2.0-or-later
import QtQuick
import QtQuick.Templates as T
import org.kde.kirigami as Kirigami

// The mockup's switch (.sw): a 36 × 20 pill, the accent when on and a faint
// ink when off, with a 16 px knob 2 px in (the text-on-accent colour, a soft
// shadow) that slides 16 px. Space, Enter and Return toggle it; keyboard
// focus draws the accent ring 2 px outside; hover lifts the track; disabled
// it fades to 40 %. Theme colours only, so Breeze Light and Dark both work.
// A T.Switch, so `checked`, toggled() and the accessible role are the
// usual ones.
T.Switch {
    id: control

    implicitWidth: 36
    implicitHeight: 20
    padding: 0
    spacing: 0
    hoverEnabled: true
    opacity: enabled ? 1 : 0.4

    // Space is the button's own key; Enter and Return as well, like the
    // section headers.
    function keyToggle(event) {
        if (event.isAutoRepeat) return
        event.accepted = true
        control.toggle()
        control.toggled()
    }
    Keys.onReturnPressed: function(event) { control.keyToggle(event) }
    Keys.onEnterPressed: function(event) { control.keyToggle(event) }

    indicator: Rectangle {
        id: track
        objectName: "switchTrack"
        x: control.leftPadding
        y: control.topPadding + (control.availableHeight - height) / 2
        width: 36
        height: 20
        radius: 10
        color: control.checked
            ? (control.hovered ? Qt.lighter(Kirigami.Theme.highlightColor, 1.12) : Kirigami.Theme.highlightColor)
            : Qt.alpha(Kirigami.Theme.textColor, control.hovered ? 0.26 : 0.17)

        // The knob's shadow (0 1px 2px at 25 %), then the knob.
        Rectangle {
            x: knob.x - 0.5
            y: knob.y + 0.5
            width: 17
            height: 17
            radius: 8.5
            color: Qt.rgba(0, 0, 0, 0.18)
        }
        Rectangle {
            id: knob
            objectName: "switchKnob"
            x: 2 + control.visualPosition * 16
            y: 2
            width: 16
            height: 16
            radius: 8
            color: Kirigami.Theme.highlightedTextColor
            Behavior on x {
                enabled: control.Window.window !== null && control.Window.window.visible
                NumberAnimation { duration: 160; easing.type: Easing.OutQuint }
            }
        }
    }

    // The keyboard focus ring: 2 px of accent, 2 px outside the pill.
    Rectangle {
        objectName: "switchFocus"
        visible: control.visualFocus
        x: track.x - 4
        y: track.y - 4
        width: track.width + 8
        height: track.height + 8
        radius: height / 2
        color: "transparent"
        border.width: 2
        border.color: Kirigami.Theme.highlightColor
    }
}
