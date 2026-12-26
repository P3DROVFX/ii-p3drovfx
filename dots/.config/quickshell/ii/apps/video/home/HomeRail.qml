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
    property bool _ready: false
    signal pageSelected(string id)

    readonly property var mainItems: [
        { id: "home", label: Translation.tr("Home"), icon: "home" },
        { id: "library", label: Translation.tr("Library"), icon: "video_library" },
        { id: "playlists", label: Translation.tr("Playlists"), icon: "playlist_play" }
    ]
    readonly property int activeIndex: root.mainItems.findIndex(x => x.id === root.currentPage)

    Component.onCompleted: Qt.callLater(function () { root._ready = true; })

    width: root.expanded ? 228 : 76
    radius: Appearance.rounding.windowRounding ?? VideoStyle.radiusVeryLarge
    color: Appearance.colors.colLayer1
    clip: true

    Behavior on width {
        enabled: root._ready && !VideoStyle.reducedMotion
        NumberAnimation {
            duration: VideoStyle.durationDefault
            easing.type: Easing.BezierSpline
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
                scale: navBtn.down ? 0.96 : (navBtn.hovered ? 1.02 : 1.0)

                Behavior on scale {
                    enabled: root._ready && !VideoStyle.reducedMotion
                    NumberAnimation {
                        duration: VideoStyle.durationSmall
                        easing.type: Easing.BezierSpline
                        easing.bezierCurve: VideoStyle.curveSmall
                    }
                }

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
                        enabled: root._ready && !VideoStyle.reducedMotion
                        ColorAnimation {
                            duration: VideoStyle.durationFast
                            easing.type: Easing.BezierSpline
                            easing.bezierCurve: VideoStyle.curveFast
                        }
                    }
                    Behavior on topLeftRadius {
                        enabled: root._ready && !VideoStyle.reducedMotion
                        NumberAnimation {
                            duration: VideoStyle.durationDefault
                            easing.type: Easing.BezierSpline
                            easing.bezierCurve: VideoStyle.curveDefault
                        }
                    }
                    Behavior on topRightRadius {
                        enabled: root._ready && !VideoStyle.reducedMotion
                        NumberAnimation {
                            duration: VideoStyle.durationDefault
                            easing.type: Easing.BezierSpline
                            easing.bezierCurve: VideoStyle.curveDefault
                        }
                    }
                    Behavior on bottomRightRadius {
                        enabled: root._ready && !VideoStyle.reducedMotion
                        NumberAnimation {
                            duration: VideoStyle.durationDefault
                            easing.type: Easing.BezierSpline
                            easing.bezierCurve: VideoStyle.curveDefault
                        }
                    }
                    Behavior on bottomLeftRadius {
                        enabled: root._ready && !VideoStyle.reducedMotion
                        NumberAnimation {
                            duration: VideoStyle.durationDefault
                            easing.type: Easing.BezierSpline
                            easing.bezierCurve: VideoStyle.curveDefault
                        }
                    }
                }

                contentItem: Item {
                    anchors.fill: parent
                    clip: true

                    MaterialSymbol {
                        id: navIcon
                        x: root.expanded ? 16 : Math.round((parent.width - width) / 2)
                        anchors.verticalCenter: parent.verticalCenter
                        text: navBtn.entry.icon
                        iconSize: 22
                        fill: navBtn.selected ? 1 : 0
                        color: navBtn.selected ? VideoStyle.colOnPrimary : VideoStyle.colText

                        Behavior on x {
                            enabled: root._ready && !VideoStyle.reducedMotion
                            NumberAnimation {
                                duration: VideoStyle.durationDefault
                                easing.type: Easing.BezierSpline
                                easing.bezierCurve: VideoStyle.curveDefault
                            }
                        }
                    }

                    StyledText {
                        anchors.left: navIcon.right
                        anchors.leftMargin: 12
                        anchors.right: parent.right
                        anchors.rightMargin: 14
                        anchors.verticalCenter: parent.verticalCenter
                        text: navBtn.entry.label
                        font.family: VideoStyle.family
                        font.pixelSize: 14
                        font.variableAxes: navBtn.selected ? VideoStyle.axesStrong : VideoStyle.axesText
                        color: navBtn.selected ? VideoStyle.colOnPrimary : VideoStyle.colText
                        elide: Text.ElideRight
                        opacity: root.expanded ? 1.0 : 0.0
                        transform: Translate {
                            x: root.expanded ? 0 : -8
                            Behavior on x {
                                enabled: root._ready && !VideoStyle.reducedMotion
                                NumberAnimation {
                                    duration: VideoStyle.durationDefault
                                    easing.type: Easing.BezierSpline
                                    easing.bezierCurve: VideoStyle.curveDefault
                                }
                            }
                        }
                        Behavior on opacity {
                            enabled: root._ready && !VideoStyle.reducedMotion
                            NumberAnimation {
                                duration: root.expanded ? VideoStyle.durationDefault : VideoStyle.durationFast
                                easing.type: Easing.BezierSpline
                                easing.bezierCurve: VideoStyle.curveFast
                            }
                        }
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
            scale: settingsBtn.down ? 0.96 : (settingsBtn.hovered ? 1.02 : 1.0)

            Behavior on scale {
                enabled: root._ready && !VideoStyle.reducedMotion
                NumberAnimation {
                    duration: VideoStyle.durationSmall
                    easing.type: Easing.BezierSpline
                    easing.bezierCurve: VideoStyle.curveSmall
                }
            }

            background: Rectangle {
                radius: settingsBtn.selected ? VideoStyle.activeSquare(height) : VideoStyle.pill(height)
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
                    enabled: root._ready && !VideoStyle.reducedMotion
                    ColorAnimation {
                        duration: VideoStyle.durationFast
                        easing.type: Easing.BezierSpline
                        easing.bezierCurve: VideoStyle.curveFast
                    }
                }
                Behavior on radius {
                    enabled: root._ready && !VideoStyle.reducedMotion
                    NumberAnimation {
                        duration: VideoStyle.durationDefault
                        easing.type: Easing.BezierSpline
                        easing.bezierCurve: VideoStyle.curveDefault
                    }
                }
            }

            contentItem: Item {
                anchors.fill: parent
                clip: true

                MaterialSymbol {
                    id: settingsIcon
                    x: root.expanded ? 16 : Math.round((parent.width - width) / 2)
                    anchors.verticalCenter: parent.verticalCenter
                    text: "settings"
                    iconSize: 22
                    fill: settingsBtn.selected ? 1 : 0
                    color: settingsBtn.selected ? VideoStyle.colOnPrimary : VideoStyle.colText

                    Behavior on x {
                        enabled: root._ready && !VideoStyle.reducedMotion
                        NumberAnimation {
                            duration: VideoStyle.durationDefault
                            easing.type: Easing.BezierSpline
                            easing.bezierCurve: VideoStyle.curveDefault
                        }
                    }
                }

                StyledText {
                    anchors.left: settingsIcon.right
                    anchors.leftMargin: 12
                    anchors.right: parent.right
                    anchors.rightMargin: 14
                    anchors.verticalCenter: parent.verticalCenter
                    text: Translation.tr("Settings")
                    font.family: VideoStyle.family
                    font.pixelSize: 14
                    font.variableAxes: settingsBtn.selected ? VideoStyle.axesStrong : VideoStyle.axesText
                    color: settingsBtn.selected ? VideoStyle.colOnPrimary : VideoStyle.colText
                    elide: Text.ElideRight
                    opacity: root.expanded ? 1.0 : 0.0
                    transform: Translate {
                        x: root.expanded ? 0 : -8
                        Behavior on x {
                            enabled: root._ready && !VideoStyle.reducedMotion
                            NumberAnimation {
                                duration: VideoStyle.durationDefault
                                easing.type: Easing.BezierSpline
                                easing.bezierCurve: VideoStyle.curveDefault
                            }
                        }
                    }
                    Behavior on opacity {
                        enabled: root._ready && !VideoStyle.reducedMotion
                        NumberAnimation {
                            duration: root.expanded ? VideoStyle.durationDefault : VideoStyle.durationFast
                            easing.type: Easing.BezierSpline
                            easing.bezierCurve: VideoStyle.curveFast
                        }
                    }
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
