import qs
import qs.services
import qs.services.imageBrowsers
import qs.modules.common
import qs.modules.common.widgets
import qs.modules.common.functions
import qs.modules.ii.clock.components
import qs.modules.ii.sidebarPolicies
import QtQuick
import QtQuick.Controls
import QtQuick.Layouts
import Quickshell
import Quickshell.Hyprland

Rectangle {
    id: root
    signal openSettingsRequested(string providerId)

    property var responseData
    property var tagInputField

    property string previewDownloadPath
    property string downloadPath
    property string nsfwPath

    property real availableWidth: parent ? parent.width : 360
    property real rowTooShortThreshold: 190
    property real imageSpacing: 6
    property real responsePadding: 10

    anchors.left: parent?.left
    anchors.right: parent?.right
    implicitHeight: columnLayout.implicitHeight + root.responsePadding * 2

    Component.onCompleted: {
        if (parent) availableWidth = parent.width
    }

    Connections {
        target: parent
        function onWidthChanged() {
            updateWidthTimer.restart()
        }
    }

    Timer {
        id: updateWidthTimer
        interval: 100
        onTriggered: {
            if (parent) availableWidth = parent.width
        }
    }

    radius: Appearance.rounding.large
    color: ClockStyle.colPane

    ColumnLayout {
        id: columnLayout
        anchors.left: parent.left
        anchors.right: parent.right
        anchors.top: parent.top
        anchors.margins: responsePadding
        spacing: root.imageSpacing

        // Header
        RowLayout {
            Layout.fillWidth: true
            spacing: 8

            Rectangle {
                id: providerNameWrapper
                color: ClockStyle.colSecondaryContainer
                radius: Appearance.rounding.full
                implicitWidth: providerName.implicitWidth + 20
                implicitHeight: 28
                Layout.alignment: Qt.AlignVCenter

                StyledText {
                    id: providerName
                    anchors.centerIn: parent
                    verticalAlignment: Text.AlignVCenter
                    font.family: ClockStyle.fontTitle
                    font.variableAxes: ClockStyle.axesTitle
                    font.pixelSize: Appearance.font.pixelSize.small
                    color: ClockStyle.colOnSecondaryContainer
                    text: Booru.providers[root.responseData.provider]?.name ?? root.responseData.provider
                }
            }

            Item { Layout.fillWidth: true }

            StyledText {
                id: pageNumber
                visible: root.responseData.page != "" && root.responseData.page > 0
                Layout.alignment: Qt.AlignVCenter
                verticalAlignment: Text.AlignVCenter
                font.pixelSize: Appearance.font.pixelSize.smaller
                font.weight: Font.Medium
                color: ClockStyle.colSubtext
                text: Translation.tr("Page %1").arg(root.responseData.page)
            }
        }

        // Tag strip
        StyledFlickable {
            id: tagsFlickable
            visible: root.responseData.tags.length > 0
            Layout.alignment: Qt.AlignLeft
            Layout.fillWidth: true
            implicitHeight: tagRowLayout.implicitHeight
            contentWidth: tagRowLayout.implicitWidth
            clip: true

            RowLayout {
                id: tagRowLayout
                spacing: 6

                Repeater {
                    id: tagRepeater
                    model: root.responseData.tags

                    RippleButton {
                        required property string modelData
                        implicitHeight: 28
                        implicitWidth: tagChipLbl.implicitWidth + 18
                        padding: 0
                        horizontalPadding: 0
                        verticalPadding: 0
                        buttonRadius: Appearance.rounding.full
                        buttonRadiusPressed: Appearance.rounding.small
                        colBackground: ClockStyle.colField
                        colBackgroundHover: ClockStyle.colFieldHover
                        colBackgroundActive: Appearance.colors.colLayer2Active
                        colRipple: Appearance.colors.colLayer2Active

                        onClicked: {
                            if (root.tagInputField.text.length !== 0) root.tagInputField.text += " "
                            root.tagInputField.text += modelData
                        }

                        contentItem: Item {
                            StyledText {
                                id: tagChipLbl
                                anchors.centerIn: parent
                                verticalAlignment: Text.AlignVCenter
                                font.pixelSize: Appearance.font.pixelSize.smaller
                                font.weight: Font.Medium
                                color: ClockStyle.colOnSurface
                                text: modelData
                            }
                        }
                    }
                }
            }
        }

        // Message (empty / system / error)
        StyledText {
            id: messageText
            Layout.fillWidth: true
            Layout.topMargin: 2
            visible: root.responseData.message.length > 0
            font.pixelSize: Appearance.font.pixelSize.small
            color: root.responseData.isError ? ClockStyle.colError : ClockStyle.colSubtext
            text: root.responseData.message
            wrapMode: Text.WordWrap
            textFormat: Text.MarkdownText
            onLinkActivated: (link) => {
                Qt.openUrlExternally(link)
                GlobalStates.policiesPanelOpen = false
            }
            PointingHandLinkHover {}
        }

        // Inline API Key button when auth is required
        RippleButton {
            visible: Boolean(root.responseData.needsAuth)
            Layout.alignment: Qt.AlignLeft
            Layout.topMargin: 2
            implicitHeight: 38
            implicitWidth: authBtnRow.implicitWidth + 28
            padding: 0
            horizontalPadding: 0
            verticalPadding: 0
            buttonRadius: Appearance.rounding.full
            buttonRadiusPressed: Appearance.rounding.small
            colBackground: ClockStyle.colPrimary
            colBackgroundHover: ClockStyle.colPrimaryHover
            colBackgroundActive: ClockStyle.colPrimaryActive
            colRipple: ClockStyle.colPrimaryActive
            onClicked: root.openSettingsRequested(root.responseData.provider)

            contentItem: Item {
                RowLayout {
                    id: authBtnRow
                    anchors.centerIn: parent
                    spacing: 6
                    MaterialSymbol {
                        Layout.alignment: Qt.AlignVCenter
                        text: "key"
                        iconSize: 18
                        color: ClockStyle.colOnPrimary
                    }
                    StyledText {
                        Layout.alignment: Qt.AlignVCenter
                        verticalAlignment: Text.AlignVCenter
                        text: Translation.tr("Configure API Key")
                        font.pixelSize: Appearance.font.pixelSize.small
                        font.weight: Font.DemiBold
                        color: ClockStyle.colOnPrimary
                    }
                }
            }
        }

        // Image masonry rows
        Repeater {
            model: ScriptModel {
                values: {
                    let i = 0;
                    let rows = [];
                    const responseList = root.responseData.images;
                    const minRowHeight = rowTooShortThreshold;
                    const availableImageWidth = Math.max(100, availableWidth - (responsePadding * 2));

                    while (i < responseList.length) {
                        let row = {
                            height: 0,
                            images: [],
                        };
                        let j = i;
                        let combinedAspect = 0;
                        let rowHeight = 0;

                        while (j < responseList.length) {
                            combinedAspect += responseList[j].aspect_ratio;
                            let imagesInRow = j - i + 1;
                            let totalSpacing = root.imageSpacing * (imagesInRow - 1);
                            let rowAvailableWidth = availableImageWidth - totalSpacing;
                            rowHeight = rowAvailableWidth / combinedAspect;
                            if (rowHeight < minRowHeight) {
                                combinedAspect -= responseList[j].aspect_ratio;
                                imagesInRow -= 1;
                                totalSpacing = root.imageSpacing * (imagesInRow - 1);
                                rowAvailableWidth = availableImageWidth - totalSpacing;
                                rowHeight = rowAvailableWidth / combinedAspect;
                                break;
                            }
                            j++;
                        }

                        if (j === i) {
                            row.images.push(responseList[i]);
                            row.height = availableImageWidth / responseList[i].aspect_ratio;
                            rows.push(row);
                            i++;
                        } else {
                            for (let k = i; k < j; k++) {
                                row.images.push(responseList[k]);
                            }
                            let imagesInRow = j - i;
                            let totalSpacing = root.imageSpacing * (imagesInRow - 1);
                            let rowAvailableWidth = availableImageWidth - totalSpacing;
                            row.height = rowAvailableWidth / combinedAspect;
                            rows.push(row);
                            i = j;
                        }
                    }
                    return rows;
                }
            }
            delegate: RowLayout {
                id: imageRow
                required property var modelData
                property var rowHeight: modelData.height
                spacing: root.imageSpacing

                Repeater {
                    model: modelData.images
                    delegate: BooruImage {
                        required property var modelData
                        imageData: modelData
                        rowHeight: imageRow.rowHeight
                        imageRadius: imageRow.modelData.images.length == 1 ? Appearance.rounding.large : Appearance.rounding.normal
                        manualDownload: ["danbooru", "nekos.best", "t.alcy.cc", "zerochan"].includes(root.responseData.provider)
                        previewDownloadPath: root.previewDownloadPath
                        downloadPath: root.downloadPath
                        nsfwPath: root.nsfwPath
                    }
                }
            }
        }

        // Next page / Load more button (perfectly centered M3E pill)
        RippleButton {
            id: nextPageButton
            readonly property bool isRandomProvider: Boolean(Booru.providers[root.responseData.provider]?.randomOnly)
            visible: root.responseData.page != "" && root.responseData.page > 0 && root.responseData.images.length > 0

            Layout.alignment: Qt.AlignRight
            Layout.topMargin: 4
            implicitHeight: 36
            implicitWidth: nextPageRow.implicitWidth + 26
            padding: 0
            horizontalPadding: 0
            verticalPadding: 0
            buttonRadius: Appearance.rounding.full
            buttonRadiusPressed: Appearance.rounding.small
            colBackground: ClockStyle.colSecondaryContainer
            colBackgroundHover: ClockStyle.colSecondaryContainerHover
            colBackgroundActive: ClockStyle.colSecondaryContainerActive
            colRipple: ClockStyle.colSecondaryContainerActive

            onClicked: {
                if (isRandomProvider) {
                    tagInputField.text = `${responseData.tags.join(" ")}`
                } else {
                    tagInputField.text = `${responseData.tags.join(" ")} ${parseInt(root.responseData.page) + 1}`
                }
                tagInputField.accept()
            }

            contentItem: Item {
                RowLayout {
                    id: nextPageRow
                    anchors.centerIn: parent
                    spacing: 4
                    StyledText {
                        Layout.alignment: Qt.AlignVCenter
                        verticalAlignment: Text.AlignVCenter
                        font.pixelSize: Appearance.font.pixelSize.small
                        font.weight: Font.DemiBold
                        text: nextPageButton.isRandomProvider ? Translation.tr("Load more") : Translation.tr("Next page")
                        color: ClockStyle.colOnSecondaryContainer
                    }
                    MaterialSymbol {
                        Layout.alignment: Qt.AlignVCenter
                        iconSize: 18
                        color: ClockStyle.colOnSecondaryContainer
                        text: nextPageButton.isRandomProvider ? "refresh" : "chevron_right"
                    }
                }
            }
        }
    }
}
