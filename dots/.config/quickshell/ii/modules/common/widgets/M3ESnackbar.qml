pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Layouts
import qs.modules.common
import qs.modules.common.widgets

/**
 * Material 3 Expressive floating bottom snackbar with optional Undo action.
 *
 * Uses M3 inverseSurface / inverseOnSurface / inversePrimary tokens so it adapts
 * automatically to dark and light themes. Lazily loaded via Loader (0 RAM when hidden).
 * Zero shell-service dependencies (safe for standalone apps/ processes).
 */
Item {
    id: root

    property var toast: null          // { id, text, icon, undoLabel, undoFn } | null
    signal dismissed()

    anchors.left: parent.left
    anchors.right: parent.right
    anchors.bottom: parent.bottom
    anchors.bottomMargin: 24
    height: 56
    z: 90
    visible: root.toast !== null

    Loader {
        anchors.horizontalCenter: parent.horizontalCenter
        anchors.bottom: parent.bottom
        active: root.toast !== null

        sourceComponent: Rectangle {
            id: pill
            readonly property var dataObj: root.toast
            implicitWidth: row.implicitWidth + 24
            implicitHeight: 52
            radius: Math.round(18 * Appearance.rounding.scale)
            color: Appearance.m3colors.m3inverseSurface
            opacity: 0
            transform: Translate { id: slideY; y: 20 }

            StyledRectangularShadow {
                target: pill
            }

            Component.onCompleted: {
                if (Appearance.reducedMotion) {
                    pill.opacity = 1;
                    slideY.y = 0;
                } else {
                    riseAnim.start();
                }
            }

            ParallelAnimation {
                id: riseAnim
                NumberAnimation {
                    target: pill
                    property: "opacity"
                    from: 0
                    to: 1
                    duration: 240
                    easing.type: Easing.OutCubic
                }
                NumberAnimation {
                    target: slideY
                    property: "y"
                    from: 20
                    to: 0
                    duration: 360
                    easing.type: Easing.OutCubic
                }
            }

            RowLayout {
                id: row
                anchors.centerIn: parent
                anchors.leftMargin: 16
                anchors.rightMargin: 8
                spacing: 12

                MaterialSymbol {
                    visible: String(pill.dataObj?.icon ?? "").length > 0
                    text: String(pill.dataObj?.icon ?? "")
                    iconSize: 20
                    fill: 1
                    color: Appearance.m3colors.m3inversePrimary
                }

                StyledText {
                    Layout.maximumWidth: 420
                    text: String(pill.dataObj?.text ?? "")
                    elide: Text.ElideRight
                    font.pixelSize: 14
                    font.weight: Font.Medium
                    color: Appearance.m3colors.m3inverseOnSurface
                }

                RippleButton {
                    visible: String(pill.dataObj?.undoLabel ?? "").length > 0 && typeof pill.dataObj?.undoFn === "function"
                    implicitHeight: 36
                    implicitWidth: undoLbl.implicitWidth + 24
                    buttonRadius: 18
                    colBackground: "transparent"
                    colBackgroundHover: Qt.alpha(Appearance.m3colors.m3inversePrimary, 0.14)
                    onClicked: {
                        const fn = pill.dataObj?.undoFn;
                        root.dismissed();
                        if (fn)
                            fn();
                    }

                    contentItem: StyledText {
                        id: undoLbl
                        anchors.centerIn: parent
                        text: String(pill.dataObj?.undoLabel ?? "")
                        font.pixelSize: 14
                        font.weight: Font.Bold
                        color: Appearance.m3colors.m3inversePrimary
                    }
                }

                RippleButton {
                    implicitWidth: 36
                    implicitHeight: 36
                    buttonRadius: 18
                    colBackground: "transparent"
                    colBackgroundHover: Qt.alpha(Appearance.m3colors.m3inverseOnSurface, 0.12)
                    onClicked: root.dismissed()

                    contentItem: MaterialSymbol {
                        anchors.centerIn: parent
                        text: "close"
                        iconSize: 18
                        color: Appearance.m3colors.m3inverseOnSurface
                    }
                }
            }
        }
    }
}
