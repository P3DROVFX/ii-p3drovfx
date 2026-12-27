// Mix state banners matching MixAnalisando and MixEstados prototypes:
// - Analysing banner (tertiaryContainer pill with MixWave and "X of Y")
// - Missing dependencies card (tertiaryContainer, extension_off, command, Copy + Check again)
// - Per-song failure banners (errorContainer, "Couldn't listen to %1", Try again)
// - Needs at least 2 songs banner (layer2, playlist_add, Add)
import QtQuick
import QtQuick.Layouts
import Quickshell
import qs.modules.common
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
            if (vid && MusicMix.analysis.errorOf(vid).length > 0) out.push(t);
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

    // Missing dependencies card
    Rectangle {
        id: depsCard
        Layout.fillWidth: true
        visible: root.showDepsCard
        implicitHeight: depsCol.implicitHeight + 44
        radius: MusicStyle.radiusHuge
        color: MusicStyle.colTertiaryContainer

        readonly property string installCmd: MusicMix.backend.dependencyInstallHint.length > 0
            ? MusicMix.backend.dependencyInstallHint
            : "ii-p3drovfx deps"

        readonly property string missingText: {
            const miss = Array.from(MusicMix.backend.missingDependencies || []);
            if (miss.length === 0) {
                return MusicMix.dependencyMessage.length > 0
                    ? MusicMix.dependencyMessage
                    : Translation.tr("Missing numpy and ffmpeg. The rest of the app works normally.");
            }
            if (miss.length === 1)
                return Translation.tr("Missing %1. The rest of the app works normally.").arg(miss[0]);
            const head = miss.slice(0, -1).join(", ");
            const last = miss[miss.length - 1];
            return Translation.tr("Missing %1 and %2. The rest of the app works normally.").arg(head).arg(last);
        }

        ColumnLayout {
            id: depsCol
            anchors.left: parent.left
            anchors.right: parent.right
            anchors.top: parent.top
            anchors.leftMargin: 24
            anchors.rightMargin: 24
            anchors.topMargin: 22
            spacing: 8

            MusicIcon {
                symbol: "extension_off"
                filled: MusicStyle.mixIconFilled
                size: 32
                color: MusicStyle.colOnTertiaryContainer
            }

            MusicText {
                Layout.fillWidth: true
                text: {
                    const n = Array.from(MusicMix.backend.missingDependencies || []).length;
                    if (n === 1) return Translation.tr("Mix needs one more piece");
                    if (n === 2) return Translation.tr("Mix needs two more pieces");
                    return Translation.tr("Mix needs a few more pieces");
                }
                font.pixelSize: 26
                font.letterSpacing: -0.4
                axes: MusicStyle.axesMixTitle
                lineHeightMode: Text.FixedHeight
                lineHeight: 30
                color: MusicStyle.colOnTertiaryContainer
                wrapMode: Text.WordWrap
            }

            MusicText {
                Layout.fillWidth: true
                text: depsCard.missingText
                font.pixelSize: 15
                font.weight: 450
                color: MusicStyle.colOnTertiaryContainer
                wrapMode: Text.WordWrap
            }

            Rectangle {
                Layout.topMargin: 4
                implicitHeight: 34
                implicitWidth: cmdLbl.implicitWidth + 28
                radius: 12
                color: Qt.rgba(MusicStyle.colOnTertiaryContainer.r,
                               MusicStyle.colOnTertiaryContainer.g,
                               MusicStyle.colOnTertiaryContainer.b, 0.14)

                MusicText {
                    id: cmdLbl
                    anchors.centerIn: parent
                    text: depsCard.installCmd
                    font.family: Appearance.font.family.monospace
                    font.pixelSize: 14
                    font.weight: 600
                    color: MusicStyle.colOnTertiaryContainer
                }
            }

            RowLayout {
                Layout.topMargin: 8
                spacing: 6

                RippleButton {
                    implicitHeight: 48
                    implicitWidth: copyRow.implicitWidth + 40
                    buttonRadius: 24
                    colBackground: MusicStyle.colOnTertiaryContainer
                    colBackgroundHover: Qt.darker(MusicStyle.colOnTertiaryContainer, 1.1)
                    colRipple: Qt.darker(MusicStyle.colOnTertiaryContainer, 1.2)
                    Accessible.name: Translation.tr("Copy command")
                    onClicked: {
                        Quickshell.clipboardText = depsCard.installCmd;
                        MusicStore.toast(Translation.tr("Command copied"), "content_copy", "info", "", null);
                    }
                    contentItem: Item {
                        RowLayout {
                            id: copyRow
                            anchors.centerIn: parent
                            spacing: 8
                            MusicIcon {
                                symbol: "content_copy"
                                filled: MusicStyle.mixIconFilled
                                size: 20
                                color: MusicStyle.colTertiaryContainer
                            }
                            MusicText {
                                text: Translation.tr("Copy command")
                                font.pixelSize: 15
                                font.weight: 650
                                color: MusicStyle.colTertiaryContainer
                            }
                        }
                    }
                }

                RippleButton {
                    implicitHeight: 48
                    implicitWidth: checkLbl.implicitWidth + 32
                    buttonRadius: 24
                    colBackground: "transparent"
                    colBackgroundHover: Qt.rgba(MusicStyle.colOnTertiaryContainer.r,
                                                MusicStyle.colOnTertiaryContainer.g,
                                                MusicStyle.colOnTertiaryContainer.b, 0.10)
                    colRipple: Qt.rgba(MusicStyle.colOnTertiaryContainer.r,
                                       MusicStyle.colOnTertiaryContainer.g,
                                       MusicStyle.colOnTertiaryContainer.b, 0.16)
                    Accessible.name: Translation.tr("Check again")
                    onClicked: MusicMix.backend.reprobe(null)
                    contentItem: MusicText {
                        horizontalAlignment: Text.AlignHCenter
                        verticalAlignment: Text.AlignVCenter
                        id: checkLbl
                        text: Translation.tr("Check again")
                        font.pixelSize: 15
                        font.weight: 650
                        color: MusicStyle.colOnTertiaryContainer
                    }
                }
            }
        }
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
