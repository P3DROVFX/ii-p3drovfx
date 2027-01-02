pragma ComponentBehavior: Bound

import QtQuick
import qs.services
import qs.modules.common
import qs.modules.common.widgets
import qs.modules.ii.dynamicIsland.core

/**
 * File sending, contracted: files waiting to go, going, or how it ended, in one line. The
 * card (SendExpanded) opens over it, and a drag brings the targets (SendTargets).
 */
Item {
    id: root
    anchors.fill: parent

    readonly property var source: IslandPolicy.sourceFor(root.parent, "localSend")
    /** Held while it fades, when the files are already gone. */
    property string phase: ""
    property string route: ""
    readonly property string livePhase: root.source?.phase ?? ""
    onLivePhaseChanged: root.settle()
    Component.onCompleted: root.settle()
    function settle() {
        if (root.livePhase === "")
            return;
        root.phase = root.livePhase;
        root.route = root.source.route || root.route;
    }
    readonly property bool failed: root.phase === "failed"
    readonly property bool sent: root.phase === "sent"
    readonly property real progress: root.phase === "sending" ? root.source?.progress ?? -1 : -1

    /** The island asks before it takes a click for itself. */
    readonly property bool controlHovered: away.visible && away.hovered

    readonly property real inset: 6
    readonly property real markerSize: root.height - 2 * root.inset

    MaterialShapeWrappedMaterialSymbol {
        id: marker
        x: root.inset + 2
        anchors.verticalCenter: parent.verticalCenter
        implicitSize: root.markerSize
        iconSize: Math.round(root.markerSize * 0.62)
        padding: 2
        shape: root.sent ? MaterialShape.Shape.Circle : root.failed ? MaterialShape.Shape.Cookie4Sided
            : root.phase === "sending" ? MaterialShape.Shape.Cookie7Sided : MaterialShape.Shape.Cookie9Sided
        text: root.sent ? "check" : root.phase === "handed" ? "send" : root.failed ? "priority_high" : root.phase === "incoming" ? "download"
            : root.source?.symbolOf(root.route) ?? "share"
        color: root.failed ? Appearance.m3colors.m3error : root.sent ? Appearance.m3colors.m3success : Appearance.colors.colPrimary
        colSymbol: root.failed ? Appearance.m3colors.m3onError : root.sent ? Appearance.m3colors.m3onSuccess : Appearance.colors.colOnPrimary
        Behavior on color {
            animation: Appearance.animation.elementMoveFast.colorAnimation.createObject(marker)
        }
    }
    StyledText {
        anchors.verticalCenter: parent.verticalCenter
        x: marker.x + root.markerSize + 9
        width: (away.visible ? away.x - 4 : percent.visible ? percent.x - 8 : root.width - 14) - x
        elide: Text.ElideRight
        maximumLineCount: 1
        textFormat: Text.PlainText
        font.pixelSize: Appearance.font.pixelSize.small
        font.variableAxes: Object.assign({}, Appearance.font.variableAxes.main, { wght: 660 })
        color: Appearance.colors.colOnLayer0
        text: {
            const count = root.source?.paths.length ?? 0;
            const destination = root.source?.destination ?? "";
            if (root.phase === "incoming")
                return Translation.tr("Incoming from %1").arg(LocalSend.currentTransfer?.sender ?? "");
            if (root.phase === "sending")
                return destination !== "" ? Translation.tr("Sending to %1").arg(destination) : Translation.tr("Sending…");
            if (root.phase === "handed")
                return Translation.tr("On its way");
            if (root.phase === "sent")
                return destination !== "" ? Translation.tr("Sent to %1").arg(destination) : Translation.tr("Sent");
            if (root.failed)
                return Translation.tr("Not sent");
            return count === 1 ? Translation.tr("1 file to send") : Translation.tr("%1 files to send").arg(count);
        }
    }
    StyledText {
        id: percent
        visible: root.progress >= 0
        anchors.verticalCenter: parent.verticalCenter
        anchors.right: parent.right
        anchors.rightMargin: 16
        text: Math.round(100 * Math.max(0, root.progress)) + "%"
        font.pixelSize: Appearance.font.pixelSize.small
        font.variableAxes: Object.assign({}, Appearance.font.variableAxes.main, { wght: 700 })
        font.features: ({ "tnum": 1 })
        color: Appearance.colors.colPrimary
    }
    RippleButton {
        id: away
        visible: root.phase === "ready" || root.failed
        anchors.verticalCenter: parent.verticalCenter
        anchors.right: parent.right
        anchors.rightMargin: 8
        implicitWidth: 28
        implicitHeight: 28
        buttonRadius: Appearance.rounding.full
        colBackground: "transparent"
        Accessible.name: Translation.tr("Discard")
        onClicked: root.source.discard()
        contentItem: MaterialSymbol {
            horizontalAlignment: Text.AlignHCenter
            verticalAlignment: Text.AlignVCenter
            text: "close"
            iconSize: 18
            color: Appearance.colors.colSubtext
        }
    }
}
