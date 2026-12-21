pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Layouts
import qs.modules.common.widgets
import qs.services
import qs.texteditor

/**
 * Document-level banner (conflict on disk, deleted, read-only warning, save/load error) (§8.5).
 * At most one banner is shown per document.
 */
Rectangle {
    id: root

    required property TeStore store
    readonly property TeDocument doc: store.activeDoc
    readonly property string kind: doc ? doc.bannerKind : ""
    readonly property bool isError: kind === "error"

    visible: kind.length > 0
    implicitHeight: visible ? Math.max(64, bannerRow.implicitHeight + 24) : 0
    radius: TeStyle.radiusBanner
    color: isError ? TeStyle.colErrorContainer : TeStyle.colTertiaryContainer

    RowLayout {
        id: bannerRow
        anchors.left: parent.left
        anchors.right: parent.right
        anchors.verticalCenter: parent.verticalCenter
        anchors.leftMargin: 16
        anchors.rightMargin: 16
        spacing: 14

        TeShapeBadge {
            badgeSize: 36
            icon: root.isError ? "error" : (root.kind === "conflict" ? "sync_problem" : "warning")
            iconSize: 18
            colBackground: root.isError ? TeStyle.colError : TeStyle.colTertiary
            colIcon: root.isError ? TeStyle.colOnError : TeStyle.colOnTertiary
        }

        ColumnLayout {
            Layout.fillWidth: true
            spacing: 2

            StyledText {
                Layout.fillWidth: true
                text: root.doc ? root.doc.bannerTitle : ""
                font.family: TeStyle.fontMain
                font.pixelSize: TeStyle.sizeBody
                font.weight: Font.DemiBold
                font.variableAxes: TeStyle.axesDemiBold
                color: root.isError ? TeStyle.colOnErrorContainer : TeStyle.colOnTertiaryContainer
                elide: Text.ElideRight
            }

            StyledText {
                visible: text.length > 0
                Layout.fillWidth: true
                text: root.doc ? root.doc.bannerMessage : ""
                font.family: TeStyle.fontMain
                font.pixelSize: TeStyle.sizeCaption
                color: Qt.alpha(root.isError ? TeStyle.colOnErrorContainer : TeStyle.colOnTertiaryContainer, 0.85)
                wrapMode: Text.WordWrap
            }
        }

        // Actions for external conflict (§8.5)
        Row {
            visible: root.kind === "conflict"
            spacing: 8

            TeButton {
                label: root.doc && root.doc.compareActive ? Translation.tr("Hide compare") : Translation.tr("Compare")
                variant: "dashedTertiary"
                onClicked: if (root.doc) root.store.applyExternalAction(root.doc.docId, "compare")
            }

            TeButton {
                label: Translation.tr("Keep mine")
                variant: "dashedTertiary"
                onClicked: if (root.doc) root.store.applyExternalAction(root.doc.docId, "keepMine")
            }

            TeButton {
                label: Translation.tr("Load from disk")
                variant: "tertiary"
                onClicked: if (root.doc) root.store.applyExternalAction(root.doc.docId, "loadFromDisk")
            }
        }

        // Actions for error (SaveFailed / LoadFailed)
        Row {
            visible: root.isError
            spacing: 8

            TeButton {
                visible: Boolean(root.doc && root.doc.state === "SaveFailed")
                label: Translation.tr("Try again")
                variant: "dashedError"
                onClicked: if (root.doc) root.store.requestSave(root.doc.docId)
            }

            TeButton {
                visible: Boolean(root.doc && root.doc.state === "SaveFailed")
                label: Translation.tr("Save as…")
                variant: "filled"
                onClicked: if (root.doc) root.store.openSheet("saveAs", { docId: root.doc.docId })
            }
        }

        // Actions for deleted on disk
        Row {
            visible: root.kind === "deleted"
            spacing: 8

            TeButton {
                label: Translation.tr("Save")
                variant: "tertiary"
                onClicked: if (root.doc) root.store.requestSave(root.doc.docId)
            }
        }

        // Dismiss button for warning / error banners
        TeIconButton {
            visible: root.kind === "warning" || root.kind === "error"
            symbol: "close"
            iconSize: 20
            variant: "ghost"
            colContent: root.isError ? TeStyle.colOnErrorContainer : TeStyle.colOnTertiaryContainer
            tooltip: Translation.tr("Dismiss")
            onClicked: if (root.doc) root.store.dismissBanner(root.doc.docId)
        }
    }
}
