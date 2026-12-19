//@ pragma UseQApplication
//@ pragma Env QS_NO_RELOAD_POPUP=1
//@ pragma Env QT_QUICK_CONTROLS_STYLE=Basic

// Galeria de todos os controles da Fase 1 em todos os estados (§5.8).
// Passe MUSIC_SHOT=/caminho/para/gallery.png para gravar screenshot e sair.

import QtQuick
import QtQuick.Controls
import QtQuick.Layouts
import Quickshell
import qs.modules.common.widgets
import qs.music

ApplicationWindow {
    id: win
    visible: true
    width: 1280
    height: 860
    color: MusicStyle.colBackground

    readonly property string shotPath: Quickshell.env("MUSIC_SHOT") || ""

    Component.onCompleted: {
        MusicStyle.debugCentering = true;
    }

    Flickable {
        id: rootFlick
        anchors.fill: parent
        contentWidth: width
        contentHeight: grid.implicitHeight + MusicStyle.gapHuge * 2
        clip: true

        GridLayout {
            id: grid
            anchors.left: parent.left
            anchors.right: parent.right
            anchors.top: parent.top
            anchors.margins: MusicStyle.gapHuge
            columns: 2
            columnSpacing: MusicStyle.gap
            rowSpacing: MusicStyle.gap

            // Card 1: Botões com guias de centralização
            Rectangle {
                Layout.fillWidth: true
                Layout.alignment: Qt.AlignTop
                implicitHeight: btnCol.implicitHeight + MusicStyle.gapHuge * 2
                radius: MusicStyle.radiusHuge
                color: MusicStyle.colLayer1

                ColumnLayout {
                    id: btnCol
                    anchors.fill: parent
                    anchors.margins: MusicStyle.gapHuge
                    spacing: MusicStyle.gapLarge

                    StyledText {
                        text: "Botões · conteúdo centralizado"
                        font.family: MusicStyle.fontMain
                        font.pixelSize: MusicStyle.textSectionSize
                        font.weight: Font.DemiBold
                        color: MusicStyle.colOnSurface
                    }

                    Flow {
                        Layout.fillWidth: true
                        spacing: MusicStyle.gapSmall
                        MusicButton { kind: "filled"; symbol: "play_arrow"; label: "Tocar tudo"; fillIcon: true }
                        MusicButton { kind: "tonal"; symbol: "queue_music"; label: "Adicionar à fila" }
                        MusicButton { kind: "high"; label: "Ver lançamentos" }
                        MusicButton { kind: "text"; label: "Ver mais" }
                        MusicButton { kind: "layer"; symbol: "chevron_right"; label: "Próximos" }
                        MusicButton { kind: "error"; symbol: "logout"; label: "Sair" }
                        MusicButton { kind: "danger"; symbol: "delete"; label: "Excluir" }
                        MusicDashedButton { symbol: "add"; label: "Nova playlist" }
                        MusicButton { kind: "filled"; symbol: "check"; label: "Salvando…"; busy: true }
                    }

                    Row {
                        spacing: MusicStyle.gapSmall
                        MusicButton { size: MusicStyle.buttonHeightHero; kind: "filled"; symbol: "pause"; label: "PAUSAR"; fillIcon: true }
                    }

                    Row {
                        spacing: MusicStyle.gapSmall
                        MusicIconButton { size: MusicStyle.iconButtonSmall; iconPx: MusicStyle.iconNormal; kind: "tonal"; symbol: "favorite"; label: "Curtir"; fillIcon: true }
                        MusicIconButton { size: MusicStyle.iconButton; iconPx: MusicStyle.iconNormal; kind: "tonal"; symbol: "queue_music"; label: "Fila" }
                        MusicIconButton { size: MusicStyle.iconButtonPlay; iconPx: MusicStyle.iconXL; kind: "filled"; symbol: "pause"; label: "Pausar"; fillIcon: true }
                        MusicIconButton { size: MusicStyle.iconButtonWide; iconPx: MusicStyle.iconXL; kind: "tonal"; symbol: "skip_next"; label: "Próxima"; fillIcon: true }
                    }
                }
            }

            // Card 2: Chips, Segmentado, Keycap, Badge
            Rectangle {
                Layout.fillWidth: true
                Layout.alignment: Qt.AlignTop
                implicitHeight: ctrlCol.implicitHeight + MusicStyle.gapHuge * 2
                radius: MusicStyle.radiusHuge
                color: MusicStyle.colLayer1

                ColumnLayout {
                    id: ctrlCol
                    anchors.fill: parent
                    anchors.margins: MusicStyle.gapHuge
                    spacing: MusicStyle.gapLarge

                    StyledText {
                        text: "Chips, segmentado, badges e keycaps"
                        font.family: MusicStyle.fontMain
                        font.pixelSize: MusicStyle.textSectionSize
                        font.weight: Font.DemiBold
                        color: MusicStyle.colOnSurface
                    }

                    MusicChipRow {
                        Layout.fillWidth: true
                        selectedId: "all"
                        showClear: true
                        items: [
                            { id: "all", label: "Tudo" },
                            { id: "workout", label: "Treino" },
                            { id: "relax", label: "Relaxar" },
                            { id: "focus", label: "Foco" },
                            { id: "energy", label: "Energia" }
                        ]
                    }

                    MusicSegmented {
                        selectedId: "music"
                        items: [
                            { id: "music", label: "Música", symbol: "music_note" },
                            { id: "video", label: "Vídeo", symbol: "smart_display" }
                        ]
                    }

                    Row {
                        spacing: MusicStyle.gapSmall
                        MusicKeycap { text: "Ctrl F"; variant: "search" }
                        MusicKeycap { text: "Ctrl"; variant: "table" }
                        MusicKeycap { text: "Espaço"; variant: "table" }
                        MusicBadge { text: "Semente" }
                        MusicBadge { text: "Duplicada" }
                        MusicBadge { variant: "explicit" }
                        MusicBadge { text: "Indisponível"; variant: "error" }
                    }
                }
            }

            // Card 3: Campos de texto
            Rectangle {
                Layout.fillWidth: true
                Layout.alignment: Qt.AlignTop
                implicitHeight: fieldCol.implicitHeight + MusicStyle.gapHuge * 2
                radius: MusicStyle.radiusHuge
                color: MusicStyle.colLayer1

                ColumnLayout {
                    id: fieldCol
                    anchors.fill: parent
                    anchors.margins: MusicStyle.gapHuge
                    spacing: MusicStyle.gapLarge

                    StyledText {
                        text: "Campos"
                        font.family: MusicStyle.fontMain
                        font.pixelSize: MusicStyle.textSectionSize
                        font.weight: Font.DemiBold
                        color: MusicStyle.colOnSurface
                    }

                    MusicField {
                        Layout.fillWidth: true
                        label: "TÍTULO"
                        text: "Para codar"
                        maxLength: 150
                    }

                    MusicField {
                        Layout.fillWidth: true
                        label: "TÍTULO COM ERRO"
                        placeholder: "Digite um nome"
                        errorText: "O título é obrigatório"
                        maxLength: 150
                    }
                }
            }

            // Card 4: Capas e formas
            Rectangle {
                Layout.fillWidth: true
                Layout.alignment: Qt.AlignTop
                implicitHeight: mediaCol.implicitHeight + MusicStyle.gapHuge * 2
                radius: MusicStyle.radiusHuge
                color: MusicStyle.colLayer1

                ColumnLayout {
                    id: mediaCol
                    anchors.fill: parent
                    anchors.margins: MusicStyle.gapHuge
                    spacing: MusicStyle.gapLarge

                    StyledText {
                        text: "Capas e formas"
                        font.family: MusicStyle.fontMain
                        font.pixelSize: MusicStyle.textSectionSize
                        font.weight: Font.DemiBold
                        color: MusicStyle.colOnSurface
                    }

                    Row {
                        spacing: MusicStyle.gapLarge
                        MusicCover { size: MusicStyle.playerCover; radius: MusicStyle.radiusSmall }
                        MusicCover { size: MusicStyle.playerCover; shape: "Cookie12Sided" }
                        MusicShapeIcon { size: MusicStyle.sheetHeaderShape; shape: "Cookie9Sided"; symbol: "music_note" }
                        MusicShapeIcon {
                            size: MusicStyle.sheetHeaderShape
                            shape: "Flower"
                            symbol: "mood"
                            backgroundColor: MusicStyle.colTertiaryContainer
                            iconColor: MusicStyle.colOnTertiaryContainer
                        }
                        MusicShapeIcon {
                            size: MusicStyle.sheetHeaderShape
                            shape: "Sunny"
                            symbol: "favorite"
                            backgroundColor: MusicStyle.colSecondaryContainer
                            iconColor: MusicStyle.colOnSecondaryContainer
                        }
                    }
                }
            }
        }
    }

    Timer {
        running: win.shotPath.length > 0
        interval: 800
        onTriggered: {
            console.info("GRAB_START", win.shotPath);
            rootFlick.grabToImage(result => {
                const ok = result.saveToFile(win.shotPath);
                console.info("SHOT_SAVED", ok, win.shotPath);
                Qt.exit(0);
            });
        }
    }
}
