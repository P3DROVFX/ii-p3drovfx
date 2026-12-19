//@ pragma UseQApplication
//@ pragma Env QS_NO_RELOAD_POPUP=1
//@ pragma Env QT_QUICK_CONTROLS_STYLE=Basic

// Teste de centralização dos botões (§5.8).
//   qs -p ~/.config/quickshell/ii/apps/music/tests/centering.qml
// Também pode ser executado offscreen com QT_QPA_PLATFORM=offscreen.

import QtQuick
import QtQuick.Controls
import Quickshell
import qs.modules.common.widgets
import qs.music

ApplicationWindow {
    id: win
    visible: true
    width: 1100
    height: 820
    color: MusicStyle.colBackground

    // Sonda de carregamento da fonte Material Symbols (§5.8 item 1)
    MaterialSymbol {
        id: fontProbe
        visible: false
        text: "home"
        iconSize: 24
    }

    Flow {
        id: container
        anchors.fill: parent
        anchors.margins: MusicStyle.windowPadding
        spacing: MusicStyle.gap

        // Todos os kinds (§5.5)
        MusicButton { objectName: "btn_filled"; kind: "filled"; symbol: "play_arrow"; label: "Reproduzir"; fillIcon: true }
        MusicButton { objectName: "btn_tonal"; kind: "tonal"; symbol: "queue_music"; label: "Adicionar à fila" }
        MusicButton { objectName: "btn_high"; kind: "high"; label: "Ver lançamentos" }
        MusicButton { objectName: "btn_text"; kind: "text"; label: "Ver mais" }
        MusicButton { objectName: "btn_layer"; kind: "layer"; symbol: "chevron_right"; label: "Próximos" }
        MusicButton { objectName: "btn_onpc"; kind: "onpc"; symbol: "auto_awesome"; label: "Abrir Recap" }
        MusicButton { objectName: "btn_onpc_soft"; kind: "onpc-soft"; label: "Mais" }
        MusicButton { objectName: "btn_ontc"; kind: "ontc"; symbol: "play_arrow"; label: "Ouvir" }
        MusicButton { objectName: "btn_ontc_soft"; kind: "ontc-soft"; symbol: "library_add"; label: "Salvar" }
        MusicButton { objectName: "btn_error"; kind: "error"; symbol: "logout"; label: "Sair" }
        MusicButton { objectName: "btn_danger"; kind: "danger"; symbol: "delete"; label: "Excluir" }
        MusicDashedButton { objectName: "btn_dashed"; symbol: "add"; label: "Adicionar outra vez" }

        // Todos os tamanhos (§5.2)
        MusicButton { objectName: "btn_40"; size: MusicStyle.buttonHeightSmall; symbol: "play_arrow"; label: "OK" }
        MusicButton { objectName: "btn_44"; size: MusicStyle.buttonHeight; symbol: "play_arrow"; label: "Tocar tudo" }
        MusicButton { objectName: "btn_48"; size: MusicStyle.buttonHeightMedium; symbol: "check"; label: "Salvar" }
        MusicButton { objectName: "btn_52"; size: MusicStyle.buttonHeightLarge; symbol: "play_arrow"; label: "Reproduzir" }
        MusicButton { objectName: "btn_88"; size: MusicStyle.buttonHeightHero; symbol: "pause"; label: "PAUSAR"; fillIcon: true }

        // Sem ícone e busy
        MusicButton { objectName: "btn_noicon"; label: "OK" }
        MusicButton { objectName: "btn_busy"; symbol: "check"; label: "Salvando…"; busy: true }

        // Stretch em larguras 200 e 360
        MusicButton { objectName: "btn_stretch_200"; stretch: true; width: 200; symbol: "check"; label: "Concluído" }
        MusicButton { objectName: "btn_stretch_360"; stretch: true; width: 360; size: MusicStyle.buttonHeightLarge; symbol: "play_arrow"; label: "Reproduzir" }

        // MusicIconButton em todos os tamanhos
        MusicIconButton { objectName: "ib_36"; size: MusicStyle.iconButtonTiny; iconPx: MusicStyle.iconSmall; symbol: "close"; label: "Fechar" }
        MusicIconButton { objectName: "ib_40"; size: MusicStyle.iconButtonSmall; iconPx: MusicStyle.iconNormal; kind: "tonal"; symbol: "favorite"; label: "Curtir"; fillIcon: true }
        MusicIconButton { objectName: "ib_44"; size: MusicStyle.iconButton; iconPx: MusicStyle.iconNormal; kind: "tonal"; symbol: "queue_music"; label: "Fila" }
        MusicIconButton { objectName: "ib_48"; size: MusicStyle.iconButtonMedium; iconPx: MusicStyle.iconMedium; kind: "tonal"; symbol: "edit"; label: "Editar" }
        MusicIconButton { objectName: "ib_52"; size: MusicStyle.iconButtonLarge; iconPx: MusicStyle.iconMedium; kind: "filled"; symbol: "pause"; label: "Pausar"; fillIcon: true }
        MusicIconButton { objectName: "ib_56"; size: MusicStyle.iconButtonPlay; iconPx: MusicStyle.iconXL; kind: "filled"; symbol: "pause"; label: "Pausar"; fillIcon: true }
        MusicIconButton { objectName: "ib_88"; size: MusicStyle.iconButtonWide; iconPx: MusicStyle.iconXL; kind: "tonal"; symbol: "skip_next"; label: "Próxima"; fillIcon: true }
        MusicIconButton { objectName: "ib_120"; size: MusicStyle.iconButtonHero; iconPx: MusicStyle.iconHero; kind: "filled"; symbol: "play_arrow"; label: "Tocar"; fillIcon: true }
    }

    function findChildByObjectName(parentItem, name) {
        if (!parentItem) return null;
        if (parentItem.objectName === name) return parentItem;
        for (let i = 0; i < parentItem.children.length; i++) {
            const found = findChildByObjectName(parentItem.children[i], name);
            if (found) return found;
        }
        return null;
    }

    function runChecks(): void {
        let fails = 0;
        let passes = 0;

        for (let i = 0; i < container.children.length; i++) {
            const item = container.children[i];
            if (!item || !item.objectName) continue;

            if (item.objectName.startsWith("btn_")) {
                const group = findChildByObjectName(item, "musicButtonGroup");
                if (!group) {
                    console.error("FAIL", item.objectName, "missing musicButtonGroup");
                    fails++;
                    continue;
                }
                const pt = group.mapToItem(item, 0, 0);
                const left = pt.x;
                const right = item.width - (pt.x + group.width);
                const top = pt.y;
                const bottom = item.height - (pt.y + group.height);

                let ok = true;
                if (Math.abs(left - right) > 0.5) ok = false;
                if (!item.stretch && Math.abs(left - item.sidePad) > 0.5) ok = false;
                if (Math.abs(top - bottom) > 0.5) ok = false;

                if (ok) {
                    console.info("PASS", item.objectName, "(" + left.toFixed(1) + ", " + right.toFixed(1) + ")");
                    passes++;
                } else {
                    console.error("FAIL", item.objectName, "left=" + left.toFixed(1), "right=" + right.toFixed(1),
                        "sidePad=" + item.sidePad, "top=" + top.toFixed(1), "bottom=" + bottom.toFixed(1));
                    fails++;
                }
            } else if (item.objectName.startsWith("ib_")) {
                const glyph = findChildByObjectName(item, "musicIconButtonGlyph");
                if (!glyph) {
                    console.error("FAIL", item.objectName, "missing musicIconButtonGlyph");
                    fails++;
                    continue;
                }
                const center = glyph.mapToItem(item, glyph.width / 2, glyph.height / 2);
                const expected = item.size / 2;
                const ok = Math.abs(item.width - item.height) <= 0.5
                    && Math.abs(center.x - expected) <= 0.5
                    && Math.abs(center.y - expected) <= 0.5;
                if (ok) {
                    console.info("PASS", item.objectName, "(" + center.x.toFixed(1) + ", " + center.y.toFixed(1) + ")");
                    passes++;
                } else {
                    console.error("FAIL", item.objectName, "w=" + item.width, "h=" + item.height,
                        "center=(" + center.x.toFixed(1) + "," + center.y.toFixed(1) + ")", "expected=" + expected);
                    fails++;
                }
            }
        }

        console.info("SUMMARY", passes, "passed,", fails, "failed");
        Qt.exit(fails > 0 ? 1 : 0);
    }

    property int tries: 0
    Timer {
        interval: 300
        running: true
        repeat: true
        onTriggered: {
            win.tries++;
            if (fontProbe.implicitWidth < 40 || win.tries >= 15) {
                stop();
                win.runChecks();
            }
        }
    }
}
