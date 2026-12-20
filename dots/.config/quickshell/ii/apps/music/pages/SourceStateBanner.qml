pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Layouts
import qs.services
import qs.music

// Status banners shared across Local and Server pages:
// - Server offline banner (error container, retry button)
// - Local scanning banner (progress indicator)
// - General source error banner
Column {
    id: root
    spacing: MusicStyle.gapSmall

    readonly property bool isOffline: MusicSources.isServer && MusicSources.currentOffline
    readonly property bool isScanning: MusicSources.local && MusicSources.scanning
    readonly property bool hasError: !MusicSources.online && !isOffline && MusicSources.error.length > 0
    readonly property bool active: isOffline || isScanning || hasError

    visible: active

    // Offline server banner
    Rectangle {
        width: parent.width
        visible: root.isOffline
        radius: MusicStyle.bannerRadius
        color: MusicStyle.colErrorContainer
        implicitHeight: offlineRow.implicitHeight + MusicStyle.gap * 2

        RowLayout {
            id: offlineRow
            anchors.left: parent.left
            anchors.right: parent.right
            anchors.verticalCenter: parent.verticalCenter
            anchors.margins: MusicStyle.gap
            spacing: MusicStyle.gap

            MusicIcon {
                symbol: "cloud_off"
                size: MusicStyle.iconLarge
                color: MusicStyle.colOnErrorContainer
            }
            ColumnLayout {
                Layout.fillWidth: true
                spacing: 2
                MusicText {
                    Layout.fillWidth: true
                    text: Translation.tr("%1 is offline. Showing what was already loaded.").arg(MusicSources.name)
                    textFormat: Text.PlainText
                    wrapMode: Text.Wrap
                    color: MusicStyle.colOnErrorContainer
                    font.pixelSize: MusicStyle.textBodySize
                    font.weight: MusicStyle.textLabelWeight
                }
            }
            MusicButton {
                kind: "filled"
                symbol: "refresh"
                label: Translation.tr("Try again")
                size: MusicStyle.buttonHeightSmall
                onClicked: {
                    if (MusicSources.isServer)
                        MusicSources.mutate({ op: "sourceReconnect", serverId: MusicSources.current });
                    else
                        MusicSources.refresh();
                }
            }
        }
    }

    // Local scanning banner
    Rectangle {
        width: parent.width
        visible: root.isScanning
        radius: MusicStyle.bannerRadius
        color: MusicStyle.colLayer1
        implicitHeight: scanCol.implicitHeight + MusicStyle.gap * 2

        ColumnLayout {
            id: scanCol
            anchors.left: parent.left
            anchors.right: parent.right
            anchors.verticalCenter: parent.verticalCenter
            anchors.margins: MusicStyle.gap
            spacing: MusicStyle.gapSmall

            RowLayout {
                Layout.fillWidth: true
                spacing: MusicStyle.gapSmall
                MusicIcon {
                    symbol: "sync"
                    size: MusicStyle.iconMedium
                    color: MusicStyle.colPrimary
                    RotationAnimation on rotation {
                        running: root.isScanning
                        loops: Animation.Infinite
                        from: 0
                        to: 360
                        duration: 1200
                    }
                }
                MusicText {
                    Layout.fillWidth: true
                    text: Translation.tr("Scanning files")
                    textFormat: Text.PlainText
                    color: MusicStyle.colOnSurface
                    font.pixelSize: MusicStyle.textLabelSize
                    font.weight: MusicStyle.textLabelWeight
                }
                MusicText {
                    visible: MusicSources.scanTotal > 0 || MusicSources.scanCurrent > 0
                    text: MusicSources.scanTotal > 0
                        ? Translation.tr("%1 / %2").arg(MusicSources.scanCurrent).arg(MusicSources.scanTotal)
                        : String(MusicSources.scanCurrent)
                    textFormat: Text.PlainText
                    color: MusicStyle.colSubtext
                    font.pixelSize: MusicStyle.textSmallSize
                    font.features: MusicStyle.tabular
                }
            }

            Rectangle {
                Layout.fillWidth: true
                height: 4
                radius: 2
                color: MusicStyle.colLayer2
                clip: true
                readonly property bool determinate: MusicSources.scanTotal > 0
                Rectangle {
                    id: scanBar
                    readonly property real progress: parent.determinate
                        ? Math.max(0, Math.min(1, MusicSources.scanCurrent / MusicSources.scanTotal))
                        : 0
                    x: parent.determinate ? 0 : scanAnimX
                    property real scanAnimX: 0
                    width: parent.determinate ? parent.width * progress : parent.width * 0.35
                    height: parent.height
                    radius: 2
                    color: MusicStyle.colPrimary
                    SequentialAnimation on scanAnimX {
                        running: root.isScanning && MusicSources.scanTotal <= 0
                        loops: Animation.Infinite
                        NumberAnimation {
                            from: -scanBar.width
                            to: scanBar.parent ? scanBar.parent.width : 400
                            duration: 1400
                            easing.type: Easing.InOutCubic
                        }
                    }
                }
            }

            MusicText {
                Layout.fillWidth: true
                text: Translation.tr("You can keep listening meanwhile. Songs appear as they are read.")
                textFormat: Text.PlainText
                wrapMode: Text.Wrap
                color: MusicStyle.colSubtext
                font.pixelSize: MusicStyle.textSmallSize
            }
        }
    }

    // Generic source error banner
    Rectangle {
        width: parent.width
        visible: root.hasError
        radius: MusicStyle.bannerRadius
        color: MusicStyle.colErrorContainer
        implicitHeight: errRow.implicitHeight + MusicStyle.gap * 2

        RowLayout {
            id: errRow
            anchors.left: parent.left
            anchors.right: parent.right
            anchors.verticalCenter: parent.verticalCenter
            anchors.margins: MusicStyle.gap
            spacing: MusicStyle.gap

            MusicIcon {
                symbol: "error"
                size: MusicStyle.iconLarge
                color: MusicStyle.colOnErrorContainer
            }
            MusicText {
                Layout.fillWidth: true
                text: MusicSources.error
                textFormat: Text.PlainText
                wrapMode: Text.Wrap
                color: MusicStyle.colOnErrorContainer
                font.pixelSize: MusicStyle.textBodySize
            }
            MusicButton {
                kind: "tonal"
                symbol: "refresh"
                label: Translation.tr("Try again")
                size: MusicStyle.buttonHeightSmall
                onClicked: MusicSources.refresh()
            }
        }
    }
}
