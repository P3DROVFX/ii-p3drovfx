import QtQuick
import "PopupMotionMath.js" as Motion

/**
 * One section of a bar popup. Drop it inside a card and give it a place in the
 * order; the popup's style decides whether and how the card arrives and leaves.
 *
 *     Rectangle {
 *         PopupSection { popup: root; order: 1 }
 *     }
 *
 * Opacity and transforms only: the Layout around the card never moves for it. It
 * owns the card's `opacity` and `transform`, so the card must not set them.
 */
Item {
    id: root

    /** The StyledPopup. */
    required property var popup
    /** What moves. Defaults to whatever this sits inside. */
    property Item target: root.parent
    /** Place in the wave. Hidden sections are skipped, so gaps are fine. */
    property int order: 0
    readonly property bool shown: root.target?.visible ?? false

    /** Written by PopupMotion. */
    property var track: null
    property real progress: 0

    width: 0
    height: 0
    visible: false

    readonly property PopupMotion motion: root.popup?.motion ?? null
    readonly property string side: root.popup?.side ?? "top"
    readonly property var pose: Motion.sectionPose(root.motion?.style ?? null, root.progress, root.side, root.target?.y ?? 0, {})

    Binding {
        target: root.target
        property: "opacity"
        value: root.pose.opacity
    }

    Scale {
        id: zoom
        origin.x: (root.target?.width ?? 0) / 2
        origin.y: (root.target?.height ?? 0) / 2
        xScale: root.pose.scale
        yScale: root.pose.scale
    }
    Translate {
        id: shift
        x: root.pose.x
        y: root.pose.y
    }

    Component.onCompleted: {
        if (root.target)
            root.target.transform = [zoom, shift];
        root.motion?.addSection(root);
    }
    Component.onDestruction: root.motion?.removeSection(root)
}
