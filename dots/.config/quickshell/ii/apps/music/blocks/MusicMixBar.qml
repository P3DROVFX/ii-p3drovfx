pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Controls
import QtQuick.Layouts
import qs.services
import qs.music
import "../MusicMixLogic.js" as MixLogic

// Compact Material 3 Expressive toolbar for Spotify-style Pro DJ Mix Mode:
// - Mix toggle pill
// - 1-Click Auto-Remix (4 DJ Energy Arcs: Club, Wave, Harmonic, Chill)
// - Smart Reorder + Restore Original Order
// - Live DJ Deck console button
// - Export/Import JSON + Export Continuous DJ Set Audio (320kbps MP3 / WAV)
// - Non-blocking analysis & export progress pill
Rectangle {
    id: root

    property string playlistId: ""
    property string playlistTitle: ""
    property var tracks: []
    property bool compact: false
    property var scheme: null

    readonly property bool mixEnabled: root.playlistId.length > 0 && MusicMix.isMixEnabled(root.playlistId)
    readonly property bool hasCustomOrder: root.playlistId.length > 0 && MusicMix.hasCustomOrder(root.playlistId)
    readonly property var progress: root.playlistId.length > 0 ? MusicMix.analysis.progressOf(root.playlistId) : null
    readonly property bool analyzing: Boolean(root.progress && root.progress.active && root.progress.total > 0)
    readonly property int analyzedDone: Number(root.progress?.done || 0)
    readonly property int analyzedTotal: Number(root.progress?.total || 0)

    signal mixToggled(bool enabled)

    implicitHeight: flow.implicitHeight + MusicStyle.gapSmall * 2
    radius: MusicStyle.radiusLarge
    color: root.mixEnabled
        ? Qt.rgba(MusicStyle.sc(root.scheme, "colPrimaryContainer").r,
                  MusicStyle.sc(root.scheme, "colPrimaryContainer").g,
                  MusicStyle.sc(root.scheme, "colPrimaryContainer").b, 0.38)
        : MusicStyle.sc(root.scheme, "colLayer1")
    border.width: root.mixEnabled ? 1 : 0
    border.color: Qt.rgba(MusicStyle.sc(root.scheme, "colPrimary").r,
                          MusicStyle.sc(root.scheme, "colPrimary").g,
                          MusicStyle.sc(root.scheme, "colPrimary").b, 0.28)

    Behavior on color {
        enabled: MusicStyle.animate
        ColorAnimation { duration: MusicStyle.motionFast.duration }
    }

    Flow {
        id: flow
        anchors.left: parent.left
        anchors.right: parent.right
        anchors.verticalCenter: parent.verticalCenter
        anchors.leftMargin: MusicStyle.gap
        anchors.rightMargin: MusicStyle.gap
        spacing: MusicStyle.gapSmall

        MusicButton {
            id: mixToggleBtn
            kind: root.mixEnabled ? "filled" : "tonal"
            size: MusicStyle.buttonHeightSmall
            symbol: MusicMix.available ? "graphic_eq" : "warning"
            label: !MusicMix.available
                ? Translation.tr("Mixer no disponible")
                : (root.mixEnabled ? Translation.tr("Mix activo") : Translation.tr("Mixear"))
            tooltip: !MusicMix.available
                ? (MusicMix.dependencyMessage.length > 0
                    ? MusicMix.dependencyMessage
                    : Translation.tr("Faltan dependencias opcionales del Mixer (numpy, scipy, ffmpeg)"))
                : (root.mixEnabled
                    ? Translation.tr("Desactivar Mix (mantiene las transiciones guardadas)")
                    : Translation.tr("Activar transiciones DJ con BPM y tonalidad Camelot"))
            isEnabled: root.playlistId.length > 0 && root.tracks.length > 1 && (root.mixEnabled || MusicMix.available)
            onClicked: {
                if (!MusicMix.available && !root.mixEnabled) {
                    MusicMix.notifyUnavailable();
                    return;
                }
                const next = MusicMix.toggleMix(root.playlistId, root.tracks);
                root.mixToggled(next);
            }
        }

        // Clear missing-dependencies pill when optional Python/system packages are absent
        Rectangle {
            visible: !MusicMix.available
            height: MusicStyle.buttonHeightSmall
            implicitWidth: Math.min(root.width - 32, Math.ceil(depRow.implicitWidth) + 22)
            width: implicitWidth
            radius: height / 2
            color: MusicStyle.sc(root.scheme, "colLayer2")
            border.width: 1
            border.color: Qt.rgba(MusicStyle.sc(root.scheme, "colOnSurface").r,
                                  MusicStyle.sc(root.scheme, "colOnSurface").g,
                                  MusicStyle.sc(root.scheme, "colOnSurface").b, 0.14)

            RowLayout {
                id: depRow
                anchors.centerIn: parent
                spacing: 6
                MusicIcon {
                    symbol: "info"
                    size: 14
                    color: MusicStyle.sc(root.scheme, "colSubtext")
                }
                MusicText {
                    wrapMode: Text.NoWrap
                    elide: Text.ElideRight
                    text: MusicMix.dependencyMessage.length > 0
                        ? MusicMix.dependencyMessage
                        : Translation.tr("Instalá numpy, scipy y ffmpeg para habilitar el Mixer")
                    color: MusicStyle.sc(root.scheme, "colSubtext")
                    font.pixelSize: MusicStyle.textSmallSize - 1
                }
            }
        }

        // 1-Click Auto-Remix Set button (opens 4 DJ Energy Arc options)
        MusicButton {
            id: autoRemixBtn
            visible: root.mixEnabled && root.tracks.length >= 2
            kind: "filled"
            size: MusicStyle.buttonHeightSmall
            symbol: "bolt"
            label: root.compact ? Translation.tr("Remix") : Translation.tr("Auto-Remix")
            tooltip: Translation.tr("Crea un DJ Set completo automáticamente según arco de energía, BPM y frases")
            onClicked: autoRemixMenu.open()
        }

        MusicButton {
            visible: root.mixEnabled && root.tracks.length >= 3
            kind: "tonal"
            size: MusicStyle.buttonHeightSmall
            symbol: "auto_awesome"
            label: root.compact ? Translation.tr("Orden") : Translation.tr("Smart Reorder")
            tooltip: Translation.tr("Previsualizar y optimizar orden por BPM, armonía Camelot y energía")
            onClicked: MusicMix.openReorderPreview(root.playlistId, root.tracks, String(MusicPlayer.current?.videoId || ""))
        }

        // Open Live DJ Deck Console
        MusicButton {
            visible: root.mixEnabled
            kind: MusicMix.playback.djDeckOpen ? "filled" : "tonal"
            size: MusicStyle.buttonHeightSmall
            symbol: "tune"
            label: root.compact ? "DJ" : Translation.tr("DJ Deck")
            tooltip: Translation.tr("Abrir consola DJ en vivo (EQ Kill, Color Filter, FX Pads, Tempo, Mix Now)")
            onClicked: MusicMix.playback.djDeckOpen = !MusicMix.playback.djDeckOpen
        }

        MusicButton {
            visible: root.mixEnabled && root.hasCustomOrder
            kind: "tonal"
            size: MusicStyle.buttonHeightSmall
            symbol: "restore"
            label: root.compact ? "" : Translation.tr("Original")
            tooltip: Translation.tr("Restaurar el orden original de YouTube Music")
            onClicked: MusicMix.restoreOriginalOrder(root.playlistId)
        }

        // Export/Import Menu (JSON + 320kbps MP3/WAV Continuous DJ Set)
        MusicIconButton {
            id: ioMenuBtn
            visible: root.mixEnabled
            scheme: root.scheme
            kind: "tonal"
            size: MusicStyle.buttonHeightSmall
            iconPx: MusicStyle.iconSmall
            symbol: "more_vert"
            label: Translation.tr("Exportar / Importar Mix o Audio MP3")
            onClicked: ioMenu.open()
        }

        // Subtle async analysis progress pill
        Rectangle {
            visible: root.mixEnabled && (root.analyzing || MusicMix.files.exportActive)
            height: MusicStyle.buttonHeightSmall
            implicitWidth: Math.ceil(progRow.implicitWidth) + 28
            width: implicitWidth
            radius: height / 2
            color: MusicStyle.sc(root.scheme, "colLayer2")

            RowLayout {
                id: progRow
                anchors.centerIn: parent
                spacing: MusicStyle.gapSmall

                Rectangle {
                    Layout.preferredWidth: 8
                    Layout.preferredHeight: 8
                    radius: 4
                    color: MusicStyle.sc(root.scheme, "colPrimary")
                    SequentialAnimation on opacity {
                        running: root.mixEnabled && (root.analyzing || MusicMix.files.exportActive) && MusicStyle.animate
                        loops: Animation.Infinite
                        NumberAnimation { to: 0.25; duration: 550 }
                        NumberAnimation { to: 1.0; duration: 550 }
                    }
                }

                MusicText {
                    wrapMode: Text.NoWrap
                    text: MusicMix.files.exportActive
                        ? Translation.tr("Exportando set %1%").arg(Math.round(MusicMix.files.exportPercent))
                        : Translation.tr("Analizando %1/%2").arg(root.analyzedDone).arg(root.analyzedTotal)
                    color: MusicStyle.sc(root.scheme, "colSubtext")
                    font.pixelSize: MusicStyle.textSmallSize
                    font.weight: Font.Medium
                }

                Rectangle {
                    Layout.preferredWidth: 46
                    Layout.preferredHeight: 4
                    radius: 2
                    color: MusicStyle.sc(root.scheme, "colSurfaceHighest")
                    Rectangle {
                        width: parent.width * Math.max(0.08, Math.min(1.0,
                            MusicMix.files.exportActive
                                ? (MusicMix.files.exportPercent / 100.0)
                                : (root.analyzedDone / Math.max(1, root.analyzedTotal))
                        ))
                        height: parent.height
                        radius: 2
                        color: MusicStyle.sc(root.scheme, "colPrimary")
                        Behavior on width { enabled: MusicStyle.animate; NumberAnimation { duration: 220 } }
                    }
                }
            }
        }
    }

    // Auto-Remix Energy Arc Menu
    Menu {
        id: autoRemixMenu
        x: autoRemixBtn.x
        y: autoRemixBtn.y + autoRemixBtn.height + 6
        padding: 6
        background: Rectangle {
            implicitWidth: 255
            radius: MusicStyle.radiusLarge
            color: MusicStyle.colFloatingSurface
            border.width: 1
            border.color: Qt.rgba(MusicStyle.colOnSurface.r, MusicStyle.colOnSurface.g, MusicStyle.colOnSurface.b, 0.12)
        }
        Repeater {
            model: MixLogic.AUTO_REMIX_ARCS
            delegate: MenuItem {
                required property var modelData
                text: modelData.label
                onTriggered: MusicMix.autoRemix(root.playlistId, root.tracks, modelData.id)
            }
        }
    }

    // Export / Import JSON & Render Audio MP3/WAV Menu
    Menu {
        id: ioMenu
        x: Math.max(0, ioMenuBtn.x + ioMenuBtn.width - width)
        y: ioMenuBtn.y + ioMenuBtn.height + 6
        padding: 6
        background: Rectangle {
            implicitWidth: 245
            radius: MusicStyle.radiusLarge
            color: MusicStyle.colFloatingSurface
            border.width: 1
            border.color: Qt.rgba(MusicStyle.colOnSurface.r, MusicStyle.colOnSurface.g, MusicStyle.colOnSurface.b, 0.12)
        }
        MenuItem {
            text: Translation.tr("Exportar DJ Set como MP3 (320k)")
            enabled: !MusicMix.files.exportActive && root.tracks.length >= 2
            onTriggered: MusicMix.files.exportAudioSet(root.playlistId, root.playlistTitle, MusicMix.orderedTracks(root.playlistId, root.tracks), "mp3")
        }
        MenuItem {
            text: Translation.tr("Exportar DJ Set como WAV (Lossless)")
            enabled: !MusicMix.files.exportActive && root.tracks.length >= 2
            onTriggered: MusicMix.files.exportAudioSet(root.playlistId, root.playlistTitle, MusicMix.orderedTracks(root.playlistId, root.tracks), "wav")
        }
        MenuSeparator {}
        MenuItem {
            text: Translation.tr("Exportar proyecto Mix (.json)")
            onTriggered: MusicMix.files.exportMix(root.playlistId, root.playlistTitle)
        }
        MenuItem {
            text: Translation.tr("Importar proyecto Mix (.json)")
            onTriggered: MusicMix.files.importMix(root.playlistId)
        }
    }
}
