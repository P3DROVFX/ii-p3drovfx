import QtQuick
import QtQuick.Layouts
import qs.modules.common
import qs.modules.common.widgets
import qs.services
import qs.camera
import qs.camera.components

/**
 * Side settings sheet (width 400, colSurfaceHigh, radius 32, padding 18, spacing 12)
 * faithfully implementing SettingsSheet.dc.html & IMPLEMENTATION_PLAN.md §6.10.
 */
Rectangle {
    id: root

    property var store: null
    property Item previewSource: null

    radius: CameraStyle.radiusExtraLarge
    color: CameraStyle.colSurfaceHigh

    ColumnLayout {
        anchors.fill: parent
        anchors.margins: CameraStyle.sheetPadding
        spacing: 12

        // ── Header ──────────────────────────────────────────────────────
        RowLayout {
            Layout.fillWidth: true
            spacing: 12

            Item {
                Layout.alignment: Qt.AlignVCenter
                implicitWidth: CameraStyle.headerShape
                implicitHeight: CameraStyle.headerShape

                MaterialShape {
                    id: hdrShape
                    anchors.centerIn: parent
                    implicitSize: CameraStyle.headerShape
                    shape: MaterialShape.Shape.Cookie9Sided
                    color: CameraStyle.colPrimary
                }

                MaterialSymbol {
                    anchors.centerIn: hdrShape
                    text: "tune"
                    iconSize: CameraStyle.dockSideIcon
                    fill: 1
                    color: CameraStyle.colOnPrimary
                }
            }

            ColumnLayout {
                Layout.fillWidth: true
                Layout.alignment: Qt.AlignVCenter
                spacing: 0

                StyledText {
                    Layout.fillWidth: true
                    text: Translation.tr("Camera Settings")
                    font.family: CameraStyle.fontTitle
                    font.pixelSize: CameraStyle.textSheetTitle
                    font.weight: Font.DemiBold
                    color: CameraStyle.colOnSurface
                    elide: Text.ElideRight
                }

                StyledText {
                    Layout.fillWidth: true
                    text: root.store ? root.store.sheetSubtitle : ""
                    font.family: CameraStyle.fontMain
                    font.pixelSize: CameraStyle.textCaption
                    font.weight: Font.Medium
                    color: CameraStyle.colSubtext
                    elide: Text.ElideRight
                }
            }

            CamIconButton {
                Layout.alignment: Qt.AlignVCenter
                symbol: "close"
                variant: "transparent"
                tooltip: Translation.tr("Close")
                onClicked: if (root.store) root.store.closeSheet()
            }
        }

        // ── Scrollable body ─────────────────────────────────────────────
        StyledFlickable {
            id: bodyFlick
            Layout.fillWidth: true
            Layout.fillHeight: true
            contentWidth: width
            contentHeight: bodyCol.implicitHeight
            clip: true

            ColumnLayout {
                id: bodyCol
                width: bodyFlick.width
                spacing: CameraStyle.sheetSectionGap

                // ── Section 1: Source ───────────────────────────────────
                ColumnLayout {
                    Layout.fillWidth: true
                    spacing: 8

                    StyledText {
                        Layout.fillWidth: true
                        Layout.leftMargin: 4
                        text: Translation.tr("Source")
                        font.family: CameraStyle.fontMain
                        font.pixelSize: CameraStyle.textSectionTitle
                        font.weight: Font.DemiBold
                        color: CameraStyle.colOnSurface
                    }

                    ColumnLayout {
                        Layout.fillWidth: true
                        spacing: 4
                        enabled: !(root.store && root.store.recording)
                        opacity: enabled ? 1 : 0.38

                        Repeater {
                            model: root.store ? root.store.sourceRows : []
                            delegate: CamDeviceRow {
                                required property var modelData
                                name: modelData.name
                                detail: modelData.detail
                                symbol: modelData.kind === "phone" ? "smartphone"
                                    : (modelData.kind === "builtin" ? "laptop" : "videocam")
                                shapeKind: modelData.kind === "phone" ? MaterialShape.Shape.Flower
                                    : (modelData.kind === "builtin" ? MaterialShape.Shape.Cookie6Sided : MaterialShape.Shape.Cookie7Sided)
                                selected: modelData.selected
                                away: modelData.away
                                onClicked: if (root.store && !modelData.away) root.store.selectDevice(modelData.id)
                            }
                        }
                    }

                    // Phone lens (shown when using ii-tools phone camera)
                    ColumnLayout {
                        Layout.fillWidth: true
                        Layout.topMargin: 4
                        spacing: 6
                        visible: root.store && root.store.isIiToolsPhoneCamera && root.store.phoneLenses.length > 0

                        StyledText {
                            Layout.fillWidth: true
                            Layout.leftMargin: 4
                            text: Translation.tr("Phone lens")
                            font.family: CameraStyle.fontMain
                            font.pixelSize: CameraStyle.textFormCaption
                            font.weight: Font.Bold
                            font.letterSpacing: 0.2
                            color: CameraStyle.colSubtext
                        }

                        RowLayout {
                            Layout.fillWidth: true
                            spacing: 8

                            Repeater {
                                model: root.store ? root.store.phoneLenses : []
                                delegate: CamChip {
                                    required property string modelData
                                    Layout.fillWidth: true
                                    showCheck: false
                                    symbol: modelData === "front" ? "camera_front"
                                        : (modelData === "wide" ? "panorama_wide_angle"
                                            : (modelData === "tele" ? "zoom_in" : "camera_rear"))
                                    label: modelData === "front" ? Translation.tr("Front")
                                        : (modelData === "main" ? Translation.tr("Main")
                                            : (modelData === "wide" ? Translation.tr("Wide")
                                                : (modelData === "tele" ? Translation.tr("Tele") : modelData)))
                                    selected: root.store && root.store.phoneLens === modelData
                                    onClicked: if (root.store) root.store.setPhoneLens(modelData)
                                }
                            }
                        }
                    }

                    // Resolution
                    ColumnLayout {
                        Layout.fillWidth: true
                        Layout.topMargin: 4
                        spacing: 6

                        StyledText {
                            Layout.fillWidth: true
                            Layout.leftMargin: 4
                            text: Translation.tr("Resolution")
                            font.family: CameraStyle.fontMain
                            font.pixelSize: CameraStyle.textFormCaption
                            font.weight: Font.Bold
                            font.letterSpacing: 0.2
                            color: CameraStyle.colSubtext
                        }

                        RowLayout {
                            Layout.fillWidth: true
                            spacing: 8
                            enabled: !(root.store && root.store.recording)

                            CamChip {
                                Layout.fillWidth: true
                                label: root.store && root.store.isIiToolsPhoneCamera ? "720p" : "720p · MJPG"
                                selected: root.store && root.store.resolution === "720p"
                                onClicked: if (root.store) root.store.setResolution("720p")
                            }

                            CamChip {
                                Layout.fillWidth: true
                                label: root.store && root.store.isIiToolsPhoneCamera ? "1080p" : "1080p · MJPG"
                                enabled: root.store && root.store.effectiveSupports1080p && !root.store.recording
                                selected: root.store && root.store.resolution === "1080p"
                                onClicked: if (root.store) root.store.setResolution("1080p")
                            }
                        }

                        StyledText {
                            Layout.fillWidth: true
                            Layout.leftMargin: 4
                            visible: root.store && !root.store.effectiveSupports1080p
                            wrapMode: Text.WordWrap
                            text: Translation.tr("1080p needs a camera that announces MJPG 1920×1080.")
                            font.family: CameraStyle.fontMain
                            font.pixelSize: CameraStyle.textCaption
                            font.weight: Font.Medium
                            color: CameraStyle.colSubtext
                        }
                    }

                    // Virtual webcam
                    ColumnLayout {
                        Layout.fillWidth: true
                        Layout.topMargin: 4
                        spacing: 6

                        CamToggleRow {
                            symbol: "cast"
                            shapeKind: MaterialShape.Shape.Cookie12Sided
                            caption: Translation.tr("Virtual webcam")
                            checked: root.store && root.store.virtualEnabled
                            enabled: root.store && (root.store.virtualEnabled || root.store.availableVirtualTargets.length > 0) && !root.store.recording
                            valueText: root.store && root.store.virtualEnabled
                                ? (Translation.tr("On") + " · " + root.store.virtualDeviceLabel)
                                : Translation.tr("Off")
                            onToggled: if (root.store) root.store.toggleVirtualWebcam()
                        }

                        RowLayout {
                            Layout.fillWidth: true
                            spacing: 6
                            visible: root.store && root.store.availableVirtualTargets.length > 1
                            Repeater {
                                model: root.store ? root.store.availableVirtualTargets : []
                                delegate: CamChip {
                                    required property var modelData
                                    Layout.fillWidth: true
                                    label: modelData.name + " · " + modelData.path.replace("/dev/", "")
                                    selected: root.store && root.store.virtualDevicePath === modelData.path
                                    onClicked: if (root.store) root.store.setVirtualDevice(modelData.path)
                                }
                            }
                        }

                        StyledText {
                            Layout.fillWidth: true
                            Layout.leftMargin: 4
                            wrapMode: Text.WordWrap
                            text: root.store && root.store.currentDeviceIsLoopback
                                ? Translation.tr("This phone camera is already a virtual webcam: other apps can open %1 directly.")
                                    .arg(root.store.devicePath(root.store.currentDevice) || "/dev/video2")
                                : Translation.tr("Shares the processed preview, filters included, as a webcam other apps can open.")
                            font.family: CameraStyle.fontMain
                            font.pixelSize: CameraStyle.textCaption
                            font.weight: Font.Medium
                            color: CameraStyle.colSubtext
                        }
                    }
                }

                // ── Section 2: Capture ──────────────────────────────────
                ColumnLayout {
                    Layout.fillWidth: true
                    spacing: 8

                    StyledText {
                        Layout.fillWidth: true
                        Layout.leftMargin: 4
                        text: Translation.tr("Capture")
                        font.family: CameraStyle.fontMain
                        font.pixelSize: CameraStyle.textSectionTitle
                        font.weight: Font.DemiBold
                        color: CameraStyle.colOnSurface
                    }

                    // Self-timer chips
                    ColumnLayout {
                        Layout.fillWidth: true
                        spacing: 6

                        StyledText {
                            Layout.fillWidth: true
                            Layout.leftMargin: 4
                            text: Translation.tr("Self-timer")
                            font.family: CameraStyle.fontMain
                            font.pixelSize: CameraStyle.textFormCaption
                            font.weight: Font.Bold
                            font.letterSpacing: 0.2
                            color: CameraStyle.colSubtext
                        }

                        RowLayout {
                            Layout.fillWidth: true
                            spacing: 8

                            Repeater {
                                model: [
                                    { value: 0, label: Translation.tr("Off") },
                                    { value: 3, label: "3 s" },
                                    { value: 5, label: "5 s" },
                                    { value: 10, label: "10 s" }
                                ]
                                delegate: CamChip {
                                    required property var modelData
                                    Layout.fillWidth: true
                                    label: modelData.label
                                    selected: root.store && root.store.countdown === modelData.value
                                    onClicked: if (root.store) root.store.setCountdown(modelData.value)
                                }
                            }
                        }
                    }

                    // Burst toggle + indented count chips (3 / 5 / 10)
                    ColumnLayout {
                        Layout.fillWidth: true
                        spacing: 6

                        CamToggleRow {
                            symbol: "burst_mode"
                            shapeKind: MaterialShape.Shape.Sunny
                            caption: Translation.tr("Burst")
                            checked: root.store && root.store.burst
                            valueText: checked
                                ? Translation.tr("%1 photos per shot").arg(root.store.burstCount)
                                : Translation.tr("Off")
                            onToggled: if (root.store) root.store.toggleBurst()
                        }

                        RowLayout {
                            visible: root.store && root.store.burst
                            Layout.fillWidth: true
                            Layout.leftMargin: CameraStyle.burstCountIndent
                            spacing: 8

                            Repeater {
                                model: [3, 5, 10]
                                delegate: CamChip {
                                    required property int modelData
                                    Layout.minimumWidth: CameraStyle.burstCountMinWidth
                                    label: String(modelData)
                                    selected: root.store && root.store.burstCount === modelData
                                    onClicked: if (root.store) root.store.setBurstCount(modelData)
                                }
                            }
                        }
                    }

                    // Composition grid
                    CamToggleRow {
                        symbol: (root.store && root.store.grid) ? "grid_on" : "grid_off"
                        shapeKind: MaterialShape.Shape.Clover4Leaf
                        caption: Translation.tr("Composition grid")
                        checked: root.store && root.store.grid
                        valueText: checked ? Translation.tr("Rule of thirds") : Translation.tr("Off")
                        onToggled: if (root.store) root.store.toggleGrid()
                    }

                    // Mirror
                    CamToggleRow {
                        symbol: "flip"
                        shapeKind: MaterialShape.Shape.Cookie7Sided
                        caption: Translation.tr("Mirror")
                        checked: root.store && root.store.mirror
                        valueText: checked ? Translation.tr("On · flipped like a mirror") : Translation.tr("Off")
                        onToggled: if (root.store) root.store.toggleMirror()
                    }
                }

                // ── Section 3: Image ────────────────────────────────────
                ColumnLayout {
                    Layout.fillWidth: true
                    spacing: 8

                    StyledText {
                        Layout.fillWidth: true
                        Layout.leftMargin: 4
                        text: Translation.tr("Image")
                        font.family: CameraStyle.fontMain
                        font.pixelSize: CameraStyle.textSectionTitle
                        font.weight: Font.DemiBold
                        color: CameraStyle.colOnSurface
                    }

                    CamZoomSlider {
                        zoom: root.store ? root.store.zoom : 1.0
                        onZoomChangedRequested: v => { if (root.store) root.store.setZoom(v); }
                    }

                    // Filter 4-column grid
                    ColumnLayout {
                        Layout.fillWidth: true
                        Layout.topMargin: 4
                        spacing: 6

                        StyledText {
                            Layout.fillWidth: true
                            Layout.leftMargin: 4
                            text: Translation.tr("Filter")
                            font.family: CameraStyle.fontMain
                            font.pixelSize: CameraStyle.textFormCaption
                            font.weight: Font.Bold
                            font.letterSpacing: 0.2
                            color: CameraStyle.colSubtext
                        }

                        GridLayout {
                            Layout.fillWidth: true
                            columns: 4
                            columnSpacing: 8
                            rowSpacing: 8

                            Repeater {
                                model: root.store ? root.store.filterPresets : []
                                delegate: CamFilterTile {
                                    required property var modelData
                                    Layout.fillWidth: true
                                    preset: modelData
                                    inSheet: true
                                    previewSource: root.previewSource
                                    selected: root.store && root.store.filter === modelData.id
                                    onClicked: if (root.store) root.store.setFilter(modelData.id)
                                }
                            }
                        }

                        StyledText {
                            Layout.fillWidth: true
                            Layout.leftMargin: 4
                            wrapMode: Text.WordWrap
                            text: Translation.tr("Filters grade the live preview shader.")
                            font.family: CameraStyle.fontMain
                            font.pixelSize: CameraStyle.textCaption
                            font.weight: Font.Medium
                            color: CameraStyle.colSubtext
                        }
                    }
                }
            }
        }

        // ── Fixed footer ────────────────────────────────────────────────
        ColumnLayout {
            Layout.fillWidth: true
            spacing: 8

            CamButton {
                Layout.fillWidth: true
                fixedHeight: CameraStyle.resetHeight
                symbol: "restart_alt"
                label: Translation.tr("Reset to Defaults")
                variant: "outline"
                danger: true
                enabled: !(root.store && root.store.recording)
                onClicked: if (root.store) root.store.resetDefaults()
            }

            CamButton {
                Layout.fillWidth: true
                fixedHeight: CameraStyle.doneHeight
                textSize: CameraStyle.textValue
                symbol: "check"
                symbolFilled: true
                label: Translation.tr("Done")
                variant: "filled"
                onClicked: if (root.store) root.store.closeSheet()
            }
        }
    }
}
