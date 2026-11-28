// SPDX-License-Identifier: GPL-2.0-or-later
pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Shapes
import org.kde.kirigami as Kirigami
import "modes.js" as Modes

// The mode's shape, so the mode never rests on colour alone: Eco a leaf,
// Normal a half circle, Max a bolt. Line icons in a 24-unit box with a
// 1.75 stroke, scaled to the glyph's size.
Item {
    id: glyph
    property string mode: "normal"    // "eco" | "normal" | "max"
    property color color: Modes.palette(Kirigami.Theme.backgroundColor.hslLightness < 0.5)[mode]
                          || Kirigami.Theme.textColor
    implicitWidth: Kirigami.Units.iconSizes.small
    implicitHeight: implicitWidth
    Accessible.ignored: true

    readonly property real unit: Math.min(width, height) / 24

    component Glyph: Shape {
        width: 24
        height: 24
        x: (glyph.width - 24 * glyph.unit) / 2
        y: (glyph.height - 24 * glyph.unit) / 2
        scale: glyph.unit
        transformOrigin: Item.TopLeft
        preferredRendererType: Shape.CurveRenderer
    }
    component Stroke: ShapePath {
        strokeColor: glyph.color
        strokeWidth: 1.75
        fillColor: "transparent"
        capStyle: ShapePath.RoundCap
        joinStyle: ShapePath.RoundJoin
    }

    Glyph {
        objectName: "glyph-eco"
        visible: glyph.mode === "eco"
        Stroke { PathSvg { path: "M5 20c0-9 5.5-14.5 15-15 0 9.5-5.5 15-15 15z" } }
        Stroke { PathSvg { path: "M5 20l8-8" } }
    }
    Glyph {
        objectName: "glyph-normal"
        visible: glyph.mode !== "eco" && glyph.mode !== "max"
        Stroke { PathSvg { path: "M4 12a8 8 0 1 0 16 0a8 8 0 1 0 -16 0z" } }
        Stroke {
            fillColor: glyph.color
            PathSvg { path: "M12 4a8 8 0 0 0 0 16z" }
        }
    }
    Glyph {
        objectName: "glyph-max"
        visible: glyph.mode === "max"
        Stroke { PathSvg { path: "M13.5 3 6 13.5h5.5L10.5 21 18 10.5h-5.5z" } }
    }
}
