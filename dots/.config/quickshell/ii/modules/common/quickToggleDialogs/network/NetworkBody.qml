pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Layouts
import qs.modules.common
import qs.modules.common.widgets

StyledFlickable {
    id: root

    required property int section
    required property bool ready
    contentWidth: width
    default property alias items: body.data
    contentHeight: body.implicitHeight
    clip: true

    // Swap only at zero opacity. Rapid taps always resolve to the last requested tab.
    property int displayedSection: 0
    property real reveal: 1
    function swapSection(): void {
        cancelFlick()
        contentY = 0
        displayedSection = section
    }
    onSectionChanged: {
        if (!visible || !ready || Appearance.reducedMotion) {
            tabTransition.stop()
            swapSection()
            reveal = 1
        } else {
            tabTransition.restart()
        }
    }

    property SequentialAnimation tabTransition: SequentialAnimation {
        NumberAnimation {
            target: root
            property: "reveal"
            to: 0
            duration: Math.round(Appearance.animation.elementMoveExit.duration / 2)
            easing.type: Appearance.animation.elementMoveExit.type
            easing.bezierCurve: Appearance.animation.elementMoveExit.bezierCurve
        }
        ScriptAction { script: root.swapSection() }
        NumberAnimation {
            target: root
            property: "reveal"
            to: 1
            duration: Appearance.animation.elementMoveEnter.duration
            easing.type: Appearance.animation.elementMoveEnter.type
            easing.bezierCurve: Appearance.animation.elementMoveEnter.bezierCurve
        }
    }

    property ColumnLayout column: ColumnLayout {
        id: body
        parent: root.contentItem
        width: root.width
        opacity: root.reveal
        transform: Translate { y: 24 * (1 - root.reveal) }
        spacing: 12
    }
}
