pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Layouts
import qs.services
import qs.music

// Single shared active & queued downloads card used by DownloadsPage and HistoryPage.
// Keeps cancelling the current download and clearing the queue as separate actions.
ColumnLayout {
    id: root
    spacing: MusicStyle.gapSmall

    property bool showQueue: false
    property bool showViewButton: false
    // Narrow window: the buttons keep only their icon, so the song name still fits.
    readonly property bool compact: root.width < MusicStyle.topBarCompactWidth

    function kindLabel(kind): string {
        if (kind === "album") return Translation.tr("Album");
        if (kind === "playlist") return Translation.tr("Playlist");
        return Translation.tr("Song");
    }

    visible: !!MusicDownloads.activeJob || (root.showQueue && MusicDownloads.jobQueue.length > 0)

    Rectangle {
        Layout.fillWidth: true
        visible: !!MusicDownloads.activeJob
        implicitHeight: activeCol.implicitHeight + MusicStyle.gap * 2
        radius: MusicStyle.bannerRadius
        color: MusicStyle.colLayer1

        ColumnLayout {
            id: activeCol
            anchors.left: parent.left
            anchors.right: parent.right
            anchors.verticalCenter: parent.verticalCenter
            anchors.margins: MusicStyle.gapLarge
            spacing: MusicStyle.gapSmall

            RowLayout {
                Layout.fillWidth: true
                spacing: MusicStyle.gap
                MusicIcon {
                    symbol: "downloading"
                    size: MusicStyle.iconMedium
                    color: MusicStyle.colPrimary
                }
                ColumnLayout {
                    Layout.fillWidth: true
                    spacing: 2
                    MusicText {
                        Layout.fillWidth: true
                        text: MusicDownloads.currentTrackTitle || MusicDownloads.activeJob?.title || Translation.tr("Downloading…")
                        textFormat: Text.PlainText
                        elide: Text.ElideRight
                        color: MusicStyle.colOnSurface
                        font.pixelSize: MusicStyle.textLabelSize
                        font.weight: MusicStyle.textSectionWeight
                    }
                    MusicText {
                        Layout.fillWidth: true
                        text: {
                            const parts = [];
                            if (MusicDownloads.totalTracks > 1)
                                parts.push(Translation.tr("Track %1/%2").arg(MusicDownloads.currentIndex + 1).arg(MusicDownloads.totalTracks));
                            if (MusicDownloads.activeJob?.title && MusicDownloads.totalTracks > 1)
                                parts.push(MusicDownloads.activeJob.title);
                            if (MusicDownloads.queuedCount > 0)
                                parts.push(Translation.tr("%1 queued").arg(MusicDownloads.queuedCount));
                            return parts.length > 0 ? parts.join(" · ") : Translation.tr("Downloading…");
                        }
                        textFormat: Text.PlainText
                        elide: Text.ElideRight
                        color: MusicStyle.colSubtext
                        font.pixelSize: MusicStyle.textSmallSize
                    }
                }
                MusicText {
                    text: Math.max(0, Math.min(100, Math.round(MusicDownloads.trackPercent))) + "%"
                    color: MusicStyle.colPrimary
                    font.pixelSize: MusicStyle.textSmallSize
                    font.weight: Font.DemiBold
                    font.features: MusicStyle.tabular
                }
                MusicIconButton {
                    visible: root.compact
                    kind: "tonal"
                    symbol: "cancel"
                    label: Translation.tr("Cancel")
                    onClicked: MusicDownloads.cancelCurrent()
                }
                MusicIconButton {
                    visible: root.compact && root.showViewButton
                    kind: "filled"
                    symbol: "history"
                    label: Translation.tr("View")
                    onClicked: MusicDownloads.openPanel()
                }
                MusicButton {
                    visible: !root.compact
                    kind: "tonal"
                    symbol: "cancel"
                    label: Translation.tr("Cancel")
                    onClicked: MusicDownloads.cancelCurrent()
                }
                MusicButton {
                    visible: !root.compact && root.showViewButton
                    kind: "filled"
                    symbol: "history"
                    label: Translation.tr("View")
                    onClicked: MusicDownloads.openPanel()
                }
            }

            Rectangle {
                Layout.fillWidth: true
                height: 6
                radius: 3
                color: MusicStyle.colSurfaceHighest
                Rectangle {
                    height: parent.height
                    width: Math.max(0, Math.min(1, MusicDownloads.trackPercent / 100)) * parent.width
                    radius: 3
                    color: MusicStyle.colPrimary
                    Behavior on width {
                        enabled: MusicStyle.animate
                        NumberAnimation { duration: MusicStyle.motionFast.duration }
                    }
                }
            }
        }
    }

    RowLayout {
        Layout.fillWidth: true
        visible: root.showQueue && MusicDownloads.jobQueue.length > 0
        spacing: MusicStyle.gapSmall
        MusicText {
            Layout.fillWidth: true
            text: Translation.tr("Queued (%1)").arg(MusicDownloads.jobQueue.length)
            color: MusicStyle.colSubtext
            font.pixelSize: MusicStyle.textCaptionSize
            font.weight: Font.Bold
            font.letterSpacing: MusicStyle.textCaptionTracking
        }
        MusicButton {
            kind: "text-surface"
            size: 30
            symbol: "clear_all"
            label: Translation.tr("Clear queue")
            onClicked: MusicDownloads.clearQueue()
        }
    }

    Repeater {
        model: root.showQueue ? MusicDownloads.jobQueue : []
        Rectangle {
            required property var modelData
            Layout.fillWidth: true
            implicitHeight: qRow.implicitHeight + MusicStyle.gapSmall * 2
            radius: MusicStyle.listRowRadius
            color: MusicStyle.colLayer1
            RowLayout {
                id: qRow
                anchors.fill: parent
                anchors.margins: MusicStyle.gapSmall
                anchors.leftMargin: MusicStyle.gap
                anchors.rightMargin: MusicStyle.gap
                spacing: MusicStyle.gapSmall
                MusicIcon {
                    symbol: "schedule"
                    size: MusicStyle.iconNormal
                    color: MusicStyle.colSubtext
                }
                MusicText {
                    Layout.fillWidth: true
                    text: modelData.title || ""
                    textFormat: Text.PlainText
                    elide: Text.ElideRight
                    color: MusicStyle.colOnSurface
                    font.pixelSize: MusicStyle.textLabelSize
                }
                MusicText {
                    text: Translation.tr("Queued") + " · " + root.kindLabel(modelData.kind)
                    color: MusicStyle.colSubtext
                    font.pixelSize: MusicStyle.textCaptionSize
                }
            }
        }
    }
}
