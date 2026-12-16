import QtQuick
import QtQuick.Layouts
import Quickshell.Widgets
import qs.modules.common
import qs.modules.common.widgets
import qs.services
import qs.camera
import qs.camera.components

/**
 * Bottom-center floating dock (§6.7):
 *   1. CameraFilterStrip (when filterStripOpen & not short viewfinder)
 *   2. CamModeGroup Photo | Video (fades out while recording)
 *   3. Row (spacing 40): last-capture 56px thumb · 88px CamShutter · 56px switch camera
 */
ColumnLayout {
    id: root

    property var store: null
    property Item previewSource: null
    property bool allowFilterStrip: true
    property real maxStripWidth: 640

    spacing: CameraStyle.dockStackGap

    // 1. Floating filter strip
    CameraFilterStrip {
        id: filterStrip
        Layout.alignment: Qt.AlignHCenter
        store: root.store
        previewSource: root.previewSource
        maxWidth: root.maxStripWidth
        readonly property bool shown: root.allowFilterStrip && root.store && root.store.filterStripOpen
        visible: opacity > 0.01
        opacity: shown ? 1 : 0
        transform: Translate {
            y: filterStrip.shown ? 0 : 8
            Behavior on y {
                enabled: !CameraStyle.reducedMotion
                animation: CameraStyle.motionFast.numberAnimation.createObject(this)
            }
        }
        Behavior on opacity {
            enabled: !CameraStyle.reducedMotion
            animation: CameraStyle.motionFast.numberAnimation.createObject(this)
        }
    }

    // 2. Photo | Video segmented mode group
    CamModeGroup {
        id: modeGroup
        Layout.alignment: Qt.AlignHCenter
        mode: root.store ? root.store.mode : "photo"
        readonly property bool shown: !(root.store && root.store.recording)
        visible: opacity > 0.01
        opacity: shown ? 1 : 0
        enabled: shown
        Behavior on opacity {
            enabled: !CameraStyle.reducedMotion
            animation: CameraStyle.motionFast.numberAnimation.createObject(this)
        }
        onModeSelected: m => { if (root.store) root.store.setMode(m); }
    }

    // 3. Thumb · Shutter · Switch camera
    RowLayout {
        Layout.alignment: Qt.AlignHCenter
        spacing: CameraStyle.dockGap

        // Last capture thumbnail (56px hi circle, 4px padding, 48px circular image)
        RippleButton {
            id: thumbBtn
            readonly property bool hasShot: root.store && root.store.lastSavedPath.length > 0
            Layout.alignment: Qt.AlignVCenter
            focusPolicy: Qt.NoFocus
            leftPadding: 0; rightPadding: 0; topPadding: 0; bottomPadding: 0
            implicitWidth: CameraStyle.dockSide
            implicitHeight: CameraStyle.dockSide
            buttonRadius: CameraStyle.pill(CameraStyle.dockSide)
            buttonRadiusPressed: CameraStyle.radiusSmall
            colBackground: CameraStyle.colSurfaceHigh
            colBackgroundHover: CameraStyle.colSurfaceHighHover
            colRipple: CameraStyle.colSurfaceHighActive
            scale: down ? 0.95 : 1.0

            Behavior on scale {
                enabled: !CameraStyle.reducedMotion
                animation: CameraStyle.motionSpatial.numberAnimation.createObject(this)
            }

            contentItem: Item {
                ClippingRectangle {
                    anchors.centerIn: parent
                    width: CameraStyle.dockSide - 8
                    height: CameraStyle.dockSide - 8
                    radius: width / 2
                    color: CameraStyle.colSurfaceHighest

                    Image {
                        anchors.fill: parent
                        visible: thumbBtn.hasShot && !(root.store && root.store.lastSavedIsVideo)
                        source: visible ? ("file://" + root.store.lastSavedPath) : ""
                        fillMode: Image.PreserveAspectCrop
                        asynchronous: true
                        cache: false
                    }

                    MaterialSymbol {
                        anchors.centerIn: parent
                        visible: !thumbBtn.hasShot || (root.store && root.store.lastSavedIsVideo)
                        text: (root.store && root.store.lastSavedIsVideo) ? "videocam" : "photo_library"
                        iconSize: CameraStyle.buttonIcon
                        color: CameraStyle.colOnSurfaceVariant
                    }
                }
            }

            onClicked: {
                if (root.store)
                    root.store.openGallery();
            }

            StyledToolTip {
                text: Translation.tr("Open Gallery")
                extraVisibleCondition: thumbBtn.hovered
            }
        }

        // Primary 88px shutter
        CamShutter {
            Layout.alignment: Qt.AlignVCenter
            mode: root.store ? root.store.mode : "photo"
            recording: root.store ? root.store.recording : false
            counting: root.store ? root.store.countdownActive : false
            badgeText: root.store ? root.store.shutterBadge : ""
            enabled: root.store && root.store.status === "active"
                && !root.store.captureBusy
                && (root.store.mode === "photo" ? !root.store.recording : true)
            onClicked: if (root.store) root.store.shutter()
        }

        // Switch camera (56px hi circle, cameraswitch 24)
        CamIconButton {
            Layout.alignment: Qt.AlignVCenter
            symbol: "cameraswitch"
            variant: "onHi"
            size: CameraStyle.dockSide
            iconSize: CameraStyle.dockSideIcon
            enabled: root.store && root.store.devices.length > 1 && !root.store.recording
            tooltip: Translation.tr("Switch camera")
            onClicked: if (root.store) root.store.cycleDevice()
        }
    }
}
