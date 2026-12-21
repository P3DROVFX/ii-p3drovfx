import QtQuick
import QtQuick.Layouts
import QtQuick.Effects
import QtMultimedia
import Quickshell.Widgets
import qs.modules.common
import qs.modules.common.widgets
import qs.services
import qs.camera
import qs.camera.components

/**
 * Viewfinder pane (§6.2, §6.9, §6.12):
 * ClippingRectangle radius 32 on colViewfinder. Holds both VideoOutputs (native Camera
 * and MediaPlayer fallback), MultiEffect filter, contentRect-aligned grid, flash,
 * floating QuickBar / InfoPills / ZoomPill / REC / toast / countdown / Dock, and empty/error states.
 */
ClippingRectangle {
    id: root

    property var store: null

    readonly property alias cameraVideoOutput: preview
    readonly property alias playerVideoOutput: playerPreview
    readonly property alias captureTarget: previewFrame
    readonly property Item activeVideoItem: (root.store && root.store.previewMode === "player") ? playerPreview : preview
    readonly property bool hasCamera: root.store && root.store.status !== "noCamera"
    readonly property bool shortViewfinder: root.height < CameraStyle.shortViewfinderBreakpoint

    radius: CameraStyle.radiusExtraLarge
    color: CameraStyle.colViewfinder

    // ── Video stage (mirror + zoom + filter shader) ─────────────────────
    Item {
        id: previewFrame
        anchors.fill: parent
        visible: root.hasCamera
        clip: true

        Item {
            id: previewStage
            anchors.fill: parent
            transform: Scale {
                origin.x: previewStage.width / 2
                origin.y: previewStage.height / 2
                xScale: (root.store && root.store.mirror ? -1 : 1) * (root.store ? root.store.zoom : 1.0)
                yScale: root.store ? root.store.zoom : 1.0
            }

            VideoOutput {
                id: preview
                anchors.fill: parent
                fillMode: VideoOutput.PreserveAspectFit
                visible: root.store && root.store.previewMode === "camera" && root.store.filter === "none"
            }

            VideoOutput {
                id: playerPreview
                anchors.fill: parent
                fillMode: VideoOutput.PreserveAspectFit
                visible: root.store && root.store.previewMode === "player" && root.store.filter === "none"
            }

            MultiEffect {
                id: previewFilter
                anchors.fill: parent
                visible: root.store && root.store.filter !== "none"
                source: (root.store && root.store.previewMode === "player") ? playerPreview : preview
                brightness: root.store ? root.store.activeFilter.brightness : 0.0
                contrast: root.store ? root.store.activeFilter.contrast : 0.0
                saturation: root.store ? root.store.activeFilter.saturation : 0.0
                colorization: root.store ? root.store.activeFilter.colorization : 0.0
                colorizationColor: root.store ? root.store.activeFilter.tint : CameraStyle.colFlash
            }
        }

        // Ctrl + wheel over viewfinder: ±0.1 continuous zoom (§6.5)
        WheelHandler {
            acceptedModifiers: Qt.ControlModifier
            onWheel: event => {
                if (!root.store || event.angleDelta.y === 0)
                    return;
                root.store.zoomBy(event.angleDelta.y > 0 ? 0.1 : -0.1);
                event.accepted = true;
            }
        }
    }

    // ── Rule-of-thirds grid aligned to video contentRect (§6.2) ─────────
    Item {
        id: gridLayer
        visible: root.hasCamera && root.store && root.store.grid
        readonly property rect vidRect: {
            const vo = root.activeVideoItem;
            if (vo && vo.contentRect && vo.contentRect.width > 8 && vo.contentRect.height > 8)
                return vo.contentRect;
            return Qt.rect(0, 0, root.width, root.height);
        }
        x: vidRect.x
        y: vidRect.y
        width: vidRect.width
        height: vidRect.height

        Rectangle { x: Math.round(parent.width / 3); y: 0; width: 1; height: parent.height; color: CameraStyle.colGridLine }
        Rectangle { x: Math.round(parent.width * 2 / 3); y: 0; width: 1; height: parent.height; color: CameraStyle.colGridLine }
        Rectangle { x: 0; y: Math.round(parent.height / 3); width: parent.width; height: 1; color: CameraStyle.colGridLine }
        Rectangle { x: 0; y: Math.round(parent.height * 2 / 3); width: parent.width; height: 1; color: CameraStyle.colGridLine }
    }

    // ── Shutter flash (70% white for 160 ms, §6.9) ──────────────────────
    Rectangle {
        anchors.fill: parent
        visible: opacity > 0.01
        opacity: (root.store && root.store.flashActive) ? 0.7 : 0
        color: CameraStyle.colFlash
        Behavior on opacity {
            NumberAnimation { duration: CameraStyle.flashDurationMs; easing.type: Easing.OutQuad }
        }
    }

    // ── Floating controls (hidden when noCamera) ────────────────────────
    CameraQuickBar {
        visible: root.hasCamera
        anchors.top: parent.top
        anchors.left: parent.left
        anchors.topMargin: CameraStyle.overlayInset
        anchors.leftMargin: CameraStyle.overlayInset
        store: root.store
        compact: root.shortViewfinder
    }

    CameraInfoPills {
        visible: root.hasCamera
        anchors.top: parent.top
        anchors.right: parent.right
        anchors.topMargin: CameraStyle.overlayInset
        anchors.rightMargin: CameraStyle.overlayInset
        store: root.store
    }

    CameraZoomPill {
        visible: root.hasCamera
        anchors.right: parent.right
        anchors.verticalCenter: parent.verticalCenter
        anchors.rightMargin: CameraStyle.overlayInset
        store: root.store
    }

    // ── REC pill (top-center, §6.9) ─────────────────────────────────────
    Rectangle {
        id: recPill
        readonly property bool shown: root.hasCamera && root.store && root.store.recording
        visible: opacity > 0.01
        opacity: shown ? 1 : 0
        anchors.top: parent.top
        anchors.horizontalCenter: parent.horizontalCenter
        anchors.topMargin: CameraStyle.overlayInset
        height: CameraStyle.control
        width: recRow.implicitWidth + 14 + 18
        radius: CameraStyle.pill(CameraStyle.control)
        color: CameraStyle.colErrorContainer

        Behavior on opacity {
            enabled: !CameraStyle.reducedMotion
            animation: CameraStyle.motionFast.numberAnimation.createObject(this)
        }

        RowLayout {
            id: recRow
            anchors.centerIn: parent
            spacing: 8

            MaterialSymbol {
                Layout.alignment: Qt.AlignVCenter
                text: "fiber_manual_record"
                iconSize: CameraStyle.chipIcon
                fill: 1
                color: CameraStyle.colError
            }

            StyledText {
                Layout.alignment: Qt.AlignVCenter
                verticalAlignment: Text.AlignVCenter
                text: root.store ? root.store.elapsedText : "00:00"
                font.family: CameraStyle.fontNumbers
                font.pixelSize: CameraStyle.textValue
                font.weight: Font.Bold
                color: CameraStyle.colError
            }
        }
    }

    // ── Toast pill (top-center, §6.9) ───────────────────────────────────
    Rectangle {
        id: toastPill
        readonly property bool shown: root.hasCamera && root.store
            && root.store.snackMessage.length > 0 && !root.store.recording
        visible: opacity > 0.01
        opacity: shown ? 1 : 0
        anchors.top: parent.top
        anchors.horizontalCenter: parent.horizontalCenter
        anchors.topMargin: CameraStyle.overlayInset
        height: CameraStyle.control
        width: Math.min(root.width - 64, toastRow.implicitWidth + 14 + 18)
        radius: CameraStyle.pill(CameraStyle.control)
        color: CameraStyle.colSurfaceHigh

        Behavior on opacity {
            enabled: !CameraStyle.reducedMotion
            animation: CameraStyle.motionFast.numberAnimation.createObject(this)
        }

        RowLayout {
            id: toastRow
            anchors.centerIn: parent
            spacing: 8

            MaterialSymbol {
                Layout.alignment: Qt.AlignVCenter
                text: "check_circle"
                iconSize: CameraStyle.buttonIcon
                fill: 1
                color: CameraStyle.colPrimary
            }

            StyledText {
                Layout.alignment: Qt.AlignVCenter
                Layout.maximumWidth: root.width - 130
                verticalAlignment: Text.AlignVCenter
                elide: Text.ElideRight
                text: root.store ? root.store.snackMessage : ""
                font.family: CameraStyle.fontMain
                font.pixelSize: CameraStyle.textBody
                font.weight: Font.DemiBold
                color: CameraStyle.colOnSurface
            }
        }
    }

    // ── Countdown overlay (centerIn, §6.9) ──────────────────────────────
    ColumnLayout {
        visible: root.hasCamera && root.store && root.store.countdownActive
        anchors.centerIn: parent
        spacing: 16

        Item {
            Layout.alignment: Qt.AlignHCenter
            implicitWidth: CameraStyle.countdownShape
            implicitHeight: CameraStyle.countdownShape

            MaterialShape {
                id: cdShape
                anchors.centerIn: parent
                implicitSize: CameraStyle.countdownShape
                shape: MaterialShape.Shape.Cookie12Sided
                color: CameraStyle.colPrimaryContainer
            }

            StyledText {
                anchors.centerIn: cdShape
                text: root.store ? String(root.store.countdownRemaining) : ""
                font.family: CameraStyle.fontNumbers
                font.pixelSize: CameraStyle.textCountdown
                font.variableAxes: CameraStyle.axesDigitsBold
                color: CameraStyle.colOnPrimaryContainer
            }
        }

        Rectangle {
            Layout.alignment: Qt.AlignHCenter
            height: CameraStyle.countdownHintHeight
            width: cancelHint.implicitWidth + 32
            radius: CameraStyle.pill(CameraStyle.countdownHintHeight)
            color: CameraStyle.colSurfaceHigh

            StyledText {
                id: cancelHint
                anchors.centerIn: parent
                text: Translation.tr("Click the shutter to cancel")
                font.family: CameraStyle.fontMain
                font.pixelSize: CameraStyle.textCaption
                font.weight: Font.DemiBold
                color: CameraStyle.colOnSurface
            }
        }
    }

    // ── Bottom dock (bottom-center, §6.7) ───────────────────────────────
    CameraDock {
        visible: root.hasCamera && root.store && root.store.status !== "error"
        anchors.bottom: parent.bottom
        anchors.horizontalCenter: parent.horizontalCenter
        anchors.bottomMargin: CameraStyle.dockBottomInset
        store: root.store
        previewSource: root.activeVideoItem
        allowFilterStrip: !root.shortViewfinder
        maxStripWidth: Math.max(240, root.width - 32)
    }

    // ── Starting indicator ──────────────────────────────────────────────
    Rectangle {
        visible: root.hasCamera && root.store && root.store.status === "starting"
        anchors.centerIn: parent
        height: CameraStyle.control
        width: startRow.implicitWidth + 32
        radius: CameraStyle.pill(CameraStyle.control)
        color: CameraStyle.colSurfaceHigh

        RowLayout {
            id: startRow
            anchors.centerIn: parent
            spacing: 8

            MaterialSymbol {
                Layout.alignment: Qt.AlignVCenter
                text: "progress_activity"
                iconSize: CameraStyle.buttonIcon
                color: CameraStyle.colOnSurface
            }

            StyledText {
                Layout.alignment: Qt.AlignVCenter
                text: Translation.tr("Opening camera…")
                font.family: CameraStyle.fontMain
                font.pixelSize: CameraStyle.textBody
                font.weight: Font.Medium
                color: CameraStyle.colOnSurface
            }
        }
    }

    // ── Error overlay (busy / noSignal / generic) ───────────────────────
    Rectangle {
        visible: root.hasCamera && root.store && root.store.status === "error"
        anchors.centerIn: parent
        width: Math.min(root.width - 48, 440)
        height: errCol.implicitHeight + 44
        radius: CameraStyle.radiusExtraLarge
        color: CameraStyle.colSurfaceHigh

        ColumnLayout {
            id: errCol
            anchors.left: parent.left
            anchors.right: parent.right
            anchors.verticalCenter: parent.verticalCenter
            anchors.leftMargin: 24
            anchors.rightMargin: 24
            spacing: 12

            Item {
                Layout.alignment: Qt.AlignHCenter
                implicitWidth: 64
                implicitHeight: 64

                MaterialShape {
                    id: errShape
                    anchors.centerIn: parent
                    implicitSize: 64
                    shape: MaterialShape.Shape.SoftBurst
                    color: CameraStyle.colErrorContainer
                }

                MaterialSymbol {
                    anchors.centerIn: errShape
                    text: root.store && root.store.errorKind === "busy" ? "lock"
                        : (root.store && root.store.errorKind === "noSignal" ? "sensors_off" : "videocam_off")
                    iconSize: 28
                    color: CameraStyle.colOnErrorContainer
                }
            }

            StyledText {
                Layout.fillWidth: true
                horizontalAlignment: Text.AlignHCenter
                text: root.store && root.store.errorKind === "busy"
                    ? Translation.tr("Camera in use")
                    : (root.store && root.store.errorKind === "noSignal"
                        ? Translation.tr("No signal on virtual camera")
                        : Translation.tr("Could not open the camera"))
                font.family: CameraStyle.fontTitle
                font.pixelSize: CameraStyle.textSheetTitle
                font.weight: Font.DemiBold
                color: CameraStyle.colOnSurface
            }

            StyledText {
                Layout.fillWidth: true
                horizontalAlignment: Text.AlignHCenter
                visible: text.length > 0
                text: root.store ? root.store.errorMessage : ""
                wrapMode: Text.WordWrap
                font.family: CameraStyle.fontMain
                font.pixelSize: CameraStyle.textCaption
                font.weight: Font.Medium
                color: CameraStyle.colSubtext
            }

            RowLayout {
                Layout.alignment: Qt.AlignHCenter
                spacing: 8

                CamButton {
                    symbol: "refresh"
                    label: Translation.tr("Try again")
                    variant: "filled"
                    onClicked: if (root.store) root.store.retryPreview()
                }

                CamButton {
                    symbol: "tune"
                    label: Translation.tr("Camera Settings")
                    variant: "tonal"
                    onClicked: if (root.store) root.store.openSheet()
                }
            }
        }
    }

    // ── Empty state (no cameras, §6.11) ─────────────────────────────────
    CameraEmptyState {
        anchors.fill: parent
        visible: !root.hasCamera
        store: root.store
    }
}
