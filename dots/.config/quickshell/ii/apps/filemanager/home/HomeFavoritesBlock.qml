pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Layouts
import qs.services
import qs.modules.common
import qs.modules.common.widgets
import ".."
import "../FileManagerFormat.js" as Fmt

/**
 * Starred / Favorites Bento Block matching Home.tsx:Favorites.
 *
 * Negative-space colored tiles (22px -> 34px hover radius morph) for real
 * store.starredPaths, with clean empty state when nothing is starred yet.
 */
ColumnLayout {
    id: root

    required property var store
    property int paneIndex: 0

    readonly property var starredItems: {
        const paths = (root.store?.starredPaths ?? []).slice(0, 6);
        const out = [];
        const hues = ["primary", "tertiary", "blue", "amber", "violet", "rose"];
        for (let i = 0; i < paths.length; i++) {
            const p = String(paths[i] ?? "");
            if (!p) continue;
            const trimmed = p.replace(/\/+$/, "");
            const sl = trimmed.lastIndexOf("/");
            const name = sl >= 0 ? trimmed.slice(sl + 1) : trimmed;
            const hasExt = name.indexOf(".") > 0 && !name.startsWith(".");
            const custom = root.store?.folderIcons?.[p] ?? null;
            out.push({
                path: p,
                name: name,
                isDir: !hasExt,
                icon: custom?.icon || (hasExt ? "description" : "folder"),
                hue: custom?.hue || hues[i % hues.length]
            });
        }
        return out;
    }

    spacing: 8

    RowLayout {
        Layout.fillWidth: true
        Layout.leftMargin: 4
        Layout.rightMargin: 4

        StyledText {
            Layout.fillWidth: true
            text: Translation.tr("Starred")
            font.family: FileManagerStyle.fontTitle
            font.pixelSize: 22
            font.variableAxes: FileManagerStyle.axesDisplay
            color: FileManagerStyle.colOnSurface
        }

        RippleButton {
            implicitHeight: 30
            implicitWidth: allRow.implicitWidth + 18
            buttonRadius: 15
            padding: 0
            colBackground: "transparent"
            colBackgroundHover: Qt.alpha(FileManagerStyle.colPrimary, 0.12)
            onClicked: root.store.navigate("starred", root.paneIndex)

            contentItem: Item {
                anchors.fill: parent
                Row {
                    id: allRow
                    anchors.centerIn: parent
                    spacing: 2
                    StyledText { anchors.verticalCenter: parent.verticalCenter; text: Translation.tr("All"); font.pixelSize: 12; font.weight: Font.Bold; color: FileManagerStyle.colPrimary }
                    MaterialSymbol { anchors.verticalCenter: parent.verticalCenter; text: "chevron_right"; iconSize: 17; color: FileManagerStyle.colPrimary }
                }
            }
        }
    }

    // Empty state card when no starred paths yet
    Rectangle {
        visible: root.starredItems.length === 0
        Layout.fillWidth: true
        Layout.fillHeight: true
        radius: 26
        color: FileManagerStyle.colSurfaceContainer

        Column {
            anchors.centerIn: parent
            spacing: 6
            MaterialSymbol { anchors.horizontalCenter: parent.horizontalCenter; text: "star"; iconSize: 28; color: FileManagerStyle.colSubtext }
            StyledText {
                anchors.horizontalCenter: parent.horizontalCenter
                text: Translation.tr("Star files or folders for quick access")
                font.pixelSize: 12
                color: FileManagerStyle.colSubtext
            }
        }
    }

    // Negative-space colored tiles grid
    GridLayout {
        visible: root.starredItems.length > 0
        Layout.fillWidth: true
        Layout.fillHeight: true
        columns: root.width > 380 ? 3 : 2
        columnSpacing: 8
        rowSpacing: 8

        Repeater {
            model: root.starredItems

            delegate: RippleButton {
                id: favTile
                required property var modelData
                readonly property var hTok: FileManagerStyle.hueTokens(modelData.hue)

                Layout.fillWidth: true
                Layout.fillHeight: true
                buttonRadius: favTile.hovered ? 34 : 22
                padding: 0
                colBackground: hTok.container
                colBackgroundHover: hTok.container
                onClicked: {
                    const p = String(modelData.path);
                    if (modelData.isDir) {
                        root.store.navigate(p, root.paneIndex);
                    } else {
                        const sl = p.lastIndexOf("/");
                        if (sl > 0) {
                            root.store.navigate(p.slice(0, sl), root.paneIndex);
                            root.store.setSel([p], p, root.paneIndex);
                        }
                    }
                }

                Behavior on buttonRadius {
                    enabled: !FileManagerStyle.reducedMotion
                    animation: FileManagerStyle.motionDefault.numberAnimation.createObject(this)
                }

                contentItem: Item {
                    anchors.fill: parent
                    ColumnLayout {
                        anchors.fill: parent
                        anchors.margins: 12
                        spacing: 4

                        MaterialSymbol {
                            text: favTile.modelData.icon
                            iconSize: 24
                            fill: 1
                            color: favTile.hTok.onContainer
                        }

                        Item { Layout.fillHeight: true }

                        StyledText {
                            Layout.fillWidth: true
                            maximumLineCount: 2
                            wrapMode: Text.WrapAnywhere
                            elide: Text.ElideRight
                            text: favTile.modelData.name
                            font.pixelSize: 12
                            font.weight: Font.Bold
                            color: favTile.hTok.onContainer
                        }
                    }
                }
            }
        }
    }
}
