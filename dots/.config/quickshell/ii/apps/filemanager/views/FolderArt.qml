pragma ComponentBehavior: Bound

import QtQuick
import Quickshell.Widgets
import qs.modules.common
import qs.modules.common.functions
import qs.modules.common.widgets
import ".."
import "../FileManagerFormat.js" as Fmt

/**
 * Material 3 Expressive layered folder art (FileTile.tsx:FolderArt).
 *
 * Uses pure GPU-friendly Rectangles + ClippingRectangle (ZERO Canvas per delegate)
 * so scrolling thousands of folders stays at 60 FPS with minimal RAM.
 * Peeking thumbnails use quantized 96x96 async Image decoding and lift on hover/dropOver;
 * the front flap tilts open in 3D perspective when dragging files over the folder.
 */
Item {
    id: root

    property var item: ({})
    property string customIcon: ""
    property string customHue: ""
    property bool hovered: false
    property bool dropOver: false
    property bool dimmed: false

    readonly property var hue: FileManagerStyle.hueTokens(root.customHue.length > 0 ? root.customHue : Fmt.hueForItem(root.item))
    readonly property color colFront: root.dimmed
        ? ColorUtils.mix(hue.container, FileManagerStyle.colSurfaceLow, 0.45)
        : hue.container
    readonly property color colBack: ColorUtils.mix(colFront, "#000000", 0.68)
    readonly property color colIcon: root.dimmed
        ? ColorUtils.mix(hue.onContainer, FileManagerStyle.colSurfaceLow, 0.45)
        : hue.onContainer
    readonly property color colPaper1: root.dimmed
        ? ColorUtils.mix(ColorUtils.mix(hue.onContainer, hue.container, 0.86), FileManagerStyle.colSurfaceLow, 0.45)
        : ColorUtils.mix(hue.onContainer, hue.container, 0.86)
    readonly property color colPaper2: root.dimmed
        ? ColorUtils.mix(ColorUtils.mix(hue.onContainer, hue.container, 0.70), FileManagerStyle.colSurfaceLow, 0.45)
        : ColorUtils.mix(hue.onContainer, hue.container, 0.70)
    readonly property var previews: Array.isArray(root.item?.previews) ? root.item.previews : []
    readonly property int childCount: Number(root.item?.childCount ?? 0)
    readonly property bool hasPapers: previews.length > 0 || childCount > 0
    readonly property real cornerR: Math.max(6, Math.round(width * 0.095))

    implicitWidth: 120
    implicitHeight: Math.round(width / 1.25)

    // Back folder tab
    Rectangle {
        x: parent.width * 0.08
        y: parent.height * 0.06
        width: parent.width * 0.42
        height: parent.height * 0.24
        radius: root.cornerR * 0.85
        color: root.colBack
    }

    // Back folder body
    Rectangle {
        x: parent.width * 0.08
        y: parent.height * 0.16
        width: parent.width * 0.84
        height: parent.height * 0.80
        radius: root.cornerR
        color: root.colBack
    }

    // Peeking paper / photo sheet #1 (left)
    ClippingRectangle {
        visible: root.hasPapers
        x: parent.width * 0.18
        y: parent.height * (root.dropOver ? 0.05 : (root.hovered ? 0.10 : 0.18))
        width: parent.width * 0.42
        height: parent.height * 0.52
        radius: Math.max(4, Math.round(root.cornerR * 0.6))
        color: root.colPaper1

        Behavior on y {
            enabled: !FileManagerStyle.reducedMotion
            animation: FileManagerStyle.motionDefault.numberAnimation.createObject(this)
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

    // Peeking paper / photo sheet #2 (right)
    ClippingRectangle {
        visible: root.previews.length > 1 || (root.previews.length === 0 && root.childCount > 1)
        x: parent.width * 0.40
        y: parent.height * (root.dropOver ? 0.09 : (root.hovered ? 0.14 : 0.22))
        width: parent.width * 0.42
        height: parent.height * 0.52
        radius: Math.max(4, Math.round(root.cornerR * 0.6))
        color: root.colPaper2

        Behavior on y {
            enabled: !FileManagerStyle.reducedMotion
            animation: FileManagerStyle.motionDefault.numberAnimation.createObject(this)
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
            angle: root.dropOver ? -28 : 0

            Behavior on angle {
                enabled: !FileManagerStyle.reducedMotion
                animation: FileManagerStyle.motionDefault.numberAnimation.createObject(this)
            }
        }

        MaterialSymbol {
            anchors.centerIn: parent
            text: root.dropOver ? "download" : (root.customIcon.length > 0 ? root.customIcon : Fmt.iconForItem(root.item))
            iconSize: Math.max(18, Math.round(root.width * 0.25))
            fill: 1
            opacity: 0.9
            color: root.colIcon
        }
    }
}
