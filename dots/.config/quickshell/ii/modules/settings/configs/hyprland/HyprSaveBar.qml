import QtQuick
import QtQuick.Layouts
import qs.services
import qs.modules.common
import qs.modules.common.widgets

/// Save and roll back, on screen only while there is an edit that is not in the files yet, or a
/// write that did not take. It floats over every page of the hub, since a shortcut or a rule is
/// edited several pages deep.
Rectangle {
    id: root

    readonly property bool failed: HyprlandGui.lastError !== ""
    readonly property bool shown: HyprlandGui.dirty || root.failed
    readonly property int count: Math.max(1, HyprlandGui.pending.count)

    implicitWidth: row.implicitWidth + 24
    implicitHeight: 64
    radius: height / 2
    color: root.failed ? Appearance.colors.colErrorContainer : Appearance.colors.colSurfaceContainerHigh
    visible: opacity > 0
    opacity: root.shown ? 1 : 0
    transform: Translate {
        y: root.shown ? 0 : 24
        Behavior on y {
            animation: Appearance.animation.elementMove.numberAnimation.createObject(this)
        }
    }
    Behavior on opacity {
        animation: Appearance.animation.elementMoveFast.numberAnimation.createObject(this)
    }

    // A click on the bar must not reach the page under it.
    MouseArea {
        anchors.fill: parent
        hoverEnabled: true
    }

    RowLayout {
        id: row
        anchors.fill: parent
        anchors.leftMargin: 12
        anchors.rightMargin: 12
        spacing: 8

        MaterialSymbol {
            Layout.leftMargin: 8
            visible: root.failed
            text: "sync_problem"
            iconSize: 20
            color: Appearance.colors.colOnErrorContainer
        }

        StyledText {
            Layout.fillWidth: true
            Layout.leftMargin: root.failed ? 0 : 12
            Layout.rightMargin: 8
            elide: Text.ElideRight
            text: root.failed ? HyprlandGui.lastError.split("\n")[0]
                : root.count === 1 ? Translation.tr("1 change not saved yet")
                : Translation.tr("%1 changes not saved yet").arg(root.count)
            font.pixelSize: Appearance.font.pixelSize.small
            color: root.failed ? Appearance.colors.colOnErrorContainer : Appearance.colors.colOnSurface
        }

        HyprPill {
            visible: HyprlandGui.dirty
            materialIcon: "history"
            mainText: Translation.tr("Roll back")
            onClicked: HyprlandGui.rollback()
        }

        HyprPill {
            visible: HyprlandGui.dirty
            prominent: true
            materialIcon: "save"
            mainText: Translation.tr("Save")
            enabled: !HyprlandGui.busy
            onClicked: HyprlandGui.save()
        }
    }
}
