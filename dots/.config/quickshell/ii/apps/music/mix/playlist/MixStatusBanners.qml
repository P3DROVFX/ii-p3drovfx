// Mix state banners matching MixAnalisando and MixEstados prototypes:
// - Analysing banner (tertiaryContainer pill with MixWave and "X of Y")
// - Missing dependencies card (MixDepsCard)
// - Per-song failure banners (errorContainer, "Couldn't listen to %1", Try again)
// - Needs at least 2 songs banner (layer2, playlist_add, Add)
import QtQuick
import QtQuick.Layouts
import qs.modules.common.widgets
import qs.services
import qs.music

ColumnLayout {
    id: root

    property string playlistId: ""
    property var tracks: []
    property bool own: false
    property bool mixWanted: false
    property bool showDepsCard: !MusicMix.available && root.mixWanted
    property bool showNeed2: root.mixWanted && MusicMix.available && root.tracks.length < 2

    // True until the analysing banner is gone: the toolbar takes its place after that.
    readonly property bool analysisShown: analysisBanner.visible
    signal addSongsRequested()
    // The missing packages are there now: the page turns on the Mix that was asked for.
    signal mixerReady()

    readonly property var progress: root.playlistId.length > 0 ? MusicMix.analysis.progressOf(root.playlistId) : null
    readonly property bool analyzing: {
        void MusicMix.analysis.progressVersion;
        return Boolean(root.progress && root.progress.active && root.progress.total > 0);
    }
    readonly property int doneCount: Number(root.progress?.done || 0)
    readonly property int totalCount: Number(root.progress?.total || 0)

    readonly property var failedTracks: {
        void MusicMix.analysis.errorVersion;
        const out = [];
        const list = Array.from(root.tracks || []);
        for (let i = 0; i < list.length; i++) {
            const t = list[i];
            const vid = String(t?.videoId || "");
            // A set of an hour is left out on purpose: trying again would not help.
            const error = vid ? MusicMix.analysis.errorOf(vid) : "";
            if (error && error !== "too_long") out.push(t);
        }
        return out;
    }

    spacing: 8

    // Analysing wavy progress banner (64px tall, replaces toolbar while analysing)
    Item {
        id: analysisBanner
        Layout.fillWidth: true
        // Shrinks to the toolbar's height while it leaves, so the songs below do not jump.
        implicitHeight: visible ? 48 + 16 * opacity : 0
        visible: root.analyzing || opacity > 0.01
        opacity: root.analyzing ? 1 : 0
        clip: true

        Behavior on opacity {
            enabled: MusicStyle.animate
            NumberAnimation { duration: MusicStyle.motion.duration; easing.type: Easing.OutCubic }
        }
        Rectangle {
            anchors.fill: parent
            radius: 32
            color: MusicStyle.colTertiaryContainer

            RowLayout {
                anchors.fill: parent
                anchors.leftMargin: 22
                anchors.rightMargin: 22
                spacing: 16

                MusicText {
                    text: Translation.tr("Listening to songs to find BPM and key")
                    font.pixelSize: 15
                    font.weight: 700
                    color: MusicStyle.colOnTertiaryContainer
                    elide: Text.ElideRight
                    Layout.maximumWidth: parent.width * 0.55
                }

                MixWave {
                    Layout.fillWidth: true
                    Layout.preferredHeight: 20
                    value: Math.max(0.05, Math.min(1.0, root.doneCount / Math.max(1, root.totalCount)))
                    running: root.analyzing
                    activeColor: MusicStyle.colOnTertiaryContainer
                    trackColor: Qt.rgba(MusicStyle.colOnTertiaryContainer.r,
                                        MusicStyle.colOnTertiaryContainer.g,
                                        MusicStyle.colOnTertiaryContainer.b, 0.35)
                }

                MusicText {
                    text: Translation.tr("%1 of %2").arg(root.doneCount).arg(root.totalCount)
                    font.pixelSize: 20
                    axes: MusicStyle.axesMixNumber
                    font.features: MusicStyle.tabular
                    color: MusicStyle.colOnTertiaryContainer
                }
            }
        }
    }

    MixDepsCard {
        Layout.fillWidth: true
        visible: root.showDepsCard
        onReady: root.mixerReady()
    }

    // Per-song analysis failure banners
    Repeater {
        model: root.failedTracks
        delegate: Rectangle {
            required property var modelData
            Layout.fillWidth: true
            height: 60
            radius: 30
            color: MusicStyle.colErrorContainer

            RowLayout {
                anchors.fill: parent
                anchors.leftMargin: 20
                anchors.rightMargin: 10
                spacing: 12

                MusicIcon {
                    symbol: "graphic_eq"
                    filled: MusicStyle.mixIconFilled
                    size: 22
                    color: MusicStyle.colOnSurface
                }

                MusicText {
                    Layout.fillWidth: true
                    text: Translation.tr("Couldn't listen to %1").arg(String(modelData?.title || ""))
                    font.pixelSize: 15
                    font.weight: 650
                    color: MusicStyle.colOnSurface
                    elide: Text.ElideRight
                }

                RippleButton {
                    implicitHeight: 44
                    implicitWidth: retryLbl.implicitWidth + 28
                    buttonRadius: 22
                    colBackground: "transparent"
                    colBackgroundHover: Qt.rgba(MusicStyle.colOnSurface.r, MusicStyle.colOnSurface.g, MusicStyle.colOnSurface.b, 0.08)
                    colRipple: Qt.rgba(MusicStyle.colOnSurface.r, MusicStyle.colOnSurface.g, MusicStyle.colOnSurface.b, 0.14)
                    Accessible.name: Translation.tr("Retry listening")
                    onClicked: MusicMix.analysis.retryTrack(root.playlistId, modelData)
                    contentItem: MusicText {
                        horizontalAlignment: Text.AlignHCenter
                        verticalAlignment: Text.AlignVCenter
                        id: retryLbl
                        text: Translation.tr("Retry listening")
                        font.pixelSize: 15
                        font.weight: 650
                        color: MusicStyle.colPrimary
                    }
                }
            }
        }
    }

    // Needs at least 2 songs banner
    Rectangle {
        Layout.fillWidth: true
        visible: root.showNeed2
        height: 60
        radius: 30
        color: MusicStyle.colLayer2

        RowLayout {
            anchors.fill: parent
            anchors.leftMargin: 20
            anchors.rightMargin: 10
            spacing: 12

            MusicIcon {
                symbol: "playlist_add"
                filled: MusicStyle.mixIconFilled
                size: 22
                color: MusicStyle.colOnSurface
            }

            MusicText {
                Layout.fillWidth: true
                text: Translation.tr("Mix needs at least 2 songs")
                font.pixelSize: 15
                font.weight: 650
                color: MusicStyle.colOnSurface
                elide: Text.ElideRight
            }

            RippleButton {
                visible: root.own
                implicitHeight: 44
                implicitWidth: addLbl.implicitWidth + 28
                buttonRadius: 22
                colBackground: "transparent"
                colBackgroundHover: MusicStyle.colLayer2Hover
                colRipple: MusicStyle.colLayer2Active
                Accessible.name: Translation.tr("Add")
                onClicked: root.addSongsRequested()
                contentItem: MusicText {
                    horizontalAlignment: Text.AlignHCenter
                    verticalAlignment: Text.AlignVCenter
                    id: addLbl
                    text: Translation.tr("Add")
                    font.pixelSize: 15
                    font.weight: 650
                    color: MusicStyle.colPrimary
                }
            }
        }
    }
}
