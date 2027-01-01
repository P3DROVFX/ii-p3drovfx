pragma ComponentBehavior: Bound

import qs.modules.common
import qs.modules.common.functions
import qs.modules.common.widgets
import qs.services
import QtQuick
import QtQuick.Layouts
import Quickshell
import Quickshell.Io
import Quickshell.Widgets

Item {
    id: root

    property string videoPath: ""
    property int transformOriginEdge: Item.TopLeft

    signal dismissed()
    signal editRequested()
    signal openFolderRequested()

    readonly property string cleanVideoPath: FileUtils.trimFileProtocol(root.videoPath || "")
    readonly property string fileName: {
        const clean = root.cleanVideoPath;
        const idx = clean.lastIndexOf("/");
        return idx >= 0 ? clean.slice(idx + 1) : clean;
    }

    property string previewPath: ""
    property string dragPreviewPath: ""
    property int previewRevision: 0
    property bool previewReady: false
    property string videoDurationText: ""
    property bool dragging: false

    readonly property url previewUrl: root.previewReady && root.previewPath !== ""
        ? Qt.resolvedUrl("file://" + root.previewPath + "?r=" + root.previewRevision)
        : ""

    readonly property bool isHovered: popupHoverHandler.hovered

    function _pathToFileUri(p: string): string {
        const parts = String(p ?? "").split("/");
        for (let i = 0; i < parts.length; i++)
            parts[i] = encodeURIComponent(parts[i]);
        return "file://" + parts.join("/");
    }

    function _formatDuration(seconds: real): string {
        if (!isFinite(seconds) || seconds <= 0)
            return "";
        const total = Math.round(seconds);
        const mins = Math.floor(total / 60);
        const secs = total % 60;
        return mins + ":" + (secs < 10 ? "0" + secs : String(secs));
    }

    function _refreshPreview(): void {
        root.previewReady = false;
        root.videoDurationText = "";
        previewProc.running = false;
        const src = root.cleanVideoPath;
        if (src === "") {
            root.previewPath = "";
            root.dragPreviewPath = "";
            return;
        }
        const outDir = FileUtils.trimFileProtocol(Directories.screenshotTemp);
        const outFile = `${outDir}/video-editor-popup-preview.jpg`;
        const dragFile = `${outDir}/video-editor-popup-drag.jpg`;
        root.previewPath = outFile;
        root.dragPreviewPath = dragFile;
        previewProc.targetPath = src;
        previewProc.outPath = outFile;
        const escDir = StringUtils.shellSingleQuoteEscape(outDir);
        const escSrc = StringUtils.shellSingleQuoteEscape(src);
        const escOut = StringUtils.shellSingleQuoteEscape(outFile);
        const escDrag = StringUtils.shellSingleQuoteEscape(dragFile);
        previewProc.command = [
            "bash", "-c",
            `mkdir -p '${escDir}' && `
            + `dur=$(ffprobe -v error -show_entries format=duration -of default=noprint_wrappers=1:nokey=1 '${escSrc}' 2>/dev/null | head -n 1); `
            + `if ! ffmpeg -v error -nostdin -y -ss 00:00:00.2 -i '${escSrc}' `
            + `-frames:v 1 -vf 'scale=640:640:force_original_aspect_ratio=decrease' -q:v 3 '${escOut}' `
            + `-frames:v 1 -vf 'scale=144:144:force_original_aspect_ratio=decrease' -q:v 4 '${escDrag}' 2>/dev/null || [ ! -s '${escOut}' ]; then `
            + `ffmpeg -v error -nostdin -y -i '${escSrc}' `
            + `-frames:v 1 -vf 'scale=640:640:force_original_aspect_ratio=decrease' -q:v 3 '${escOut}' `
            + `-frames:v 1 -vf 'scale=144:144:force_original_aspect_ratio=decrease' -q:v 4 '${escDrag}' 2>/dev/null; `
            + `fi; `
            + `printf '%s' "$dur"; `
            + `[ -s '${escOut}' ]`
        ];
        previewProc.running = true;
    }

    function startVideoDrag(): void {
        const src = root.cleanVideoPath;
        if (src === "" || root.dragging)
            return;
        const uri = root._pathToFileUri(src);
        root.dragging = true;
        dismissTimer.stop();
        try {
            nativeDragProxy.Drag.mimeData = {
                "text/uri-list": uri + "\r\n",
                "text/plain": src
            };
            nativeDragProxy.Drag.imageSource = root.previewReady && root.dragPreviewPath !== ""
                ? Qt.resolvedUrl("file://" + root.dragPreviewPath)
                : Quickshell.iconPath("video-x-generic", "text-x-generic");
            nativeDragProxy.Drag.proposedAction = Qt.CopyAction;
            nativeDragProxy.Drag.active = true;
            nativeDragProxy.Drag.startDrag(Qt.CopyAction);
        } finally {
            nativeDragProxy.Drag.active = false;
            nativeDragProxy.Drag.mimeData = ({});
            nativeDragProxy.Drag.imageSource = "";
            root.dragging = false;
            if (!root.isHovered)
                dismissTimer.restart();
        }
    }

    Item {
        id: nativeDragProxy
        width: 1
        height: 1
        visible: false
        Drag.dragType: Drag.None
        Drag.supportedActions: Qt.CopyAction
        Drag.proposedAction: Qt.CopyAction
        Drag.hotSpot.x: 16
        Drag.hotSpot.y: 16
    }

    Process {
        id: previewProc
        property string targetPath: ""
        property string outPath: ""
        property string durationRaw: ""

        stdout: StdioCollector {
            onStreamFinished: previewProc.durationRaw = String(text ?? "").trim()
        }

        onExited: (exitCode, exitStatus) => {
            if (previewProc.targetPath !== root.cleanVideoPath)
                return;
            const secs = parseFloat(previewProc.durationRaw);
            root.videoDurationText = root._formatDuration(secs);
            if (exitCode === 0) {
                root.previewRevision += 1;
                root.previewReady = true;
            }
        }
    }

    Timer {
        id: dismissTimer
        interval: 8000
        repeat: false
        running: !root.isHovered && !root.dragging
        onTriggered: root.dismissed()
    }

    onVideoPathChanged: {
        dismissTimer.restart();
        root._refreshPreview();
    }

    Component.onCompleted: {
        if (root.cleanVideoPath !== "")
            root._refreshPreview();
    }

    onIsHoveredChanged: {
        if (isHovered || root.dragging) dismissTimer.stop();
        else dismissTimer.restart();
    }

    property alias contentBackground: contentBackground
    property alias staticMaskTarget: staticMaskTarget

    property real popupWidth: 320
    property real padding: 20
    readonly property real surfaceMargin: Appearance.sizes.elevationMargin

    implicitWidth: popupWidth + 2 * root.surfaceMargin
    implicitHeight: contentLayout.implicitHeight + root.padding * 2 + 2 * root.surfaceMargin

    // Static, unscaled item for the window input mask to avoid coordinate bugs during entrance scale.
    Item {
        id: staticMaskTarget
        anchors {
            fill: parent
            margins: root.surfaceMargin
        }
    }

    StyledRectangularShadow {
        target: contentBackground
        opacity: contentBackground.opacity
    }

    Rectangle {
        id: contentBackground
        anchors {
            fill: parent
            margins: root.surfaceMargin
        }
        radius: Appearance.rounding.large
        color: Config.options.appearance.transparency.popups
            ? Appearance.colors.colLayer0
            : Appearance.m3colors.m3surfaceContainer

        opacity: Appearance.reducedMotion ? 1 : 0
        scale: Appearance.reducedMotion ? 1 : 0.85
        transformOrigin: root.transformOriginEdge

        Component.onCompleted: {
            if (!Appearance.reducedMotion)
                entranceAnim.start();
        }

        ParallelAnimation {
            id: entranceAnim
            NumberAnimation {
                target: contentBackground
                property: "opacity"
                from: 0
                to: 1
                duration: Appearance.animation.elementMoveEnter.duration
                easing.type: Easing.BezierSpline
                easing.bezierCurve: Appearance.animationCurves.emphasizedDecel
            }
            NumberAnimation {
                target: contentBackground
                property: "scale"
                from: 0.85
                to: 1
                duration: Appearance.animation.elementMove.duration
                easing.type: Easing.BezierSpline
                easing.bezierCurve: Appearance.animationCurves.expressiveDefaultSpatial
            }
        }

        // Prevent clicks inside the card from leaking to windows underneath.
        MouseArea {
            anchors.fill: parent
            onWheel: wheel => wheel.accepted = true
            onClicked: mouse => mouse.accepted = true
            onPressed: mouse => mouse.accepted = true
            onReleased: mouse => mouse.accepted = true
        }

        HoverHandler {
            id: popupHoverHandler
        }

        ColumnLayout {
            id: contentLayout
            anchors {
                left: parent.left
                right: parent.right
                top: parent.top
                margins: root.padding
            }
            spacing: 14

            // === HEADER ===
            RowLayout {
                Layout.fillWidth: true
                spacing: 8

                ColumnLayout {
                    Layout.fillWidth: true
                    spacing: 2

                    StyledText {
                        Layout.fillWidth: true
                        text: Translation.tr("Recording Finished")
                        font.family: Appearance.font.family.title
                        font.variableAxes: Appearance.font.variableAxes.titleRounded
                        font.pixelSize: Appearance.font.pixelSize.hugeass
                        font.weight: Font.Bold
                        color: Appearance.colors.colOnSurface
                        elide: Text.ElideRight
                    }

                    StyledText {
                        Layout.fillWidth: true
                        text: Translation.tr("Do you want to edit it?")
                        font.pixelSize: Appearance.font.pixelSize.normal
                        color: Appearance.colors.colPrimary
                        elide: Text.ElideRight
                    }
                }

                RippleButton {
                    Layout.alignment: Qt.AlignTop
                    implicitWidth: 34
                    implicitHeight: 34
                    padding: 0
                    buttonRadius: Appearance.rounding.full
                    colBackground: "transparent"
                    colBackgroundHover: Appearance.colors.colLayer2Hover
                    colBackgroundActive: Appearance.colors.colLayer2Active
                    onClicked: root.dismissed()

                    contentItem: Item {
                        MaterialSymbol {
                            anchors.centerIn: parent
                            text: "close"
                            iconSize: Appearance.font.pixelSize.larger
                            color: Appearance.colors.colOnSurfaceVariant
                        }
                    }
                }
            }

            // === VIDEO PREVIEW HERO (DRAGGABLE) ===
            Item {
                id: previewHero
                Layout.fillWidth: true
                Layout.preferredHeight: 164
                implicitHeight: 164

                ClippingRectangle {
                    id: previewCard
                    anchors.fill: parent
                    radius: Appearance.rounding.normal
                    color: Appearance.colors.colSurfaceContainerHighest

                    // Fallback shape while thumbnail is extracting or unavailable
                    Item {
                        anchors.fill: parent
                        visible: previewImage.status !== Image.Ready

                        MaterialShape {
                            id: heroShape
                            anchors.centerIn: parent
                            implicitSize: 136
                            color: Appearance.colors.colPrimaryContainer
                            shape: editButton.hovered
                                ? MaterialShape.Shape.Sunny
                                : (folderButton.hovered ? MaterialShape.Shape.Cookie6Sided : MaterialShape.Shape.Cookie12Sided)

                            scale: Appearance.reducedMotion ? 1 : 0
                            Component.onCompleted: {
                                if (!Appearance.reducedMotion)
                                    shapeEnterAnim.start();
                            }
                            NumberAnimation {
                                id: shapeEnterAnim
                                target: heroShape
                                property: "scale"
                                from: 0
                                to: 1
                                duration: 550
                                easing.type: Easing.OutBack
                                easing.overshoot: 1.8
                            }
                        }

                        MaterialSymbol {
                            id: heroIcon
                            anchors.centerIn: parent
                            text: "movie_edit"
                            iconSize: 56
                            color: Appearance.colors.colOnPrimaryContainer

                            scale: Appearance.reducedMotion ? 1 : 0
                            Component.onCompleted: {
                                if (!Appearance.reducedMotion)
                                    iconEnterAnim.start();
                            }
                            NumberAnimation {
                                id: iconEnterAnim
                                target: heroIcon
                                property: "scale"
                                from: 0
                                to: 1
                                duration: 650
                                easing.type: Easing.OutBack
                                easing.overshoot: 1.4
                            }
                        }
                    }

                    Image {
                        id: previewImage
                        anchors.fill: parent
                        source: root.previewUrl
                        fillMode: Image.PreserveAspectCrop
                        asynchronous: true
                        cache: false
                        smooth: true
                        opacity: status === Image.Ready ? 1 : 0

                        Behavior on opacity {
                            NumberAnimation {
                                duration: Appearance.animation.elementMoveFast.duration
                                easing.type: Easing.OutCubic
                            }
                        }
                    }

                    // Subtle bottom scrim for duration & drag hint legibility
                    Rectangle {
                        anchors.left: parent.left
                        anchors.right: parent.right
                        anchors.bottom: parent.bottom
                        height: 52
                        visible: previewImage.status === Image.Ready
                        gradient: Gradient {
                            GradientStop { position: 0.0; color: "transparent" }
                            GradientStop { position: 1.0; color: Qt.rgba(0, 0, 0, 0.62) }
                        }
                    }

                    // Drag hint badge (top-left)
                    Rectangle {
                        anchors.left: parent.left
                        anchors.top: parent.top
                        anchors.margins: 8
                        height: 26
                        width: dragBadgeRow.implicitWidth + 14
                        radius: height / 2
                        visible: root.cleanVideoPath !== ""
                        color: previewDragArea.containsMouse
                            ? Appearance.colors.colPrimary
                            : Qt.rgba(0, 0, 0, 0.58)

                        Behavior on color {
                            ColorAnimation {
                                duration: Appearance.animation.elementMoveFast.duration
                            }
                        }

                        RowLayout {
                            id: dragBadgeRow
                            anchors.centerIn: parent
                            spacing: 4

                            MaterialSymbol {
                                text: "drag_pan"
                                iconSize: 14
                                color: previewDragArea.containsMouse
                                    ? Appearance.colors.colOnPrimary
                                    : "white"
                            }

                            StyledText {
                                text: Translation.tr("Drag to share")
                                font.pixelSize: Appearance.font.pixelSize.smallest
                                font.weight: Font.DemiBold
                                color: previewDragArea.containsMouse
                                    ? Appearance.colors.colOnPrimary
                                    : "white"
                            }
                        }
                    }

                    // Duration pill (bottom-right)
                    Rectangle {
                        anchors.right: parent.right
                        anchors.bottom: parent.bottom
                        anchors.margins: 8
                        height: 24
                        width: durationLabel.implicitWidth + 12
                        radius: height / 2
                        visible: root.videoDurationText !== ""
                        color: Qt.rgba(0, 0, 0, 0.65)

                        StyledText {
                            id: durationLabel
                            anchors.centerIn: parent
                            text: root.videoDurationText
                            font.pixelSize: Appearance.font.pixelSize.smallest
                            font.weight: Font.DemiBold
                            color: "white"
                        }
                    }

                    MouseArea {
                        id: previewDragArea
                        anchors.fill: parent
                        hoverEnabled: true
                        cursorShape: root.cleanVideoPath !== ""
                            ? (pressed ? Qt.ClosedHandCursor : Qt.OpenHandCursor)
                            : Qt.ArrowCursor

                        property point pressPos: Qt.point(0, 0)
                        property bool dragTriggered: false

                        onPressed: mouse => {
                            pressPos = Qt.point(mouse.x, mouse.y);
                            dragTriggered = false;
                            mouse.accepted = true;
                        }
                        onPositionChanged: mouse => {
                            if (!pressed || dragTriggered || root.cleanVideoPath === "")
                                return;
                            const dx = mouse.x - pressPos.x;
                            const dy = mouse.y - pressPos.y;
                            const threshold = Math.max(8, Qt.styleHints.startDragDistance);
                            if (dx * dx + dy * dy >= threshold * threshold) {
                                dragTriggered = true;
                                root.startVideoDrag();
                            }
                        }
                        onClicked: {
                            if (!dragTriggered && root.cleanVideoPath !== "")
                                root.editRequested();
                        }
                    }
                }
            }

            // === RECORDED FILE CHIP + DRAG HANDLE ===
            RowLayout {
                Layout.fillWidth: true
                visible: root.fileName !== ""
                spacing: 8

                Rectangle {
                    id: fileChip
                    Layout.fillWidth: true
                    Layout.preferredHeight: 46
                    implicitHeight: 46
                    radius: Appearance.rounding.normal
                    color: fileChipDragArea.containsMouse
                        ? Appearance.colors.colSurfaceContainerHighestHover
                        : Appearance.colors.colSurfaceContainerHighest

                    Behavior on color {
                        ColorAnimation {
                            duration: Appearance.animation.elementMoveFast.duration
                        }
                    }

                    RowLayout {
                        anchors.fill: parent
                        anchors.leftMargin: 14
                        anchors.rightMargin: 14
                        spacing: 10

                        MaterialSymbol {
                            text: "video_file"
                            iconSize: Appearance.font.pixelSize.larger
                            color: Appearance.colors.colPrimary
                        }

                        StyledText {
                            Layout.fillWidth: true
                            text: root.fileName
                            font.pixelSize: Appearance.font.pixelSize.smallie
                            font.weight: Font.DemiBold
                            color: Appearance.colors.colOnSurface
                            elide: Text.ElideMiddle
                        }
                    }

                    MouseArea {
                        id: fileChipDragArea
                        anchors.fill: parent
                        hoverEnabled: true
                        cursorShape: pressed ? Qt.ClosedHandCursor : Qt.OpenHandCursor

                        property point pressPos: Qt.point(0, 0)
                        property bool dragTriggered: false

                        onPressed: mouse => {
                            pressPos = Qt.point(mouse.x, mouse.y);
                            dragTriggered = false;
                            mouse.accepted = true;
                        }
                        onPositionChanged: mouse => {
                            if (!pressed || dragTriggered || root.cleanVideoPath === "")
                                return;
                            const dx = mouse.x - pressPos.x;
                            const dy = mouse.y - pressPos.y;
                            const threshold = Math.max(8, Qt.styleHints.startDragDistance);
                            if (dx * dx + dy * dy >= threshold * threshold) {
                                dragTriggered = true;
                                root.startVideoDrag();
                            }
                        }
                    }
                }

                // Dedicated drag icon button beside the file chip
                Rectangle {
                    id: dragHandleTile
                    Layout.preferredWidth: 46
                    Layout.preferredHeight: 46
                    implicitWidth: 46
                    implicitHeight: 46
                    radius: Appearance.rounding.normal
                    color: dragHandleArea.pressed
                        ? Appearance.colors.colPrimaryContainerActive
                        : dragHandleArea.containsMouse
                            ? Appearance.colors.colPrimaryContainerHover
                            : Appearance.colors.colPrimaryContainer

                    Behavior on color {
                        ColorAnimation {
                            duration: Appearance.animation.elementMoveFast.duration
                        }
                    }

                    MaterialSymbol {
                        anchors.centerIn: parent
                        text: "drag_indicator"
                        iconSize: Appearance.font.pixelSize.larger
                        color: Appearance.colors.colOnPrimaryContainer
                    }

                    MouseArea {
                        id: dragHandleArea
                        anchors.fill: parent
                        hoverEnabled: true
                        cursorShape: pressed ? Qt.ClosedHandCursor : Qt.OpenHandCursor

                        property point pressPos: Qt.point(0, 0)
                        property bool dragTriggered: false

                        onPressed: mouse => {
                            pressPos = Qt.point(mouse.x, mouse.y);
                            dragTriggered = false;
                            mouse.accepted = true;
                        }
                        onPositionChanged: mouse => {
                            if (!pressed || dragTriggered || root.cleanVideoPath === "")
                                return;
                            const dx = mouse.x - pressPos.x;
                            const dy = mouse.y - pressPos.y;
                            const threshold = Math.max(6, Qt.styleHints.startDragDistance);
                            if (dx * dx + dy * dy >= threshold * threshold) {
                                dragTriggered = true;
                                root.startVideoDrag();
                            }
                        }
                    }

                    StyledToolTip {
                        text: Translation.tr("Drag video to another app")
                        extraVisibleCondition: false
                        alternativeVisibleCondition: dragHandleArea.containsMouse && !root.dragging
                    }
                }
            }

            // === ACTION BUTTONS (50/50 symmetrical) ===
            RowLayout {
                Layout.fillWidth: true
                spacing: 10

                // Secondary: dashed outline, no fill
                RippleButton {
                    id: folderButton
                    Layout.fillWidth: true
                    Layout.preferredWidth: 1
                    Layout.minimumWidth: 0
                    Layout.preferredHeight: 44
                    implicitHeight: 44
                    padding: 0
                    buttonRadius: Appearance.rounding.full
                    buttonRadiusPressed: Appearance.rounding.small
                    colBackground: "transparent"
                    colBackgroundHover: ColorUtils.applyAlpha(Appearance.colors.colPrimary, 0.12)
                    colBackgroundActive: ColorUtils.applyAlpha(Appearance.colors.colPrimary, 0.20)
                    colRipple: ColorUtils.applyAlpha(Appearance.colors.colPrimary, 0.22)
                    onClicked: root.openFolderRequested()

                    DashedBorder {
                        anchors.fill: parent
                        color: ColorUtils.applyAlpha(Appearance.colors.colPrimary, folderButton.hovered ? 0.95 : 0.65)
                        borderWidth: 1
                        dashLength: 5
                        gapLength: 4
                        radius: folderButton.buttonEffectiveRadius
                    }

                    contentItem: Item {
                        RowLayout {
                            anchors.centerIn: parent
                            width: Math.min(implicitWidth, parent.width - 16)
                            spacing: 6

                            MaterialSymbol {
                                text: "folder_open"
                                iconSize: Appearance.font.pixelSize.large
                                color: Appearance.colors.colPrimary
                            }

                            StyledText {
                                Layout.fillWidth: true
                                text: Translation.tr("Open folder")
                                font.pixelSize: Appearance.font.pixelSize.smallie
                                font.weight: Font.DemiBold
                                color: Appearance.colors.colPrimary
                                elide: Text.ElideRight
                            }
                        }
                    }
                }

                // Primary: filled pill
                RippleButton {
                    id: editButton
                    Layout.fillWidth: true
                    Layout.preferredWidth: 1
                    Layout.minimumWidth: 0
                    Layout.preferredHeight: 44
                    implicitHeight: 44
                    padding: 0
                    buttonRadius: Appearance.rounding.full
                    buttonRadiusPressed: Appearance.rounding.small
                    colBackground: Appearance.colors.colPrimary
                    colBackgroundHover: Appearance.colors.colPrimaryHover
                    colBackgroundActive: Appearance.colors.colPrimaryActive
                    colRipple: Appearance.colors.colPrimaryActive
                    onClicked: root.editRequested()

                    contentItem: Item {
                        RowLayout {
                            anchors.centerIn: parent
                            width: Math.min(implicitWidth, parent.width - 16)
                            spacing: 6

                            MaterialSymbol {
                                text: "edit"
                                iconSize: Appearance.font.pixelSize.large
                                color: Appearance.colors.colOnPrimary
                            }

                            StyledText {
                                Layout.fillWidth: true
                                text: Translation.tr("Edit Video")
                                font.pixelSize: Appearance.font.pixelSize.smallie
                                font.weight: Font.DemiBold
                                color: Appearance.colors.colOnPrimary
                                elide: Text.ElideRight
                            }
                        }
                    }
                }
            }
        }
    }
}
