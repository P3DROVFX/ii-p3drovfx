pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Layouts
import Quickshell.Widgets
import qs.services
import qs.modules.common
import qs.modules.common.widgets
import ".."
import "../FileManagerFormat.js" as Fmt

/**
 * Starred / Favorites Bento Block matching Home.tsx:Favorites.
 *
 * Adaptive colored tiles (compact horizontal rows for 1-3 items, dense 2/3-col grid
 * for 4-6 items) with image thumbnails, folder icons, and parent location context
 * to minimize wasted negative space.
 */
ColumnLayout {
    id: root

    required property var store
    property int paneIndex: 0

    readonly property var starredItems: {
        const paths = (root.store?.starredPaths ?? []).slice(0, 6);
        const out = [];
        const hues = ["primary", "tertiary", "blue", "amber", "violet", "rose"];
        const imgExts = { jpg: true, jpeg: true, png: true, webp: true, gif: true, avif: true, bmp: true };
        for (let i = 0; i < paths.length; i++) {
            const p = String(paths[i] ?? "");
            if (!p) continue;
            const trimmed = p.replace(/\/+$/, "");
            const sl = trimmed.lastIndexOf("/");
            const name = sl >= 0 ? trimmed.slice(sl + 1) : trimmed;
            const parPath = sl > 0 ? trimmed.slice(0, sl) : "/";
            const parParts = parPath.split("/").filter(Boolean);
            const parentLabel = parParts.length > 0 ? parParts[parParts.length - 1] : "/";
            const dot = name.lastIndexOf(".");
            const hasExt = dot > 0 && !name.startsWith(".");
            const ext = hasExt ? name.slice(dot + 1).toLowerCase() : "";
            const isImage = hasExt && !!imgExts[ext];
            const custom = root.store?.folderIcons?.[p] ?? null;
            out.push({
                path: p,
                name: name,
                parentLabel: parentLabel,
                typeLabel: hasExt ? ext.toUpperCase() : Translation.tr("Folder"),
                isDir: !hasExt,
                isImage: isImage,
                icon: custom?.icon || (isImage ? "image" : (hasExt ? "description" : "folder")),
                hue: custom?.hue || hues[i % hues.length]
            });
        }
        return out;
    }

    readonly property bool useHorizontalList: root.starredItems.length > 0 && root.starredItems.length <= 3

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

    // Adaptive colored tiles grid (horizontal rows for 1-3 items, compact grid for 4-6 items)
    GridLayout {
        visible: root.starredItems.length > 0
        Layout.fillWidth: true
        Layout.fillHeight: true
        columns: root.useHorizontalList ? 1 : (root.width > 380 ? 3 : 2)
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
                buttonRadius: favTile.hovered ? 30 : 22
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

                    // Horizontal layout for 1-3 starred items (eliminates vertical void)
                    RowLayout {
                        visible: root.useHorizontalList
                        anchors.fill: parent
                        anchors.leftMargin: 14
                        anchors.rightMargin: 14
                        anchors.topMargin: 10
                        anchors.bottomMargin: 10
                        spacing: 12

                        ClippingRectangle {
                            Layout.alignment: Qt.AlignVCenter
                            Layout.preferredWidth: root.starredItems.length === 3 ? 44 : 54
                            Layout.preferredHeight: Layout.preferredWidth
                            radius: 16
                            color: Qt.alpha(favTile.hTok.onContainer, 0.14)

                            Image {
                                anchors.fill: parent
                                visible: favTile.modelData.isImage
                                source: favTile.modelData.isImage ? ("file://" + favTile.modelData.path) : ""
                                fillMode: Image.PreserveAspectCrop
                                asynchronous: true
                                cache: false
                                autoTransform: true
                                smooth: true
                                sourceSize: Qt.size(128, 128)
                            }

                            MaterialSymbol {
                                anchors.centerIn: parent
                                visible: !favTile.modelData.isImage
                                text: favTile.modelData.icon
                                iconSize: root.starredItems.length === 3 ? 22 : 26
                                fill: 1
                                color: favTile.hTok.onContainer
                            }
                        }

                        ColumnLayout {
                            Layout.fillWidth: true
                            Layout.alignment: Qt.AlignVCenter
                            spacing: 3

                            StyledText {
                                Layout.fillWidth: true
                                maximumLineCount: 1
                                elide: Text.ElideRight
                                text: favTile.modelData.name
                                font.pixelSize: 14
                                font.weight: Font.Bold
                                font.variableAxes: FileManagerStyle.axesRound
                                color: favTile.hTok.onContainer
                            }

                            StyledText {
                                Layout.fillWidth: true
                                maximumLineCount: 1
                                elide: Text.ElideRight
                                text: `${favTile.modelData.typeLabel} · ${favTile.modelData.parentLabel}`
                                font.pixelSize: 12
                                font.weight: Font.Medium
                                opacity: 0.78
                                color: favTile.hTok.onContainer
                            }
                        }

                        MaterialSymbol {
                            Layout.alignment: Qt.AlignVCenter
                            text: "chevron_right"
                            iconSize: 18
                            opacity: 0.65
                            color: favTile.hTok.onContainer
                        }
                    }

                    // Compact tile layout for 4-6 starred items
                    ColumnLayout {
                        visible: !root.useHorizontalList
                        anchors.fill: parent
                        anchors.margins: 11
                        spacing: 4

                        RowLayout {
                            Layout.fillWidth: true
                            spacing: 6

                            ClippingRectangle {
                                Layout.preferredWidth: 34
                                Layout.preferredHeight: 34
                                radius: 11
                                color: Qt.alpha(favTile.hTok.onContainer, 0.14)

                                Image {
                                    anchors.fill: parent
                                    visible: favTile.modelData.isImage
                                    source: favTile.modelData.isImage ? ("file://" + favTile.modelData.path) : ""
                                    fillMode: Image.PreserveAspectCrop
                                    asynchronous: true
                                    cache: false
                                    autoTransform: true
                                    smooth: true
                                    sourceSize: Qt.size(128, 128)
                                }

                                MaterialSymbol {
                                    anchors.centerIn: parent
                                    visible: !favTile.modelData.isImage
                                    text: favTile.modelData.icon
                                    iconSize: 19
                                    fill: 1
                                    color: favTile.hTok.onContainer
                                }
                            }

                            Item { Layout.fillWidth: true }

                            StyledText {
                                text: favTile.modelData.typeLabel
                                font.pixelSize: 10
                                font.weight: Font.Bold
                                font.variableAxes: FileManagerStyle.axesCondensed
                                opacity: 0.70
                                color: favTile.hTok.onContainer
                            }
                        }

                        Item { Layout.fillHeight: true }

                        StyledText {
                            Layout.fillWidth: true
                            maximumLineCount: 1
                            elide: Text.ElideRight
                            text: favTile.modelData.name
                            font.pixelSize: 13
                            font.weight: Font.Bold
                            color: favTile.hTok.onContainer
                        }

                        StyledText {
                            Layout.fillWidth: true
                            maximumLineCount: 1
                            elide: Text.ElideRight
                            text: favTile.modelData.parentLabel
                            font.pixelSize: 11
                            opacity: 0.72
                            color: favTile.hTok.onContainer
                        }
                    }
                }
            }
        }
    }
}
