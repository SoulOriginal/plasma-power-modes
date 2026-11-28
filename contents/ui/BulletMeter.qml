// SPDX-License-Identifier: GPL-2.0-or-later
pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Shapes
import org.kde.kirigami as Kirigami
import org.kde.plasma.components as PC3

// A bullet meter, 24 px tall with a 6 px bar (as the mockup's): shaded zones
// on the scale, the value as a bar,
// tick marks, a small triangle at the recent peak (tooltip), and a thin line
// under the bar for a recent range. `dotted` means no reading: a dotted line
// and nothing else.
Item {
    id: meter
    property real from: 0
    property real to: 100
    property var value: null            // number; null = no fill
    property color fillColor: Kirigami.Theme.highlightColor
    property var zones: []              // [{ from, to, color }]
    property var ticks: []              // [value]
    property var peak: null             // number or null
    property string peakText: ""
    property var range: null            // [lo, hi] or null
    property bool dotted: false
    property real barHeight: 6

    implicitWidth: Kirigami.Units.gridUnit * 10
    implicitHeight: 24

    readonly property real mid: height / 2
    readonly property real zoneHeight: barHeight + 6
    readonly property bool hasValue: typeof value === "number" && isFinite(value)
    readonly property color ink: Kirigami.Theme.textColor
    readonly property color muted: Kirigami.Theme.disabledTextColor

    // A value's x on the scale, clamped to the meter.
    function xOf(v) {
        const span = to - from
        if (!(span > 0) || typeof v !== "number" || !isFinite(v)) return 0
        return Math.max(0, Math.min(1, (v - from) / span)) * width
    }

    Item {
        objectName: "zones"
        anchors.fill: parent
        visible: !meter.dotted
        Repeater {
            model: meter.zones || []
            delegate: Rectangle {
                required property var modelData
                readonly property real x0: meter.xOf(Math.min(modelData.from, modelData.to))
                x: x0
                y: meter.mid - meter.zoneHeight / 2
                width: meter.xOf(Math.max(modelData.from, modelData.to)) - x0
                height: meter.zoneHeight
                radius: 3
                color: modelData.color
            }
        }
    }

    Rectangle {
        objectName: "fill"
        visible: !meter.dotted && meter.hasValue
        x: 0
        y: meter.mid - meter.barHeight / 2
        width: meter.hasValue ? meter.xOf(meter.value) : 0
        height: meter.barHeight
        radius: Math.min(3, meter.barHeight / 2)
        color: meter.fillColor
    }

    Rectangle {
        objectName: "range"
        readonly property bool shown: !meter.dotted && Array.isArray(meter.range)
                                      && meter.range.length === 2
        visible: shown
        x: shown ? meter.xOf(Math.min(meter.range[0], meter.range[1])) : 0
        y: meter.mid + meter.zoneHeight / 2 + 1
        width: shown ? Math.max(2, meter.xOf(Math.max(meter.range[0], meter.range[1])) - x) : 0
        height: 2
        radius: 1
        color: Qt.alpha(meter.fillColor, 0.55)
    }

    Repeater {
        model: meter.dotted ? [] : (meter.ticks || [])
        delegate: Rectangle {
            required property var modelData
            objectName: "tick"
            x: Math.max(0, Math.min(meter.width - width, meter.xOf(modelData) - width / 2))
            y: meter.mid - height / 2
            width: 2
            height: Math.min(meter.height - 2, meter.zoneHeight + 8)
            radius: 1
            color: meter.ink
        }
    }

    // The peak: a small triangle above the bar, pointing down at the value.
    Item {
        id: peakMark
        readonly property bool shown: !meter.dotted && typeof meter.peak === "number" && isFinite(meter.peak)
        visible: shown
        width: 16
        height: 12
        x: (shown ? meter.xOf(meter.peak) : 0) - width / 2
        y: -6
        Shape {
            x: 4
            y: 2
            width: 8
            height: 5
            preferredRendererType: Shape.CurveRenderer
            ShapePath {
                strokeWidth: -1
                strokeColor: "transparent"
                fillColor: meter.muted
                PathSvg { path: "M0 0h8l-4 5z" }
            }
        }
        HoverHandler { id: peakHover }
        PC3.ToolTip {
            objectName: "peakTip"
            text: meter.peakText
            textFormat: Text.PlainText
            visible: peakHover.hovered && text !== ""
        }
    }

    // No reading: a dotted line, 2 px dots every 7 px.
    Repeater {
        objectName: "dots"
        model: meter.dotted ? Math.max(0, Math.floor((meter.width - 4) / 7) + 1) : 0
        delegate: Rectangle {
            required property int index
            x: 2 + index * 7 - 1
            y: meter.mid - 1
            width: 2
            height: 2
            radius: 1
            color: meter.muted
        }
    }
}
