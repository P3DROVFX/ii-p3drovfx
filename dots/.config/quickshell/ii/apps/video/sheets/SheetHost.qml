pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Controls
import QtQuick.Layouts
import qs.modules.common.video
import qs.modules.common.widgets
import qs.services

Rectangle {
    id: root

    property bool open: false
    property bool contentActive: open
    property string sheetName: ""
    property var session: null
    readonly property bool bodyLoaded: bodyLoader.item !== null

    signal closeRequested()
    signal tabSelected(string name)

    readonly property var tabs: [
        { id: "queue", icon: "queue_music", label: Translation.tr("Queue") },
        { id: "subtitles", icon: "subtitles", label: Translation.tr("Subtitles") },
        { id: "audio", icon: "audiotrack", label: Translation.tr("Audio") },
        { id: "picture", icon: "tune", label: Translation.tr("Picture") },
        { id: "playback", icon: "speed", label: Translation.tr("Playback") },
        { id: "info", icon: "info", label: Translation.tr("Info") }
    ]

    readonly property string titleText: {
        if (root.sheetName === "shortcuts")
            return Translation.tr("Keyboard shortcuts");
        for (let i = 0; i < root.tabs.length; i++) {
            if (root.tabs[i].id === root.sheetName)
                return root.tabs[i].label;
        }
        return Translation.tr("Controls");
    }

    property string _cachedUrl: ""
    readonly property string bodyUrl: {
        if (!root.sheetName)
            return root.contentActive ? root._cachedUrl : "";
        const map = {
            queue: "QueueSheet.qml",
            subtitles: "SubtitlesSheet.qml",
            audio: "AudioSheet.qml",
            picture: "PictureSheet.qml",
            playback: "PlaybackSheet.qml",
            info: "InfoSheet.qml",
            shortcuts: "ShortcutsSheet.qml"
        };
        return map[root.sheetName] ? Qt.resolvedUrl(map[root.sheetName]) : "";
    }
    onBodyUrlChanged: {
        if (root.sheetName && root.bodyUrl)
            root._cachedUrl = root.bodyUrl;
    }
    onContentActiveChanged: {
        if (!root.contentActive)
            root._cachedUrl = "";
    }

    radius: VideoStyle.radiusVeryLarge
    color: VideoStyle.colPill
    clip: true

    ColumnLayout {
        anchors.fill: parent
        anchors.leftMargin: 16
        anchors.rightMargin: 16
        anchors.topMargin: 16
        anchors.bottomMargin: 0
        spacing: 12

        // Header: title + close
        RowLayout {
            Layout.fillWidth: true
            spacing: 8

            StyledText {
                Layout.fillWidth: true
                elide: Text.ElideRight
                text: root.titleText
                font.family: VideoStyle.family
                font.pixelSize: 20
                font.variableAxes: VideoStyle.axesTitle
                color: VideoStyle.colText
            }

            VideoIconButton {
                size: 36
                iconSize: 20
                iconName: "close"
                tooltipText: Translation.tr("Close (Esc)")
                onClicked: root.closeRequested()
            }
        }

        // Connected tab icon group (hidden on ShortcutsSheet)
        RowLayout {
            visible: root.sheetName !== "shortcuts"
            Layout.fillWidth: true
            spacing: 3

            Repeater {
                model: root.tabs

                AbstractButton {
                    id: tabBtn
                    required property var modelData
                    required property int index
                    readonly property bool isCurrent: root.sheetName === modelData.id
                    Layout.fillWidth: true
                    Layout.minimumWidth: isCurrent ? Math.min(130, tabRow.implicitWidth + 16) : 28
                    Layout.preferredWidth: isCurrent ? (tabRow.implicitWidth + 20) : 34
                    implicitHeight: 36
                    hoverEnabled: true
                    clip: true
                    padding: 0
                    onClicked: root.tabSelected(modelData.id)

                    HoverHandler {
                        cursorShape: tabBtn.enabled ? Qt.PointingHandCursor : Qt.ArrowCursor
                    }

                    background: Rectangle {
                        readonly property bool isFirst: tabBtn.index === 0
                        readonly property bool isLast: tabBtn.index === root.tabs.length - 1
                        readonly property real outerR: VideoStyle.pill(height)
                        readonly property real innerR: VideoStyle.roundingScale === 0 ? 0 : 6
                        topLeftRadius: tabBtn.isCurrent || isFirst ? outerR : innerR
                        bottomLeftRadius: tabBtn.isCurrent || isFirst ? outerR : innerR
                        topRightRadius: tabBtn.isCurrent || isLast ? outerR : innerR
                        bottomRightRadius: tabBtn.isCurrent || isLast ? outerR : innerR
                        color: tabBtn.isCurrent
                            ? VideoStyle.colPrimary
                            : (tabBtn.down ? VideoStyle.colFieldHover : (tabBtn.hovered ? VideoStyle.colFieldHover : VideoStyle.colField))
                    }

                    contentItem: Item {
                        anchors.fill: parent

                        Row {
                            id: tabRow
                            anchors.centerIn: parent
                            width: Math.min(implicitWidth, Math.max(0, parent.width - 12))
                            spacing: 6

                            MaterialSymbol {
                                id: tabIcon
                                anchors.verticalCenter: parent.verticalCenter
                                text: tabBtn.modelData.icon
                                iconSize: 18
                                fill: tabBtn.isCurrent ? 1 : 0
                                color: tabBtn.isCurrent ? VideoStyle.colOnPrimary : VideoStyle.colText
                            }

                            StyledText {
                                visible: tabBtn.isCurrent
                                anchors.verticalCenter: parent.verticalCenter
                                width: Math.min(implicitWidth, Math.max(0, tabRow.width - tabIcon.width - tabRow.spacing))
                                elide: Text.ElideRight
                                text: tabBtn.modelData.label
                                font.family: VideoStyle.family
                                font.pixelSize: 12
                                font.variableAxes: VideoStyle.axesStrong
                                color: VideoStyle.colOnPrimary
                            }
                        }
                    }
                }
            }
        }

        // Scrollable sheet body loaded lazily by URL and destroyed after close animation
        Loader {
            id: bodyLoader
            Layout.fillWidth: true
            Layout.fillHeight: true
            clip: true
            active: root.contentActive && root.bodyUrl.length > 0
            source: active ? root.bodyUrl : ""
            onLoaded: {
                if (item && "session" in item)
                    item.session = root.session;
            }
            Connections {
                target: root
                function onSessionChanged() {
                    if (bodyLoader.item && "session" in bodyLoader.item)
                        bodyLoader.item.session = root.session;
                }
            }
        }
    }
}
