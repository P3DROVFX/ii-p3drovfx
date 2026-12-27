pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Layouts
import qs.modules.common.widgets
import qs.services
import qs.music

// Floating help card anchored under the top-right header controls.
// Scales in from the Help button with fade.
Rectangle {
    id: root

    required property bool open
    signal closeRequested()

    implicitWidth: 440
    radius: MusicStyle.radiusHuge
    color: MusicStyle.colSurfaceHigh
    clip: true

    visible: opacity > 0.01
    opacity: root.open ? 1.0 : 0.0
    scale: root.open ? 1.0 : 0.94
    transformOrigin: Item.TopRight

    Behavior on opacity {
        enabled: MusicStyle.animate
        NumberAnimation {
            duration: root.open ? MusicStyle.motionEnter.duration : MusicStyle.motionExit.duration
            easing.type: Easing.BezierSpline
            easing.bezierCurve: root.open ? MusicStyle.motionEnter.bezierCurve : MusicStyle.motionExit.bezierCurve
        }
    }
    Behavior on scale {
        enabled: MusicStyle.animate
        NumberAnimation {
            duration: root.open ? MusicStyle.motionEnter.duration : MusicStyle.motionExit.duration
            easing.type: Easing.BezierSpline
            easing.bezierCurve: root.open ? MusicStyle.motionEnter.bezierCurve : MusicStyle.motionExit.bezierCurve
        }
    }

    component KeyRow: RowLayout {
        property var keys: []
        property string desc: ""
        Layout.fillWidth: true
        Layout.minimumHeight: 34
        spacing: 12

        Row {
            Layout.preferredWidth: 158
            Layout.alignment: Qt.AlignVCenter
            spacing: 4
            Repeater {
                model: keys
                delegate: Rectangle {
                    required property string modelData
                    height: 28
                    width: Math.max(28, kLbl.implicitWidth + 18)
                    radius: 9
                    color: MusicStyle.colSecondaryContainer
                    MusicText {
                        id: kLbl
                        anchors.centerIn: parent
                        text: modelData
                        font.pixelSize: 13
                        font.weight: 700
                        color: MusicStyle.colOnSecondaryContainer
                    }
                }
            }
        }

        MusicText {
            Layout.fillWidth: true
            text: desc
            font.pixelSize: 14
            font.weight: 450
            lineHeightMode: Text.FixedHeight
            lineHeight: 19
            wrapMode: Text.WordWrap
            color: MusicStyle.colOnSurface
        }
    }

    component ScopeRow: RowLayout {
        property string icon: ""
        property string boldText: ""
        property string restText: ""
        Layout.fillWidth: true
        Layout.minimumHeight: 32
        spacing: 10
        MusicIcon {
            Layout.alignment: Qt.AlignVCenter
            symbol: icon
            size: 20
            filled: MusicStyle.mixIconFilled
            color: MusicStyle.colOnSurface
        }
        MusicText {
            Layout.fillWidth: true
            textFormat: Text.StyledText
            text: "<b>" + boldText + "</b> " + restText
            font.pixelSize: 14
            font.weight: 450
            lineHeightMode: Text.FixedHeight
            lineHeight: 18
            wrapMode: Text.WordWrap
            color: MusicStyle.colOnSurface
        }
    }

    Flickable {
        anchors.fill: parent
        anchors.leftMargin: 22
        anchors.rightMargin: 22
        contentWidth: width
        contentHeight: col.implicitHeight + 36
        boundsBehavior: Flickable.StopAtBounds
        clip: true

        ColumnLayout {
            id: col
            y: 18
            width: parent.width
            spacing: 0

            RowLayout {
                Layout.fillWidth: true
                MusicText {
                    Layout.fillWidth: true
                    text: Translation.tr("How to edit")
                    font.pixelSize: 28
                    lineHeightMode: Text.FixedHeight
                    lineHeight: 34
                    axes: MusicStyle.axesMixEditorHelpTitle
                    color: MusicStyle.colOnSurface
                }
                RippleButton {
                    id: closeBtn
                    Layout.preferredWidth: 44
                    Layout.preferredHeight: 44
                    buttonRadius: 22
                    colBackground: "transparent"
                    colBackgroundHover: MusicStyle.colSurfaceHighHover
                    colRipple: MusicStyle.colSurfaceHighActive
                    Accessible.name: Translation.tr("Close help")
                    onClicked: root.closeRequested()
                    contentItem: Item {
                        anchors.fill: parent
                        MusicIcon {
                            anchors.centerIn: parent
                            symbol: "close"
                            size: 22
                            filled: MusicStyle.mixIconFilled
                            color: MusicStyle.colOnSurface
                        }
                    }
                    MusicFocusRing { target: closeBtn }
                }
            }

            MusicText {
                Layout.topMargin: 10
                Layout.bottomMargin: 2
                text: Translation.tr("On the waves")
                font.pixelSize: 16
                font.weight: 750
                lineHeightMode: Text.FixedHeight
                lineHeight: 22
                color: MusicStyle.colOnSurface
            }
            KeyRow { keys: [Translation.tr("Dragging")]; desc: Translation.tr("Move the exit or entry point") }
            KeyRow { keys: [Translation.tr("Shift"), Translation.tr("Dragging")]; desc: Translation.tr("Fine adjust, off the grid") }

            MusicText {
                Layout.topMargin: 10
                Layout.bottomMargin: 2
                text: Translation.tr("On the curves")
                font.pixelSize: 16
                font.weight: 750
                lineHeightMode: Text.FixedHeight
                lineHeight: 22
                color: MusicStyle.colOnSurface
            }
            KeyRow { keys: [Translation.tr("Click")]; desc: Translation.tr("Create a point on the line") }
            KeyRow { keys: [Translation.tr("Double click")]; desc: Translation.tr("Delete the point. Right click also works") }
            KeyRow { keys: [Translation.tr("Shift"), Translation.tr("Dragging")]; desc: Translation.tr("Release from grid and center") }
            KeyRow { keys: [Translation.tr("Ruler")]; desc: Translation.tr("Drag on the numbers to select a range") }

            MusicText {
                Layout.topMargin: 10
                Layout.bottomMargin: 2
                text: Translation.tr("Shortcuts")
                font.pixelSize: 16
                font.weight: 750
                lineHeightMode: Text.FixedHeight
                lineHeight: 22
                color: MusicStyle.colOnSurface
            }
            KeyRow { keys: [Translation.tr("Space")]; desc: Translation.tr("Play the transition") }
            KeyRow { keys: ["Ctrl", "Z"]; desc: Translation.tr("Undo") }
            KeyRow { keys: ["Ctrl", "Y"]; desc: Translation.tr("Redo") }
            KeyRow { keys: ["Ctrl", Translation.tr("Mouse wheel")]; desc: Translation.tr("Zoom") }
            KeyRow { keys: [Translation.tr("Mouse wheel")]; desc: Translation.tr("Scroll sideways") }
            KeyRow { keys: ["F"]; desc: Translation.tr("Makes the workspace bigger") }

            MusicText {
                Layout.topMargin: 10
                Layout.bottomMargin: 2
                text: Translation.tr("What each setting changes")
                font.pixelSize: 16
                font.weight: 750
                lineHeightMode: Text.FixedHeight
                lineHeight: 22
                color: MusicStyle.colOnSurface
            }
            ColumnLayout {
                Layout.fillWidth: true
                spacing: 0
                ScopeRow {
                    icon: "music_note"
                    boldText: Translation.tr("Base BPM")
                    restText: Translation.tr("applies to this song across the whole app")
                }
                ScopeRow {
                    icon: "join_inner"
                    boldText: Translation.tr("Speed, curves and effects")
                    restText: Translation.tr("stay in this transition")
                }
                ScopeRow {
                    icon: "sensors"
                    boldText: Translation.tr("Live deck")
                    restText: Translation.tr("saves nothing")
                }
            }
        }
    }
}
