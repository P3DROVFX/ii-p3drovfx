pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Layouts
import qs
import qs.services
import qs.modules.common
import qs.modules.common.widgets
import qs.modules.ii.modes

/** The banner when a mode starts or stops. The card is ModeExpanded. */
Item {
    id: root
    anchors.fill: parent

    property bool isExpanded: false
    readonly property var payload: GlobalStates.modeFlashPayload
    readonly property var mode: Modes.activeMode
    readonly property string colorKey: (root.mode && root.mode.color) ? root.mode.color : (root.payload?.color ?? "")

    readonly property string displayName: {
        if (root.mode && root.mode.name)
            return root.mode.name;
        if (root.payload && root.payload.title)
            return root.payload.title;
        return Translation.tr("Modes & Routines");
    }

    readonly property string displayIcon: {
        if (root.mode && root.mode.icon)
            return root.mode.icon;
        if (root.payload && root.payload.icon)
            return root.payload.icon;
        return "tune";
    }

    readonly property string displayShape: {
        if (root.mode && root.mode.shape)
            return root.mode.shape;
        return "Cookie12Sided";
    }

    readonly property string statusText: {
        if (!Modes.active)
            return Translation.tr("Inactive");
        if (Modes.activeEndsAt > 0)
            return Translation.tr("Ends at %1").arg(ModeUi.clock(Modes.activeEndsAt));
        if (Modes.activeSince > 0)
            return Translation.tr("Active since %1").arg(ModeUi.clock(Modes.activeSince));
        return Translation.tr("Active");
    }

    RowLayout {
        id: contractedLayout
        anchors.fill: parent
        anchors.leftMargin: 12
        anchors.rightMargin: 14
        spacing: 10
        visible: !root.isExpanded

        MaterialShape {
            id: iconShape
            shapeString: root.displayShape
            color: ModeUi.container(root.colorKey)
            implicitWidth: Math.max(16, Math.min(32, root.height - 4))
            implicitHeight: Math.max(16, Math.min(32, root.height - 4))
            Layout.alignment: Qt.AlignVCenter

            MaterialSymbol {
                anchors.centerIn: parent
                text: root.displayIcon
                iconSize: Math.max(10, Math.min(16, iconShape.implicitHeight - 16))
                fill: 1
                color: ModeUi.onContainer(root.colorKey)
            }
        }

        ColumnLayout {
            Layout.fillWidth: true
            Layout.alignment: Qt.AlignVCenter
            spacing: -2

            StyledText {
                Layout.fillWidth: true
                text: root.payload ? (root.payload.title ?? "") : root.displayName
                elide: Text.ElideRight
                font.family: Appearance.font.family.title
                font.pixelSize: Appearance.font.pixelSize.smaller
                font.weight: Font.Bold
                color: Appearance.colors.colOnLayer0
            }

            StyledText {
                Layout.fillWidth: true
                visible: text.length > 0
                text: root.payload ? (root.payload.subtitle ?? "") : root.statusText
                elide: Text.ElideRight
                font.pixelSize: Appearance.font.pixelSize.smallest
                color: Appearance.colors.colSubtext
            }
        }
    }

    onPayloadChanged: iconPulse.restart()

    SequentialAnimation {
        id: iconPulse
        NumberAnimation {
            target: iconShape
            property: "scale"
            to: 1.25
            duration: 120
            easing.type: Easing.OutQuad
        }
        NumberAnimation {
            target: iconShape
            property: "scale"
            to: 1.0
            duration: 220
            easing.type: Easing.OutBack
        }
    }
}
