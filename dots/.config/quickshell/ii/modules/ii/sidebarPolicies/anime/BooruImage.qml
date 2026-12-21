import qs.services
import qs.services.imageBrowsers
import qs.modules.common
import qs.modules.common.functions
import qs.modules.common.utils
import qs.modules.common.widgets
import qs.modules.ii.clock.components
import QtQml
import QtQuick
import QtQuick.Controls
import QtQuick.Effects
import QtQuick.Layouts
import Quickshell
import Quickshell.Io
import Quickshell.Hyprland

Button {
    id: root
    property var imageData
    property var rowHeight
    property bool manualDownload: false
    property string previewDownloadPath
    property string downloadPath
    property string nsfwPath
    property string fileName: {
        const url = imageData?.file_url ?? "";
        return url ? decodeURIComponent(url.substring(url.lastIndexOf('/') + 1)) : "";
    }
    property string previewSourceUrl: root.imageData?.preview_url ?? root.imageData?.sample_url ?? root.imageData?.file_url ?? ""
    property string previewFileName: {
        const url = root.previewSourceUrl;
        const base = url ? decodeURIComponent(url.substring(url.lastIndexOf('/') + 1)) : "";
        return base || root.fileName;
    }
    property string filePath: `${root.previewDownloadPath}/${root.previewFileName}`
    property int maxTagStringLineLength: 50
    property real imageRadius: Appearance.rounding.normal

    property bool showActions: false
    ImageDownloaderProcess {
        id: imageDownloader
        running: root.manualDownload && root.previewSourceUrl.length > 0
        filePath: root.filePath
        sourceUrl: root.previewSourceUrl
        onDone: (path, width, height) => {
            imageObject.source = ""
            imageObject.source = path
            if (!modelData.width || !modelData.height) {
                modelData.width = width
                modelData.height = height
                modelData.aspect_ratio = width / height
            }
        }
    }

    StyledToolTip {
        text: {
            const dims = (root.imageData?.width && root.imageData?.height) ? `${root.imageData.width}×${root.imageData.height}` : "";
            const tags = root.imageData?.tags ? StringUtils.wordWrap(root.imageData.tags, root.maxTagStringLineLength) : "";
            return dims && tags ? `${dims}\n${tags}` : (dims || tags);
        }
    }

    onClicked: {
        if (root.showActions) {
            root.showActions = false;
        } else {
            const targetUrl = root.imageData?.post_url || root.imageData?.file_url;
            if (targetUrl) Qt.openUrlExternally(targetUrl);
        }
    }

    padding: 0
    horizontalPadding: 0
    verticalPadding: 0
    implicitWidth: root.rowHeight * modelData.aspect_ratio
    implicitHeight: root.rowHeight

    background: Rectangle {
        implicitWidth: root.rowHeight * modelData.aspect_ratio
        implicitHeight: root.rowHeight
        radius: root.imageRadius
        color: ClockStyle.colField
    }

    contentItem: Item {
        anchors.fill: parent

        Rectangle {
            id: imageMask
            anchors.fill: parent
            radius: root.imageRadius
            visible: false
            layer.enabled: true
        }

        StyledImage {
            id: imageObject
            anchors.fill: parent
            fillMode: Image.PreserveAspectCrop
            source: root.manualDownload ? "" : modelData.preview_url
            layer.enabled: true
            layer.effect: MultiEffect {
                maskEnabled: true
                maskSource: imageMask
                maskThresholdMin: 0.5
                maskSpreadAtMin: 1.0
            }
        }

        RippleButton {
            id: menuButton
            anchors.top: parent.top
            anchors.right: parent.right
            property real buttonSize: 32
            anchors.margins: 8
            implicitHeight: buttonSize
            implicitWidth: buttonSize
            padding: 0
            horizontalPadding: 0
            verticalPadding: 0

            buttonRadius: root.showActions ? Appearance.rounding.small : Appearance.rounding.full
            buttonRadiusPressed: Appearance.rounding.verysmall
            colBackground: ColorUtils.applyAlpha(ClockStyle.colSheet, 0.78)
            colBackgroundHover: ColorUtils.applyAlpha(ClockStyle.colSheet, 0.94)
            colBackgroundActive: ClockStyle.colSecondaryContainer
            colRipple: ClockStyle.colSecondaryContainerActive

            contentItem: Item {
                MaterialSymbol {
                    anchors.centerIn: parent
                    iconSize: 18
                    color: ClockStyle.colOnSurface
                    text: root.showActions ? "close" : "more_vert"
                }
            }

            onClicked: {
                root.showActions = !root.showActions
            }
        }

        Loader {
            id: contextMenuLoader
            active: root.showActions
            anchors.top: menuButton.bottom
            anchors.right: parent.right
            anchors.margins: 8

            sourceComponent: Item {
                width: contextMenu.width
                height: contextMenu.height

                StyledRectangularShadow {
                    target: contextMenu
                }
                Rectangle {
                    id: contextMenu
                    anchors.centerIn: parent
                    opacity: root.showActions ? 1 : 0
                    visible: opacity > 0
                    radius: Appearance.rounding.normal
                    color: ClockStyle.colSheet
                    implicitHeight: contextMenuColumnLayout.implicitHeight + 12
                    implicitWidth: contextMenuColumnLayout.implicitWidth + 12

                    Behavior on opacity {
                        enabled: !ClockStyle.reducedMotion
                        animation: ClockStyle.motionFast.numberAnimation.createObject(this)
                    }

                    ColumnLayout {
                        id: contextMenuColumnLayout
                        anchors.centerIn: parent
                        spacing: 2

                        MenuButton {
                            id: openFileLinkButton
                            Layout.fillWidth: true
                            buttonText: Translation.tr("Open file link")
                            onClicked: {
                                root.showActions = false
                                Hyprland.dispatch("hl.config({cursor = {no_warps = true}})")
                                Qt.openUrlExternally(root.imageData.file_url)
                                Hyprland.dispatch("hl.config({cursor = {no_warps = false}})")
                            }
                        }
                        MenuButton {
                            id: copyUrlButton
                            visible: Boolean(root.imageData?.file_url)
                            Layout.fillWidth: true
                            buttonText: Translation.tr("Copy image URL")
                            onClicked: {
                                root.showActions = false
                                Quickshell.clipboardText = root.imageData.file_url
                            }
                        }
                        MenuButton {
                            id: sourceButton
                            visible: root.imageData.source && root.imageData.source.length > 0
                            Layout.fillWidth: true
                            buttonText: Translation.tr("Go to source (%1)").arg(StringUtils.getDomain(root.imageData.source))
                            enabled: root.imageData.source && root.imageData.source.length > 0
                            onClicked: {
                                root.showActions = false
                                Hyprland.dispatch("hl.config({cursor = {no_warps = true}})")
                                Qt.openUrlExternally(root.imageData.source)
                                Hyprland.dispatch("hl.config({cursor = {no_warps = false}})")
                            }
                        }
                        MenuButton {
                            id: downloadButton
                            Layout.fillWidth: true
                            buttonText: Translation.tr("Download")
                            onClicked: {
                                root.showActions = false;
                                const targetPath = root.imageData.is_nsfw ? root.nsfwPath : root.downloadPath;
                                Quickshell.execDetached(["bash", "-c",
                                    `mkdir -p '${targetPath}' && curl -sSL -A '${Booru.apiClientUserAgent}' '${root.imageData.file_url}' -o '${targetPath}/${root.fileName}' && notify-send '${Translation.tr("Download complete")}' '${targetPath}/${root.fileName}' -a 'Shell'`
                                ])
                            }
                        }
                    }
                }
            }
        }
    }
}
