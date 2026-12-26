pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Controls
import QtQuick.Layouts
import Quickshell
import qs.modules.common
import qs.modules.common.video
import qs.modules.common.widgets
import qs.services
import qs.video

Item {
    id: root

    property bool compact: false
    property bool railOpen: false
    property bool searchExpanded: false
    property bool _ready: false
    signal toggleRailRequested()
    signal openFileRequested()
    signal addFolderRequested()
    signal openUrlRequested()
    signal closeRequested()

    implicitHeight: 64
    Component.onCompleted: Qt.callLater(function () { root._ready = true; })

    RowLayout {
        id: barRow
        anchors.fill: parent
        anchors.leftMargin: root.compact ? 10 : 12
        anchors.rightMargin: root.compact ? 10 : 12
        spacing: root.compact ? 6 : 10
        opacity: (root.compact && root.searchExpanded) ? 0.0 : 1.0
        enabled: !(root.compact && root.searchExpanded)

        Behavior on opacity {
            enabled: root._ready && !VideoStyle.reducedMotion
            NumberAnimation {
                duration: VideoStyle.durationFast
                easing.type: Easing.BezierSpline
                easing.bezierCurve: VideoStyle.curveFast
            }
        }

        VideoIconButton {
            visible: !root.compact
            iconName: root.railOpen ? "menu_open" : "menu"
            size: 44
            tooltipText: root.railOpen ? Translation.tr("Collapse menu") : Translation.tr("Expand menu")
            onClicked: root.toggleRailRequested()
        }

        // App identity
        StyledText {
            Layout.alignment: Qt.AlignVCenter
            text: Translation.tr("ii Video")
            font.family: Appearance.font.family.title
            font.pixelSize: root.compact ? 18 : 22
            font.variableAxes: VideoStyle.axesTitle
            color: VideoStyle.colText
        }

        // The search field floats over this gap, centred on the whole header.
        Item {
            id: gap
            Layout.fillWidth: true
        }

        // Compact search icon
        VideoIconButton {
            id: compactSearchBtn
            visible: root.compact
            iconName: "search"
            size: 40
            tooltipText: Translation.tr("Search videos")
            onClicked: {
                root.searchExpanded = true;
                compactSearchInput.forceActiveFocus();
            }
        }

        // Primary filled pill: Open file
        HomePillButton {
            Layout.preferredHeight: root.compact ? 38 : 42
            kind: "primary"
            iconName: "video_file"
            iconFill: 1
            iconSize: 19
            pixelSize: 14
            label: Translation.tr("Open")
            onClicked: root.openFileRequested()
        }

        VideoIconButton {
            iconName: "create_new_folder"
            size: root.compact ? 38 : 42
            kind: "tonal"
            tooltipText: Translation.tr("Add folder to library")
            onClicked: root.addFolderRequested()
        }

        VideoIconButton {
            iconName: "link"
            size: root.compact ? 38 : 42
            kind: "tonal"
            tooltipText: Translation.tr("Open URL")
            onClicked: root.openUrlRequested()
        }

        // Close window (far right in every width, error container on hover like GalleryAppBar)
        AbstractButton {
            id: closeBtn
            readonly property int size: root.compact ? 38 : 42
            implicitWidth: size
            implicitHeight: size
            Layout.preferredWidth: size
            Layout.preferredHeight: size
            hoverEnabled: true
            focusPolicy: Qt.TabFocus
            onClicked: root.closeRequested()

            background: Rectangle {
                radius: closeBtn.hovered ? VideoStyle.activeSquare(height) : VideoStyle.pill(height)
                color: closeBtn.hovered || closeBtn.down
                    ? Appearance.m3colors.m3errorContainer
                    : VideoStyle.colSecondaryContainer
                scale: closeBtn.down ? 0.95 : (closeBtn.hovered ? 1.02 : 1.0)

                Behavior on radius {
                    enabled: root._ready && !VideoStyle.reducedMotion
                    NumberAnimation {
                        duration: VideoStyle.durationFast
                        easing.type: Easing.BezierSpline
                        easing.bezierCurve: VideoStyle.curveFast
                    }
                }
                Behavior on color {
                    enabled: root._ready && !VideoStyle.reducedMotion
                    ColorAnimation {
                        duration: VideoStyle.durationFast
                        easing.type: Easing.BezierSpline
                        easing.bezierCurve: VideoStyle.curveFast
                    }
                }
                Behavior on scale {
                    enabled: root._ready && !VideoStyle.reducedMotion
                    NumberAnimation {
                        duration: VideoStyle.durationSmall
                        easing.type: Easing.BezierSpline
                        easing.bezierCurve: VideoStyle.curveSmall
                    }
                }
            }

            contentItem: MaterialSymbol {
                anchors.centerIn: parent
                text: "close"
                iconSize: Math.round(closeBtn.size * 0.52)
                color: closeBtn.hovered || closeBtn.down
                    ? Appearance.m3colors.m3onErrorContainer
                    : VideoStyle.colOnSecondaryContainer
            }

            Loader {
                active: closeBtn.hovered && !closeBtn.down
                sourceComponent: VideoToolTip {
                    target: closeBtn
                    active: closeBtn.hovered && !closeBtn.down
                    text: Translation.tr("Close (Ctrl+W)")
                    side: "auto"
                    delay: 350
                }
            }

            HoverHandler {
                cursorShape: Qt.PointingHandCursor
            }
        }
    }

    // Inline search field on regular/wide windows
    Rectangle {
        id: searchPill
        readonly property real leftLimit: barRow.x + gap.x + 12
        readonly property real rightLimit: barRow.x + gap.x + gap.width - 12
        readonly property real centredRoom: 2 * Math.min(root.width / 2 - leftLimit, rightLimit - root.width / 2)
        readonly property real baseWidth: Math.max(0, Math.min(460, rightLimit - leftLimit, Math.max(240, centredRoom)))
        readonly property real growRoom: Math.max(0, Math.min(40, (rightLimit - leftLimit) - baseWidth))

        visible: !root.compact
        anchors.verticalCenter: parent.verticalCenter
        // Grows slightly when focused while staying centred.
        width: baseWidth + (searchInput.activeFocus ? growRoom : 0)
        x: Math.round(Math.max(leftLimit, Math.min(rightLimit - width, (root.width - width) / 2)))
        height: 42
        radius: VideoStyle.pill(height)
        color: searchInput.activeFocus ? VideoStyle.colFieldHover : VideoStyle.colField

        Behavior on width {
            enabled: root._ready && !VideoStyle.reducedMotion
            NumberAnimation {
                duration: VideoStyle.durationDefault
                easing.type: Easing.BezierSpline
                easing.bezierCurve: VideoStyle.curveDefault
            }
        }
        Behavior on color {
            enabled: root._ready && !VideoStyle.reducedMotion
            ColorAnimation {
                duration: VideoStyle.durationFast
                easing.type: Easing.BezierSpline
                easing.bezierCurve: VideoStyle.curveFast
            }
        }

        RowLayout {
            anchors.fill: parent
            anchors.leftMargin: 14
            anchors.rightMargin: 8
            spacing: 8

            MaterialSymbol {
                text: "search"
                iconSize: 20
                color: searchInput.activeFocus ? VideoStyle.colPrimary : VideoStyle.colSubtext

                Behavior on color {
                    enabled: root._ready && !VideoStyle.reducedMotion
                    ColorAnimation {
                        duration: VideoStyle.durationFast
                        easing.type: Easing.BezierSpline
                        easing.bezierCurve: VideoStyle.curveFast
                    }
                }
            }

            TextInput {
                id: searchInput
                Layout.fillWidth: true
                color: VideoStyle.colText
                selectionColor: VideoStyle.colPrimaryContainer
                selectedTextColor: VideoStyle.colOnPrimaryContainer
                font.family: VideoStyle.family
                font.pixelSize: 14
                font.variableAxes: VideoStyle.axesText
                clip: true
                text: VideoLibrary.query
                onTextEdited: {
                    VideoLibrary.query = text;
                    if (VideoStore.page !== "library")
                        VideoStore.page = "library";
                }
                onAccepted: {
                    VideoLibrary.query = text;
                    VideoStore.page = "library";
                }
                Keys.onEscapePressed: {
                    if (text.length > 0) {
                        text = "";
                        VideoLibrary.query = "";
                    } else {
                        searchInput.focus = false;
                    }
                }

                StyledText {
                    anchors.verticalCenter: parent.verticalCenter
                    visible: !searchInput.text
                    text: Translation.tr("Search videos")
                    font.family: VideoStyle.family
                    font.pixelSize: 14
                    font.variableAxes: VideoStyle.axesText
                    color: VideoStyle.colSubtext
                }
            }

            VideoIconButton {
                size: 30
                iconName: "close"
                iconSize: 18
                tooltipText: Translation.tr("Clear")
                opacity: searchInput.text.length > 0 ? 1.0 : 0.0
                scale: searchInput.text.length > 0 ? 1.0 : 0.7
                visible: opacity > 0.01
                enabled: searchInput.text.length > 0
                Behavior on opacity {
                    enabled: root._ready && !VideoStyle.reducedMotion
                    NumberAnimation {
                        duration: VideoStyle.durationFast
                        easing.type: Easing.BezierSpline
                        easing.bezierCurve: VideoStyle.curveFast
                    }
                }
                Behavior on scale {
                    enabled: root._ready && !VideoStyle.reducedMotion
                    NumberAnimation {
                        duration: VideoStyle.durationSmall
                        easing.type: Easing.BezierSpline
                        easing.bezierCurve: VideoStyle.curveSmall
                    }
                }
                onClicked: {
                    searchInput.text = "";
                    VideoLibrary.query = "";
                }
            }
        }
    }

    // Full-width search overlay for compact windows (< 700 px), expands from icon.
    Rectangle {
        id: compactSearchOverlay
        readonly property bool shown: root.compact && root.searchExpanded
        visible: root.compact && (shown || opacity > 0.01)
        anchors.fill: parent
        anchors.leftMargin: 10
        anchors.rightMargin: 10
        anchors.topMargin: 10
        anchors.bottomMargin: 10
        radius: VideoStyle.pill(height)
        color: VideoStyle.colFieldHover
        opacity: shown ? 1.0 : 0.0
        scale: shown ? 1.0 : 0.35
        transformOrigin: Item.Right

        Behavior on opacity {
            enabled: root._ready && !VideoStyle.reducedMotion
            NumberAnimation {
                duration: shown ? VideoStyle.durationEnter : VideoStyle.durationExit
                easing.type: Easing.BezierSpline
                easing.bezierCurve: shown ? VideoStyle.curveEnter : VideoStyle.curveExit
            }
        }
        Behavior on scale {
            enabled: root._ready && !VideoStyle.reducedMotion
            NumberAnimation {
                duration: shown ? VideoStyle.durationEnter : VideoStyle.durationExit
                easing.type: Easing.BezierSpline
                easing.bezierCurve: shown ? VideoStyle.curveEnter : VideoStyle.curveExit
            }
        }

        RowLayout {
            anchors.fill: parent
            anchors.leftMargin: 14
            anchors.rightMargin: 6
            spacing: 8

            MaterialSymbol {
                text: "search"
                iconSize: 20
                color: VideoStyle.colSubtext
            }

            TextInput {
                id: compactSearchInput
                Layout.fillWidth: true
                color: VideoStyle.colText
                selectionColor: VideoStyle.colPrimaryContainer
                selectedTextColor: VideoStyle.colOnPrimaryContainer
                font.family: VideoStyle.family
                font.pixelSize: 14
                font.variableAxes: VideoStyle.axesText
                clip: true
                text: VideoLibrary.query
                onTextEdited: {
                    VideoLibrary.query = text;
                    if (VideoStore.page !== "library")
                        VideoStore.page = "library";
                }
                onAccepted: {
                    VideoLibrary.query = text;
                    VideoStore.page = "library";
                }
                Keys.onEscapePressed: {
                    root.searchExpanded = false;
                    compactSearchInput.focus = false;
                }

                StyledText {
                    anchors.verticalCenter: parent.verticalCenter
                    visible: !compactSearchInput.text
                    text: Translation.tr("Search videos")
                    font.family: VideoStyle.family
                    font.pixelSize: 14
                    font.variableAxes: VideoStyle.axesText
                    color: VideoStyle.colSubtext
                }
            }

            VideoIconButton {
                size: 32
                iconName: "close"
                iconSize: 18
                tooltipText: Translation.tr("Close")
                onClicked: {
                    compactSearchInput.text = "";
                    VideoLibrary.query = "";
                    root.searchExpanded = false;
                }
            }
        }
    }
}
