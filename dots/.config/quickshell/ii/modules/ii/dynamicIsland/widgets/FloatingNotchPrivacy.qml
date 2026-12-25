pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Layouts
import qs
import qs.services
import qs.modules.common
import qs.modules.common.widgets

/**
 * A sensor was just taken: which one, and by whom.
 *
 * Only ever on screen for the announcement (see PrivacySource); the rest of the time the
 * activity is a dot beside the clock, drawn by the resting face, or a bubble (PrivacyExpanded).
 */
Item {
    id: root
    anchors.fill: parent

    property bool isExpanded: false

    // The island's controller, found the way the other legacy faces find their host.
    readonly property var source: {
        let node = root.parent;
        while (node && !node.hasOwnProperty("controller"))
            node = node.parent;
        return node && node.controller ? node.controller.sources.privacy : null;
    }
    readonly property string kind: root.source ? root.source.announcedKind : ""
    readonly property string apps: root.source ? root.source.announcedApps : ""

    // ── Contracted: the announcement ─────────────────────────────────────────
    RowLayout {
        visible: !root.isExpanded
        anchors.fill: parent
        anchors.leftMargin: 10
        anchors.rightMargin: 16
        spacing: 10

        Rectangle {
            Layout.alignment: Qt.AlignVCenter
            implicitWidth: Math.max(22, Math.min(30, root.height - 10))
            implicitHeight: implicitWidth
            radius: width / 2
            // The bar's indicator colour, not the per-sensor palette phones use: one
            // surface for one state, and the badge reads the same in the bar and here.
            color: Appearance.colors.colTertiary

            MaterialSymbol {
                anchors.centerIn: parent
                text: Privacy.iconFor(root.kind)
                fill: 1
                iconSize: Math.round(parent.width * 0.58)
                color: Appearance.colors.colOnTertiary
            }
        }

        StyledText {
            Layout.fillWidth: true
            Layout.alignment: Qt.AlignVCenter
            text: root.apps !== ""
                ? Translation.tr("%1 · %2").arg(root.apps).arg(Privacy.labelFor(root.kind))
                : Translation.tr("%1 in use").arg(Privacy.labelFor(root.kind))
            elide: Text.ElideRight
            maximumLineCount: 1
            font.family: Appearance.font.family.title
            font.pixelSize: Appearance.font.pixelSize.smaller
            font.weight: Font.Bold
            color: Appearance.colors.colOnLayer0
        }
    }
}
