pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Shapes
import Quickshell.Widgets
import qs.modules.common
import qs.modules.common.functions
import qs.modules.common.widgets
import ".."
import "../FileManagerFormat.js" as Fmt

/**
 * Material 3 Expressive layered folder art (FileTile.tsx:FolderArt).
 *
 * Uses pure GPU-friendly QtQuick.Shapes (exact prototype SVG back silhouette),
 * Rectangles, and ClippingRectangle (ZERO Canvas per delegate) so scrolling
 * thousands of folders stays smooth at minimal RAM.
 * Peeking thumbnails use quantized 96x96 async Image decoding and lift
 * sequentially (0ms / 40ms delay) on hover/dropOver; the front flap tilts open
 * in 3D perspective when dragging files over the folder.
 */
Item {
    id: root

    property var item: ({})
    property string customIcon: ""
    property string customHue: ""
    property bool hovered: false
    property bool dropOver: false
    property bool dimmed: false
    // A caller drawing the folder on its own surface (the desktop's section
    // cards) passes its colours: { container, onContainer, paper }. `paper`
    // inks the sheets, which otherwise take onContainer.
    property var tokens: null
    // The papers' rise as a multiple of the file manager's: a small folder
    // needs more of its sheet to show the lift at all.
    property real liftScale: 1
    // The symbol outlined at rest, filled on hover (the desktop's choice).
    // Fill turns it solid; weight and grade step with it, so a symbol drawn
    // in lines only (code, tune, usb), which has no filled form, still answers.
    property bool outlineSymbol: false
    readonly property bool symbolSolid: !root.outlineSymbol || root.hovered || root.dropOver

    readonly property var hue: root.tokens ?? FileManagerStyle.hueTokens(root.customHue.length > 0 ? root.customHue : Fmt.hueForItem(root.item))
    readonly property color paperInk: root.hue.paper ?? root.hue.onContainer
    readonly property color colFront: root.dimmed
        ? ColorUtils.mix(hue.container, FileManagerStyle.colSurfaceLow, 0.45)
        : hue.container
    readonly property color colBack: ColorUtils.mix(colFront, "#000000", 0.68)
    readonly property color colIcon: root.dimmed
        ? ColorUtils.mix(hue.onContainer, FileManagerStyle.colSurfaceLow, 0.45)
        : hue.onContainer
    readonly property color colPaper1: root.dimmed
        ? ColorUtils.mix(ColorUtils.mix(root.paperInk, hue.container, 0.88), FileManagerStyle.colSurfaceLow, 0.45)
        : ColorUtils.mix(root.paperInk, hue.container, 0.88)
    readonly property color colPaper2: root.dimmed
        ? ColorUtils.mix(ColorUtils.mix(root.paperInk, hue.container, 0.70), FileManagerStyle.colSurfaceLow, 0.45)
        : ColorUtils.mix(root.paperInk, hue.container, 0.70)
    readonly property var previews: Array.isArray(root.item?.previews) ? root.item.previews : []
    readonly property int childCount: Number(root.item?.childCount ?? 0)
    readonly property bool hasPapers: previews.length > 0 || childCount > 0
    readonly property real cornerR: Math.max(3, Math.round(width * 0.085))

    // Lift offset matching prototype FileTile.tsx (-9% hover, -14% dropOver of sheet height)
    readonly property real liftFactor: (root.dropOver ? 0.14 : (root.hovered ? 0.09 : 0.0)) * root.liftScale

    readonly property bool simpleMode: FileManagerStyle.simpleIcons

    implicitWidth: 120
    implicitHeight: simpleMode ? width : Math.round(width / 1.25)

    // Simple Material Symbol mode (when toggled in Settings)
    Rectangle {
        visible: root.simpleMode
        anchors.fill: parent
        radius: Math.round(Math.min(width, height) * 0.26)
        color: root.colFront

        MaterialSymbol {
            anchors.centerIn: parent
            text: root.dropOver ? "download" : (root.customIcon.length > 0 ? root.customIcon : Fmt.iconForItem(root.item))
            iconSize: Math.max(14, Math.round(Math.min(parent.width, parent.height) * 0.52))
            fill: root.symbolSolid ? 1 : 0
            weight: root.outlineSymbol ? (root.symbolSolid ? 700 : 500) : 400
            grade: root.outlineSymbol && root.symbolSolid ? 200 : 0
            color: root.colIcon
        }
    }

    // Exact prototype back folder SVG silhouette (viewBox 0 0 120 96, no bottom-left pinch)
    Shape {
        visible: !root.simpleMode
        x: 0
        y: 0
        width: 120
        height: 96
        preferredRendererType: Shape.CurveRenderer
        transform: Scale {
            xScale: root.width / 120.0
            yScale: root.height / 96.0
        }

        ShapePath {
            strokeWidth: -1
            fillColor: root.colBack
            PathSvg {
                path: "M10 16a10 10 0 0 1 10-10h25c3.6 0 6.2 1.4 8.4 3.8L59.6 16H100a10 10 0 0 1 10 10v56a10 10 0 0 1-10 10H20a10 10 0 0 1-10-10Z"
            }
        }
    }

    // Peeking paper / photo sheet #1 (left, 0ms delay)
    ClippingRectangle {
        id: paper1
        visible: !root.simpleMode && root.hasPapers
        x: parent.width * 0.18
        y: parent.height * 0.18 - height * root.liftFactor
        width: parent.width * 0.42
        height: parent.height * 0.52
        radius: Math.max(2, Math.round(root.cornerR * 0.6))
        color: root.colPaper1

        Behavior on y {
            enabled: !FileManagerStyle.reducedMotion
            NumberAnimation {
                duration: 500
                easing.type: Easing.BezierSpline
                easing.bezierCurve: Appearance.animationCurves.expressiveDefaultSpatial
            }
        }

        Image {
            anchors.fill: parent
            visible: root.previews.length > 0
            source: root.previews.length > 0 ? ("file://" + root.previews[0]) : ""
            fillMode: Image.PreserveAspectCrop
            asynchronous: true
            cache: false
            sourceSize: Qt.size(96, 96)
        }
    }

    // Peeking paper / photo sheet #2 (right, 40ms sequential stagger delay)
    ClippingRectangle {
        id: paper2
        visible: !root.simpleMode && (root.previews.length > 1 || (root.previews.length === 0 && root.childCount > 1))
        x: parent.width * 0.40
        y: parent.height * 0.22 - height * root.liftFactor
        width: parent.width * 0.42
        height: parent.height * 0.52
        radius: Math.max(2, Math.round(root.cornerR * 0.6))
        color: root.colPaper2

        Behavior on y {
            enabled: !FileManagerStyle.reducedMotion
            SequentialAnimation {
                PauseAnimation { duration: 40 }
                NumberAnimation {
                    duration: 500
                    easing.type: Easing.BezierSpline
                    easing.bezierCurve: Appearance.animationCurves.expressiveDefaultSpatial
                }
            }
        }

        Image {
            anchors.fill: parent
            visible: root.previews.length > 1
            source: root.previews.length > 1 ? ("file://" + root.previews[1]) : ""
            fillMode: Image.PreserveAspectCrop
            asynchronous: true
            cache: false
            sourceSize: Qt.size(96, 96)
        }
    }

    // Front flap with 3D perspective tilt when dragging files over
    Rectangle {
        id: frontFlap
        visible: !root.simpleMode
        x: parent.width * 0.083
        y: parent.height * 0.31
        width: parent.width * 0.834
        height: parent.height * 0.648
        radius: root.cornerR
        color: root.colFront

        transform: Rotation {
            origin.x: frontFlap.width / 2
            origin.y: frontFlap.height
            axis { x: 1; y: 0; z: 0 }
            angle: root.dropOver ? -32 : 0

            Behavior on angle {
                enabled: !FileManagerStyle.reducedMotion
                NumberAnimation {
                    duration: 500
                    easing.type: Easing.BezierSpline
                    easing.bezierCurve: Appearance.animationCurves.expressiveDefaultSpatial
                }
            }
        }

        MaterialSymbol {
            anchors.centerIn: parent
            text: root.dropOver ? "download" : (root.customIcon.length > 0 ? root.customIcon : Fmt.iconForItem(root.item))
            iconSize: Math.max(10, Math.min(Math.round(frontFlap.height * 0.62), Math.round(root.width * 0.24)))
            fill: root.symbolSolid ? 1 : 0
            weight: root.outlineSymbol ? (root.symbolSolid ? 700 : 500) : 400
            grade: root.outlineSymbol && root.symbolSolid ? 200 : 0
            opacity: 0.9
            color: root.colIcon
        }
    }
}
