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
    signal toggleRailRequested()
    signal openFileRequested()
    signal openFolderRequested()
    signal openUrlRequested()
    signal closeRequested()

    implicitHeight: 64

    RowLayout {
        id: barRow
        anchors.fill: parent
        anchors.leftMargin: root.compact ? 10 : 12
        anchors.rightMargin: root.compact ? 10 : 12
        spacing: root.compact ? 6 : 10
        visible: !(root.compact && root.searchExpanded)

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

        Item {
            visible: root.compact
            Layout.fillWidth: true
        }

        // Inline search field on regular/wide windows
        Rectangle {
            visible: !root.compact
            Layout.fillWidth: true
            Layout.maximumWidth: 460
            Layout.alignment: Qt.AlignVCenter
            Layout.leftMargin: 12
            Layout.rightMargin: 8
            implicitHeight: 42
            radius: VideoStyle.pill(height)
            color: searchInput.activeFocus ? VideoStyle.colFieldHover : VideoStyle.colField

            RowLayout {
                anchors.fill: parent
                anchors.leftMargin: 14
                anchors.rightMargin: 8
                spacing: 8

                MaterialSymbol {
                    text: "search"
                    iconSize: 20
                    color: VideoStyle.colSubtext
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
                    visible: searchInput.text.length > 0
                    size: 30
                    iconName: "close"
                    iconSize: 18
                    tooltipText: Translation.tr("Clear")
                    onClicked: {
                        searchInput.text = "";
                        VideoLibrary.query = "";
                    }
                }
            }
        }

        Item {
            visible: !root.compact
            Layout.fillWidth: true
        }

        // Compact search icon
        VideoIconButton {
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
            iconName: "folder_open"
            size: root.compact ? 38 : 42
            kind: "tonal"
            tooltipText: Translation.tr("Open folder")
            onClicked: root.openFolderRequested()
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
                scale: VideoStyle.reducedMotion ? 1.0 : (closeBtn.down ? 0.94 : 1.0)

                Behavior on radius {
                    enabled: !VideoStyle.reducedMotion
                    NumberAnimation { duration: VideoStyle.durationFast; easing.type: Easing.OutCubic }
                }
                Behavior on color {
                    enabled: !VideoStyle.reducedMotion
                    ColorAnimation { duration: VideoStyle.durationFast }
                }
                Behavior on scale {
                    enabled: !VideoStyle.reducedMotion
                    NumberAnimation { duration: 100; easing.type: Easing.OutQuad }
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

    // Full-width search overlay for compact windows (< 700 px)
    Rectangle {
        id: compactSearchOverlay
        visible: root.compact && root.searchExpanded
        anchors.fill: parent
        anchors.leftMargin: 10
        anchors.rightMargin: 10
        anchors.topMargin: 10
        anchors.bottomMargin: 10
        radius: VideoStyle.pill(height)
        color: VideoStyle.colFieldHover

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
