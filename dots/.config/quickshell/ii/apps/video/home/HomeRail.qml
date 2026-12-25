pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Controls
import QtQuick.Layouts
import qs.modules.common
import qs.modules.common.video
import qs.modules.common.widgets
import qs.services
import qs.video
import "HomeShapes.js" as Shapes

Rectangle {
    id: root

    property bool expanded: false
    property string currentPage: "home"
    signal pageSelected(string id)

    readonly property var mainItems: [
        { id: "home", label: Translation.tr("Home"), icon: "home" },
        { id: "library", label: Translation.tr("Library"), icon: "video_library" },
        { id: "playlists", label: Translation.tr("Playlists"), icon: "playlist_play" }
    ]
    readonly property int activeIndex: root.mainItems.findIndex(x => x.id === root.currentPage)

    width: root.expanded ? 228 : 76
    radius: Appearance.rounding.windowRounding ?? VideoStyle.radiusVeryLarge
    color: Appearance.colors.colLayer1
    clip: true

    Behavior on width {
        enabled: !VideoStyle.reducedMotion
        NumberAnimation {
            duration: VideoStyle.durationDefault
            easing.type: VideoStyle.motionDefault.type
            easing.bezierCurve: VideoStyle.curveDefault
        }
    }

    ColumnLayout {
        anchors.fill: parent
        anchors.margins: 12
        spacing: 4

        Repeater {
            model: root.mainItems.length

            AbstractButton {
                id: navBtn
                required property int index
                readonly property var entry: root.mainItems[index]
                readonly property bool selected: navBtn.index === root.activeIndex
                readonly property var cornerRadii: Shapes.columnRadii(navBtn.index, root.mainItems.length, root.activeIndex, 48, VideoStyle.radiusLarge)

                Layout.fillWidth: true
                Layout.preferredHeight: 48
                hoverEnabled: true
                focusPolicy: Qt.TabFocus
                onClicked: root.pageSelected(navBtn.entry.id)

                background: Rectangle {
                    topLeftRadius: VideoStyle.roundingScale === 0 ? 0 : navBtn.cornerRadii[0]
                    topRightRadius: VideoStyle.roundingScale === 0 ? 0 : navBtn.cornerRadii[1]
                    bottomRightRadius: VideoStyle.roundingScale === 0 ? 0 : navBtn.cornerRadii[2]
                    bottomLeftRadius: VideoStyle.roundingScale === 0 ? 0 : navBtn.cornerRadii[3]
                    color: {
                        if (navBtn.selected) {
                            if (navBtn.down) return VideoStyle.colPrimaryActive;
                            if (navBtn.hovered || navBtn.activeFocus) return VideoStyle.colPrimaryHover;
                            return VideoStyle.colPrimary;
                        }
                        if (navBtn.down) return Appearance.colors.colLayer2Active;
                        if (navBtn.hovered || navBtn.activeFocus) return Appearance.colors.colLayer2Hover;
                        return Appearance.colors.colLayer2;
                    }

                    Behavior on color {
                        enabled: !VideoStyle.reducedMotion
                        ColorAnimation { duration: VideoStyle.durationFast }
                    }
                    Behavior on topLeftRadius {
                        enabled: !VideoStyle.reducedMotion
                        NumberAnimation { duration: VideoStyle.durationFast; easing.type: Easing.OutCubic }
                    }
                    Behavior on topRightRadius {
                        enabled: !VideoStyle.reducedMotion
                        NumberAnimation { duration: VideoStyle.durationFast; easing.type: Easing.OutCubic }
                    }
                    Behavior on bottomRightRadius {
                        enabled: !VideoStyle.reducedMotion
                        NumberAnimation { duration: VideoStyle.durationFast; easing.type: Easing.OutCubic }
                    }
                    Behavior on bottomLeftRadius {
                        enabled: !VideoStyle.reducedMotion
                        NumberAnimation { duration: VideoStyle.durationFast; easing.type: Easing.OutCubic }
                    }
                }

                contentItem: RowLayout {
                    anchors.fill: parent
                    anchors.leftMargin: root.expanded ? 16 : 0
                    anchors.rightMargin: root.expanded ? 14 : 0
                    spacing: 12

                    Item {
                        visible: !root.expanded
                        Layout.fillWidth: true
                    }

                    MaterialSymbol {
                        text: navBtn.entry.icon
                        iconSize: 22
                        fill: navBtn.selected ? 1 : 0
                        color: navBtn.selected ? VideoStyle.colOnPrimary : VideoStyle.colText
                    }

                    Item {
                        visible: !root.expanded
                        Layout.fillWidth: true
                    }

                    StyledText {
                        visible: root.expanded
                        Layout.fillWidth: true
                        text: navBtn.entry.label
                        font.family: VideoStyle.family
                        font.pixelSize: 14
                        font.variableAxes: navBtn.selected ? VideoStyle.axesStrong : VideoStyle.axesText
                        color: navBtn.selected ? VideoStyle.colOnPrimary : VideoStyle.colText
                        elide: Text.ElideRight
                    }
                }

                Loader {
                    active: !root.expanded && navBtn.hovered && !navBtn.down
                    sourceComponent: VideoToolTip {
                        target: navBtn
                        active: !root.expanded && navBtn.hovered && !navBtn.down
                        text: navBtn.entry.label
                        side: "right"
                        delay: 350
                    }
                }
                HoverHandler { cursorShape: Qt.PointingHandCursor }
            }
        }

        Item { Layout.fillHeight: true }

        // Settings pinned at the bottom
        AbstractButton {
            id: settingsBtn
            readonly property bool selected: root.currentPage === "settings"

            Layout.fillWidth: true
            Layout.preferredHeight: 48
            hoverEnabled: true
            focusPolicy: Qt.TabFocus
            onClicked: root.pageSelected("settings")

            background: Rectangle {
                radius: VideoStyle.pill(height)
                color: {
                    if (settingsBtn.selected) {
                        if (settingsBtn.down) return VideoStyle.colPrimaryActive;
                        if (settingsBtn.hovered || settingsBtn.activeFocus) return VideoStyle.colPrimaryHover;
                        return VideoStyle.colPrimary;
                    }
                    if (settingsBtn.down) return Appearance.colors.colLayer2Active;
                    if (settingsBtn.hovered || settingsBtn.activeFocus) return Appearance.colors.colLayer2Hover;
                    return Appearance.colors.colLayer2;
                }

                Behavior on color {
                    enabled: !VideoStyle.reducedMotion
                    ColorAnimation { duration: VideoStyle.durationFast }
                }
            }

            contentItem: RowLayout {
                anchors.fill: parent
                anchors.leftMargin: root.expanded ? 16 : 0
                anchors.rightMargin: root.expanded ? 14 : 0
                spacing: 12

                Item {
                    visible: !root.expanded
                    Layout.fillWidth: true
                }

                MaterialSymbol {
                    text: "settings"
                    iconSize: 22
                    fill: settingsBtn.selected ? 1 : 0
                    color: settingsBtn.selected ? VideoStyle.colOnPrimary : VideoStyle.colText
                }

                Item {
                    visible: !root.expanded
                    Layout.fillWidth: true
                }

                StyledText {
                    visible: root.expanded
                    Layout.fillWidth: true
                    text: Translation.tr("Settings")
                    font.family: VideoStyle.family
                    font.pixelSize: 14
                    font.variableAxes: settingsBtn.selected ? VideoStyle.axesStrong : VideoStyle.axesText
                    color: settingsBtn.selected ? VideoStyle.colOnPrimary : VideoStyle.colText
                    elide: Text.ElideRight
                }
            }

            Loader {
                active: !root.expanded && settingsBtn.hovered && !settingsBtn.down
                sourceComponent: VideoToolTip {
                    target: settingsBtn
                    active: !root.expanded && settingsBtn.hovered && !settingsBtn.down
                    text: Translation.tr("Settings")
                    side: "right"
                    delay: 350
                }
            }
            HoverHandler { cursorShape: Qt.PointingHandCursor }
        }
    }
}
