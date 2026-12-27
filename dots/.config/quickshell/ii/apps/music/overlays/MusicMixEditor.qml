pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Effects
import QtQuick.Layouts
import qs.modules.common.widgets
import qs.services
import qs.music

// Full-page transition editor host.
// Owns header, stage, help card, BPM card popover, discard dialog, keyboard shortcuts,
// and named slots (toolRow, panel, styles) where P4B panels mount.
FocusScope {
    id: root

    property alias controller: ed
    property alias toolRowSlot: toolRow
    property alias panelSlot: panel
    property alias stylesSlot: styles

    focus: true
    visible: opacity > 0.01

    readonly property bool isOpen: ed.opened
    readonly property int padH: 18
    readonly property bool narrow: width < 680
    readonly property real stageTop: 68
    property real stageBase: ed.expanded ? 454 : 366
    // Tall windows give the songs the room, not an empty strip at the bottom.
    readonly property real stageH: root.stageBase + Math.max(0, Math.min(220, root.height - root.contentMinH))
    readonly property real toolRowY: root.stageTop + root.stageH + 12
    readonly property real panelY: root.toolRowY + toolRow.height + 8
    readonly property real panelH: toolPanel.implicitHeight
    readonly property real stylesY: root.panelY + root.panelH + 10
    readonly property real contentMinH: Math.max(800, root.stageTop + root.stageBase + 12 + toolRow.height + 8 + root.panelH + (ed.expanded ? 10 : 100))

    Behavior on stageBase {
        enabled: MusicStyle.animate
        NumberAnimation {
            duration: MusicStyle.motion.duration
            easing.type: Easing.BezierSpline
            easing.bezierCurve: MusicStyle.motion.bezierCurve
        }
    }

    MixEditorController {
        id: ed
        session: MusicMix.editor
    }

    // Entrance fade + subtle slide
    opacity: 0
    y: 16
    Component.onCompleted: {
        opacity = 1;
        y = 0;
        forceActiveFocus();
    }
    Behavior on opacity {
        enabled: MusicStyle.animate
        NumberAnimation {
            duration: MusicStyle.motionEnter.duration
            easing.type: Easing.BezierSpline
            easing.bezierCurve: MusicStyle.motionEnter.bezierCurve
        }
    }
    Behavior on y {
        enabled: MusicStyle.animate
        NumberAnimation {
            duration: MusicStyle.motionEnter.duration
            easing.type: Easing.BezierSpline
            easing.bezierCurve: MusicStyle.motionEnter.bezierCurve
        }
    }

    // Global editor shortcuts
    Keys.onPressed: event => {
        if (event.key === Qt.Key_Escape) {
            ed.handleEscape();
            event.accepted = true;
        } else if (event.key === Qt.Key_Space && !event.isAutoRepeat) {
            ed.togglePreview();
            event.accepted = true;
        } else if (event.key === Qt.Key_F && (event.modifiers === Qt.NoModifier)) {
            ed.toggleExpanded();
            event.accepted = true;
        } else if (event.key === Qt.Key_Z && (event.modifiers & Qt.ControlModifier)) {
            if (event.modifiers & Qt.ShiftModifier) ed.redo();
            else ed.undo();
            event.accepted = true;
        } else if (event.key === Qt.Key_Y && (event.modifiers & Qt.ControlModifier)) {
            ed.redo();
            event.accepted = true;
        }
    }

    // Background fill (blocks clicks to underlying page)
    Rectangle {
        anchors.fill: parent
        color: MusicStyle.colBackground
        MouseArea {
            anchors.fill: parent
            acceptedButtons: Qt.AllButtons
            hoverEnabled: true
            onPressed: {
                if (ed.bpmCardDeck !== "") ed.closeBpmCard();
                else if (ed.helpOpen) ed.setHelpOpen(false);
            }
        }
    }

    // Vertically scrollable workspace for short/narrow windows
    Flickable {
        id: pageScroll
        anchors.fill: parent
        contentWidth: width
        contentHeight: Math.max(height, root.contentMinH)
        boundsBehavior: Flickable.StopAtBounds
        interactive: contentHeight > height + 2
        clip: true

        Item {
            width: pageScroll.width
            height: pageScroll.contentHeight

            // Header bar (y=10, h=48)
            MixEditorHeader {
                id: header
                ed: ed
                x: root.padH
                y: 10
                width: Math.max(200, parent.width - root.padH * 2)
                height: MusicStyle.mixToolbarHeight
            }

            // Two-track stage (y=68)
            MixEditorStage {
                id: stage
                ed: ed
                x: root.padH
                y: root.stageTop
                width: Math.max(200, parent.width - root.padH * 2)
                height: root.stageH
                opacity: (!ed.loading && ed.loadError === "" && ed.draft !== null) ? 1.0 : 0.35
                Behavior on opacity {
                    enabled: MusicStyle.animate
                    NumberAnimation { duration: MusicStyle.motionFast.duration }
                }
            }

            // Slot: Tool row (P4B MixEditorTools.qml)
            Item {
                id: toolRow
                objectName: "toolRow"
                x: root.padH
                y: root.toolRowY
                width: Math.max(200, parent.width - root.padH * 2)
                height: tools.implicitHeight
                MixEditorTools {
                    id: tools
                    anchors.fill: parent
                    ed: ed
                }
            }

            // Slot: Active tool panel (P4B MixEditorPanel.qml)
            Item {
                id: panel
                objectName: "panel"
                x: root.padH
                y: root.panelY
                width: Math.max(200, parent.width - root.padH * 2)
                height: root.panelH
                MixEditorPanel {
                    id: toolPanel
                    anchors.fill: parent
                    ed: ed
                }
            }

            // Slot: Styles strip (P4B MixEditorStyles.qml) — slides down & fades in expanded mode
            Item {
                id: styles
                objectName: "styles"
                x: root.padH
                y: ed.expanded ? (root.stylesY + 60) : root.stylesY
                width: Math.max(200, parent.width - root.padH * 2)
                height: 80
                opacity: ed.expanded ? 0.0 : 1.0
                visible: opacity > 0.01
                Behavior on y {
                    enabled: MusicStyle.animate
                    NumberAnimation {
                        duration: MusicStyle.motion.duration
                        easing.type: Easing.BezierSpline
                        easing.bezierCurve: MusicStyle.motion.bezierCurve
                    }
                }
                Behavior on opacity {
                    enabled: MusicStyle.animate
                    NumberAnimation { duration: MusicStyle.motionFast.duration }
                }
                MixEditorStyles {
                    anchors.fill: parent
                    ed: ed
                }
            }
        }
    }

    // Loading state overlay
    Rectangle {
        visible: ed.loading
        anchors.centerIn: parent
        width: 240
        height: 88
        radius: MusicStyle.radiusLarge
        color: MusicStyle.colSurfaceHigh

        Column {
            anchors.centerIn: parent
            spacing: 8
            MusicIcon {
                anchors.horizontalCenter: parent.horizontalCenter
                symbol: "hourglass_top"
                size: 24
                filled: MusicStyle.mixIconFilled
                color: MusicStyle.colPrimary
            }
            MusicText {
                text: Translation.tr("Loading transition…")
                font.pixelSize: 14
                font.weight: 600
                color: MusicStyle.colOnSurface
            }
        }
    }

    // Load error overlay
    Rectangle {
        visible: !ed.loading && ed.loadError !== ""
        anchors.centerIn: parent
        width: Math.min(380, parent.width - 36)
        height: errCol.implicitHeight + 40
        radius: MusicStyle.radiusLarge
        color: MusicStyle.colErrorContainer

        ColumnLayout {
            id: errCol
            anchors.fill: parent
            anchors.margins: 20
            spacing: 12

            RowLayout {
                spacing: 8
                MusicIcon {
                    symbol: "error"
                    size: 22
                    filled: MusicStyle.mixIconFilled
                    color: MusicStyle.colError
                }
                MusicText {
                    Layout.fillWidth: true
                    text: Translation.tr("Could not load transition")
                    font.pixelSize: 16
                    font.weight: 700
                    color: MusicStyle.colOnSurface
                }
            }

            MusicText {
                Layout.fillWidth: true
                text: ed.loadError
                font.pixelSize: 13
                color: MusicStyle.colSubtext
                wrapMode: Text.WordWrap
            }

            RowLayout {
                Layout.alignment: Qt.AlignRight
                spacing: 8
                MusicButton {
                    kind: "tonal"
                    label: Translation.tr("Close")
                    onClicked: ed.discardAndClose()
                }
                MusicButton {
                    kind: "primary"
                    label: Translation.tr("Retry")
                    onClicked: ed.session.load(false)
                }
            }
        }
    }

    // BPM Card popover anchored next to the selected deck card over the stage
    Item {
        visible: bpmPop.opacity > 0.01
        anchors.fill: parent
        z: 10

        MouseArea {
            anchors.fill: parent
            enabled: bpmPop.shown
            onClicked: ed.closeBpmCard()
        }

        RectangularShadow {
            anchors.fill: bpmPop
            visible: bpmPop.visible
            opacity: bpmPop.opacity
            scale: bpmPop.scale
            transformOrigin: bpmPop.transformOrigin
            radius: bpmPop.radius
            blur: 32
            offset.y: 12
            color: MusicStyle.mixShadow
        }

        Rectangle {
            id: bpmPop
            readonly property bool shown: ed.bpmCardDeck !== ""
            // Kept while it fades out, so the card does not jump to the other song.
            property bool isA: true
            Component.onCompleted: if (shown) isA = ed.bpmCardDeck === "A"
            Connections {
                target: ed
                function onBpmCardDeckChanged() { if (bpmPop.shown) bpmPop.isA = ed.bpmCardDeck === "A"; }
            }
            transformOrigin: Item.TopLeft
            opacity: shown ? 1 : 0
            scale: shown ? 1 : 0.92
            Behavior on opacity {
                enabled: MusicStyle.animate
                NumberAnimation { duration: MusicStyle.motionFast.duration; easing.type: Easing.OutCubic }
            }
            Behavior on scale {
                enabled: MusicStyle.animate
                NumberAnimation {
                    duration: MusicStyle.motionEnter.duration
                    easing.type: Easing.BezierSpline
                    easing.bezierCurve: MusicStyle.motionEnter.bezierCurve
                }
            }
            readonly property real laneH: stage.laneH
            x: Math.min(parent.width - width - 18, root.padH + (root.narrow ? 12 : 212))
            y: Math.min(parent.height - height - 18, root.stageTop + (isA ? 16 : (laneH + 34 - 40)))
            width: Math.min(320, parent.width - 36)
            height: bpmCardWrap.implicitHeight + 32
            radius: 28
            color: MusicStyle.colSurfaceHigh

            MouseArea { anchors.fill: parent } // swallow clicks inside card

            ColumnLayout {
                id: bpmCardWrap
                anchors.fill: parent
                anchors.margins: 16
                spacing: 0

                MixBpmCard {
                    Layout.fillWidth: true
                    track: bpmPop.isA ? ed.fromTrack : ed.toTrack
                    bpm: bpmPop.isA ? ed.baseBpmA : ed.baseBpmB
                    camelot: String(bpmPop.isA ? (ed.analysisA?.camelot || ed.fromTrack?.camelot || "") : (ed.analysisB?.camelot || ed.toTrack?.camelot || ""))
                    liveCommit: false
                    onBpmChangedTo: nextBpm => ed.overrideBpm(bpmPop.isA ? "A" : "B", nextBpm)
                    onCloseRequested: ed.closeBpmCard()
                }
            }
        }
    }

    // Floating help card
    RectangularShadow {
        z: 11
        anchors.fill: helpCard
        visible: helpCard.visible
        opacity: helpCard.opacity
        scale: helpCard.scale
        transformOrigin: Item.TopRight
        radius: helpCard.radius
        blur: 32
        offset.y: 12
        color: MusicStyle.mixShadow
    }

    MixEditorHelpCard {
        id: helpCard
        z: 12
        open: ed.helpOpen
        anchors.top: parent.top
        anchors.topMargin: 72
        anchors.right: parent.right
        anchors.rightMargin: 12
        height: Math.min(716, parent.height - 84)
        width: Math.min(440, parent.width - 24)
        onCloseRequested: ed.setHelpOpen(false)
    }

    // Unsaved changes confirmation dialog
    MusicDialog {
        id: discardDialog
        z: 20
        spec: ed.confirmDiscardOpen ? ({
            title: Translation.tr("Discard changes?"),
            body: Translation.tr("You have unsaved changes in this transition. Discard them and leave?"),
            icon: "warning",
            danger: true,
            action: Translation.tr("Discard"),
            actionIcon: "delete",
            run: () => ed.discardAndClose()
        }) : null
        onOpenChanged: if (!open && ed.confirmDiscardOpen) ed.cancelDiscard()
    }
}
