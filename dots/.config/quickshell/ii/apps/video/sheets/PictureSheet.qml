pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Layouts
import qs.modules.common.video
import qs.modules.common.widgets
import qs.services
import qs.video

StyledFlickable {
    id: root

    property var session: null

    readonly property var engine: root.session ? root.session.engine : null
    readonly property var caps: root.session ? root.session.caps : ({})
    readonly property bool hasPictureCap: Boolean(root.caps.picture)
    readonly property bool hasZoomCap: Boolean(root.caps.zoom)
    readonly property bool hasHwdecCap: Boolean(root.caps.hwdec)
    readonly property string hwdecCurrent: (root.engine && root.engine.hwdecCurrent) ? String(root.engine.hwdecCurrent) : ""

    readonly property var fillModes: [
        { id: "fit", label: Translation.tr("Fit") },
        { id: "fill", label: Translation.tr("Fill") },
        { id: "stretch", label: Translation.tr("Stretch") },
        { id: "original", label: Translation.tr("Original") }
    ]
    readonly property var aspects: [
        { value: "", label: Translation.tr("Auto") },
        { value: "16:9", label: "16:9" },
        { value: "4:3", label: "4:3" },
        { value: "21:9", label: "21:9" },
        { value: "1:1", label: "1:1" }
    ]
    readonly property var rotations: [
        { value: 0, label: "0°" },
        { value: 90, label: "90°" },
        { value: 180, label: "180°" },
        { value: 270, label: "270°" }
    ]
    readonly property var hwdecModes: [
        { id: "auto", label: Translation.tr("Auto") },
        { id: "no", label: Translation.tr("Software") }
    ]

    contentHeight: bodyCol.implicitHeight + 16
    clip: true

    ColumnLayout {
        id: bodyCol
        width: root.width
        spacing: 8

        SheetRow {
            visible: !root.hasPictureCap
            Layout.fillWidth: true
            iconName: "info"
            iconShape: MaterialShape.Shape.SoftBurst
            caption: Translation.tr("Limited controls")
            valueText: Translation.tr("The libmpv engine is needed for picture adjustments.")
            wrapValue: true
        }

        // Fill mode
        StyledText {
            text: Translation.tr("Fill mode")
            font.family: VideoStyle.family
            font.pixelSize: 12
            font.variableAxes: VideoStyle.axesStrong
            color: VideoStyle.colSubtext
        }
        SheetSegmented {
            Layout.fillWidth: true
            options: root.fillModes
            currentValue: root.engine ? String(root.engine.fillMode) : String(VideoStore.opt("fillMode"))
            onSelected: v => {
                if (root.engine) root.engine.fillMode = String(v);
                VideoStore.set("fillMode", String(v));
            }
        }

        // Aspect ratio
        StyledText {
            visible: root.hasPictureCap
            text: Translation.tr("Aspect ratio")
            font.family: VideoStyle.family
            font.pixelSize: 12
            font.variableAxes: VideoStyle.axesStrong
            color: VideoStyle.colSubtext
        }
        SheetSegmented {
            visible: root.hasPictureCap
            Layout.fillWidth: true
            options: root.aspects
            currentValue: root.engine ? String(root.engine.aspect || "") : ""
            onSelected: v => { if (root.engine) root.engine.aspect = String(v); }
        }

        // Rotation
        StyledText {
            visible: root.hasPictureCap
            text: Translation.tr("Rotation")
            font.family: VideoStyle.family
            font.pixelSize: 12
            font.variableAxes: VideoStyle.axesStrong
            color: VideoStyle.colSubtext
        }
        SheetSegmented {
            visible: root.hasPictureCap
            Layout.fillWidth: true
            options: root.rotations
            currentValue: root.engine ? Number(root.engine.rotation90 || 0) : 0
            onSelected: v => { if (root.engine) root.engine.rotation90 = Number(v); }
        }

        // Zoom
        SheetSlider {
            visible: root.hasZoomCap
            Layout.fillWidth: true
            iconName: "zoom_in"
            label: Translation.tr("Zoom")
            from: -1
            to: 2
            stepSize: 0.05
            defaultValue: 0
            value: root.engine ? Number(root.engine.zoom || 0) : 0
            valueText: Math.pow(2, value).toFixed(2) + "×"
            onValueEdited: v => { if (root.engine) root.engine.zoom = v; }
            onResetRequested: {
                if (!root.engine)
                    return;
                root.engine.zoom = 0;
                root.engine.panX = 0;
                root.engine.panY = 0;
            }
        }

        // Colour adjustments
        SheetSlider {
            visible: root.hasPictureCap
            Layout.fillWidth: true
            iconName: "brightness_6"
            label: Translation.tr("Brightness")
            from: -100
            to: 100
            stepSize: 1
            defaultValue: 0
            value: root.engine ? Number(root.engine.brightness || 0) : 0
            onValueEdited: v => { if (root.engine) root.engine.brightness = v; }
            onResetRequested: if (root.engine) root.engine.brightness = 0
        }

        SheetSlider {
            visible: root.hasPictureCap
            Layout.fillWidth: true
            iconName: "contrast"
            label: Translation.tr("Contrast")
            from: -100
            to: 100
            stepSize: 1
            defaultValue: 0
            value: root.engine ? Number(root.engine.contrast || 0) : 0
            onValueEdited: v => { if (root.engine) root.engine.contrast = v; }
            onResetRequested: if (root.engine) root.engine.contrast = 0
        }

        SheetSlider {
            visible: root.hasPictureCap
            Layout.fillWidth: true
            iconName: "palette"
            label: Translation.tr("Saturation")
            from: -100
            to: 100
            stepSize: 1
            defaultValue: 0
            value: root.engine ? Number(root.engine.saturation || 0) : 0
            onValueEdited: v => { if (root.engine) root.engine.saturation = v; }
            onResetRequested: if (root.engine) root.engine.saturation = 0
        }

        SheetSlider {
            visible: root.hasPictureCap
            Layout.fillWidth: true
            iconName: "tonality"
            label: Translation.tr("Gamma")
            from: -100
            to: 100
            stepSize: 1
            defaultValue: 0
            value: root.engine ? Number(root.engine.gamma || 0) : 0
            onValueEdited: v => { if (root.engine) root.engine.gamma = v; }
            onResetRequested: if (root.engine) root.engine.gamma = 0
        }

        SheetRow {
            visible: root.hasPictureCap
            Layout.fillWidth: true
            clickable: true
            iconName: "restart_alt"
            valueText: Translation.tr("Reset all picture adjustments")
            onClicked: if (root.engine) root.engine.resetPicture()
        }

        SheetToggle {
            visible: Boolean(root.caps.deinterlace)
            Layout.fillWidth: true
            iconName: "blur_linear"
            label: Translation.tr("Deinterlace")
            active: root.engine ? Boolean(root.engine.deinterlace) : false
            onValueToggled: on => { if (root.engine) root.engine.deinterlace = on; }
        }

        // Hardware decoding
        StyledText {
            visible: root.hasHwdecCap
            text: Translation.tr("Hardware decoding")
            font.family: VideoStyle.family
            font.pixelSize: 12
            font.variableAxes: VideoStyle.axesStrong
            color: VideoStyle.colSubtext
        }
        SheetSegmented {
            visible: root.hasHwdecCap
            Layout.fillWidth: true
            options: root.hwdecModes
            currentValue: String(VideoStore.opt("hwdec") || "auto")
            onSelected: v => {
                if (root.engine) root.engine.hwdec = String(v);
                VideoStore.set("hwdec", String(v));
            }
        }
        StyledText {
            visible: root.hasHwdecCap && root.hwdecCurrent.length > 0
            text: Translation.tr("Active decoder: %1").arg(root.session ? root.session.decoderLabel(root.hwdecCurrent) : root.hwdecCurrent)
            font.family: VideoStyle.family
            font.pixelSize: 11
            color: VideoStyle.colSubtext
        }
    }
}
