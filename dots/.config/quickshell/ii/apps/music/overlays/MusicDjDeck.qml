pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Controls
import QtQuick.Layouts
import qs.services
import qs.music
import "../MusicMixLogic.js" as MixLogic

// Redesigned "Mesa DJ en Vivo" (Live DJ Deck):
// Spacious, self-explanatory Spanish UI with strictly proportioned 3-column Deck layout
// (zero overlapping text!), clear EQ percentages & mute toggles, guided filter/speed sliders,
// and descriptive rhythm-synced FX pads.
Item {
    id: root
    anchors.fill: parent
    focus: true

    readonly property var curTrack: MusicPlayer.current
    // Latched in handlers as a plain object (same pattern as MusicNowPlaying.refreshNext):
    // reading unknown roles on a live ListModel row inside a binding loops the readers.
    property var nextTrack: null
    function refreshNext(): void {
        const nxt = MusicPlayer.currentIndex + 1;
        if (nxt < 0 || nxt >= MusicPlayer.queue.count) {
            root.nextTrack = null;
            return;
        }
        const row = MusicPlayer.queue.get(nxt);
        root.nextTrack = row ? { videoId: row.videoId, title: row.title, coverUrl: row.coverUrl } : null;
    }
    Component.onCompleted: root.refreshNext()
    Connections {
        target: MusicPlayer
        function onCurrentIndexChanged() { Qt.callLater(root.refreshNext); }
        function onQueueVersionChanged() { Qt.callLater(root.refreshNext); }
    }
    Connections {
        target: MusicPlayer.queue
        function onCountChanged() { Qt.callLater(root.refreshNext); }
        function onRowsMoved() { Qt.callLater(root.refreshNext); }
        function onDataChanged() { Qt.callLater(root.refreshNext); }
    }
    readonly property var metaA: {
        void MusicMix.analysis.analysisVersion;
        return root.curTrack?.videoId ? MusicMix.analysis.analysisOf(root.curTrack.videoId) : null;
    }
    readonly property var metaB: {
        void MusicMix.analysis.analysisVersion;
        return root.nextTrack?.videoId ? MusicMix.analysis.analysisOf(root.nextTrack.videoId) : null;
    }
    readonly property real baseBpmA: Number(root.metaA?.bpm || 0)
    readonly property real liveBpmA: root.baseBpmA > 0 ? (root.baseBpmA * MusicMix.playback.liveTempoScale) : 0
    readonly property real baseBpmB: Number(root.metaB?.bpm || 0)

    property string mixNowPreset: "sonic"

    readonly property string filterLabel: {
        const fv = MusicMix.playback.liveFilter;
        if (fv < -0.03) {
            const hz = Math.round(18500 * Math.pow(140 / 18500, -fv));
            return Translation.tr("Bajo el agua · %1").arg(hz >= 1000 ? ((hz / 1000).toFixed(1) + " kHz") : (hz + " Hz"));
        }
        if (fv > 0.03) {
            const hz = Math.round(30 * Math.pow(5200 / 30, fv));
            return Translation.tr("Sin graves · %1").arg(hz >= 1000 ? ((hz / 1000).toFixed(1) + " kHz") : (hz + " Hz"));
        }
        return Translation.tr("Normal (Sin filtro)");
    }

    Keys.onEscapePressed: event => {
        MusicMix.playback.djDeckOpen = false;
        event.accepted = true;
    }

    Rectangle {
        anchors.fill: parent
        color: Qt.rgba(0, 0, 0, 0.55)
        MouseArea {
            anchors.fill: parent
            onClicked: MusicMix.playback.djDeckOpen = false
        }
    }

    Rectangle {
        id: deckCard
        anchors.centerIn: parent
        width: Math.min(parent.width - 28, 900)
        height: Math.min(parent.height - 24, 676)
        radius: MusicStyle.radiusHuge
        color: MusicStyle.colFloatingSurface
        border.width: 1
        border.color: Qt.rgba(MusicStyle.colPrimary.r, MusicStyle.colPrimary.g, MusicStyle.colPrimary.b, 0.24)
        clip: true

        MouseArea {
            anchors.fill: parent
            z: -1
            acceptedButtons: Qt.AllButtons
            hoverEnabled: true
            preventStealing: true
            onPressed: mouse => { mouse.accepted = true; }
            onWheel: wheel => { wheel.accepted = true; }
        }

        ColumnLayout {
            anchors.fill: parent
            anchors.margins: 18
            spacing: 12

            // ── 1. Header + Plain-Spanish How-To Guide (Full text, never truncated!) ──
            RowLayout {
                Layout.fillWidth: true
                spacing: 10

                Rectangle {
                    Layout.preferredWidth: 38; Layout.preferredHeight: 38; radius: 19
                    color: MusicStyle.colPrimaryContainer
                    MusicIcon {
                        anchors.centerIn: parent
                        symbol: "graphic_eq"
                        size: 20
                        color: MusicStyle.colOnPrimaryContainer
                    }
                }
                ColumnLayout {
                    Layout.fillWidth: true
                    Layout.minimumWidth: 0
                    spacing: 2
                    MusicText {
                        text: Translation.tr("Mesa DJ en Vivo")
                        color: MusicStyle.colOnSurface
                        font.pixelSize: MusicStyle.textTitleRowSize + 3
                        font.weight: Font.Bold
                    }
                    MusicText {
                        Layout.fillWidth: true
                        wrapMode: Text.WordWrap
                        maximumLineCount: 2
                        text: MusicMix.playback.active
                            ? Translation.tr("Mové cualquier control o tocá un efecto abajo para transformar en vivo lo que está sonando")
                            : Translation.tr("Primero activá 'Mixear' y dale Play a una playlist para usar los efectos en vivo")
                        color: MusicMix.playback.active ? MusicStyle.colSubtext : MusicStyle.colPrimary
                        font.pixelSize: MusicStyle.textSmallSize
                    }
                }

                MusicButton {
                    kind: "tonal"
                    size: MusicStyle.buttonHeightSmall
                    symbol: "restart_alt"
                    label: Translation.tr("Restablecer todo")
                    onClicked: MusicMix.playback.resetLiveControls()
                }
                MusicIconButton {
                    kind: "text-neutral"
                    size: MusicStyle.buttonHeightSmall
                    symbol: "close"
                    label: Translation.tr("Cerrar")
                    onClicked: MusicMix.playback.djDeckOpen = false
                }
            }

            // ── 2. Strictly Proportioned 3-Column Decks Row (Zero Overlap!) ──
            RowLayout {
                Layout.fillWidth: true
                spacing: 12

                // LEFT: SONANDO AHORA (DECK A)
                Rectangle {
                    Layout.fillWidth: true
                    Layout.preferredWidth: 1
                    Layout.minimumWidth: 180
                    implicitHeight: 108
                    radius: MusicStyle.radiusLarge
                    color: MusicStyle.colLayer1
                    border.width: MusicMix.playback.active ? 1 : 0
                    border.color: Qt.rgba(MusicStyle.colPrimary.r, MusicStyle.colPrimary.g, MusicStyle.colPrimary.b, 0.35)
                    clip: true

                    RowLayout {
                        anchors.fill: parent
                        anchors.margins: 12
                        spacing: 10

                        MusicCover {
                            size: 56
                            radius: MusicStyle.radiusNormal
                            url: root.curTrack?.coverUrl || root.curTrack?.thumbnail || ""
                        }
                        ColumnLayout {
                            Layout.fillWidth: true
                            Layout.minimumWidth: 0
                            spacing: 4
                            RowLayout {
                                Layout.fillWidth: true
                                spacing: 6
                                Rectangle {
                                    Layout.preferredHeight: 20; implicitWidth: Math.ceil(nowPlayingPillLbl.implicitWidth) + 18; Layout.preferredWidth: implicitWidth; radius: 10
                                    color: MusicStyle.colPrimary
                                    MusicText {
                                        id: nowPlayingPillLbl
                                        anchors.centerIn: parent
                                        wrapMode: Text.NoWrap
                                        text: "SONANDO AHORA"
                                        color: MusicStyle.colOnPrimary
                                        font.pixelSize: 9; font.weight: Font.Bold
                                    }
                                }
                                MusicText {
                                    Layout.fillWidth: true
                                    elide: Text.ElideRight
                                    visible: root.liveBpmA > 0
                                    text: root.liveBpmA.toFixed(1) + " BPM" + (root.metaA?.camelot ? (" · " + root.metaA.camelot) : "")
                                    color: MusicStyle.colPrimary
                                    font.pixelSize: 11; font.weight: Font.Bold
                                }
                            }
                            MusicText {
                                Layout.fillWidth: true
                                text: root.curTrack?.title || Translation.tr("Ninguna canción activa")
                                elide: Text.ElideRight
                                color: MusicStyle.colOnSurface
                                font.pixelSize: MusicStyle.textBodySize
                                font.weight: Font.DemiBold
                            }
                            Rectangle {
                                Layout.fillWidth: true
                                Layout.preferredHeight: 6; radius: 3
                                color: MusicStyle.colSurfaceHighest
                                Rectangle {
                                    width: parent.width * Math.min(1.0, MusicMix.playback.vuA)
                                    height: parent.height; radius: 3
                                    color: MusicStyle.colPrimary
                                    Behavior on width { enabled: MusicStyle.animate; NumberAnimation { duration: 70 } }
                                }
                            }
                        }
                    }
                }

                // CENTER: FIXED 216px "CRUZAR AHORA" COLUMN (Clean vertical separation — zero overlap!)
                Rectangle {
                    Layout.fillWidth: false
                    Layout.preferredWidth: 216
                    Layout.minimumWidth: 216
                    Layout.maximumWidth: 216
                    implicitHeight: 108
                    radius: MusicStyle.radiusLarge
                    color: MusicStyle.colLayer1
                    clip: true

                    ColumnLayout {
                        anchors.fill: parent
                        anchors.margins: 10
                        spacing: 9

                        AbstractButton {
                            id: mixNowBtn
                            Layout.fillWidth: true
                            Layout.preferredHeight: 34
                            implicitHeight: 34
                            padding: 0
                            enabled: MusicMix.playback.active && root.nextTrack !== null && !MusicMix.playback.inTransition
                            opacity: enabled ? 1.0 : 0.45
                            hoverEnabled: true
                            onClicked: MusicMix.playback.triggerMixNow(root.mixNowPreset === "auto" ? "" : root.mixNowPreset)
                            HoverHandler { cursorShape: mixNowBtn.enabled ? Qt.PointingHandCursor : Qt.ArrowCursor }
                            background: Rectangle {
                                radius: 17
                                color: mixNowBtn.hovered && mixNowBtn.enabled ? MusicStyle.colPrimaryHover : MusicStyle.colPrimary
                            }
                            contentItem: RowLayout {
                                anchors.centerIn: parent
                                spacing: 6
                                MusicIcon {
                                    symbol: MusicMix.playback.inTransition ? "graphic_eq" : "bolt"
                                    size: 16
                                    color: MusicStyle.colOnPrimary
                                }
                                MusicText {
                                    wrapMode: Text.NoWrap
                                    text: MusicMix.playback.inTransition
                                        ? Translation.tr("Mezclando %1%").arg(Math.round(MusicMix.playback.transitionProgress * 100))
                                        : Translation.tr("Mezclar ahora")
                                    color: MusicStyle.colOnPrimary
                                    font.pixelSize: 12; font.weight: Font.Bold
                                }
                            }
                        }

                        // Crossfader progress bar (strictly separated vertically from buttons above & below!)
                        Rectangle {
                            id: djCrossfaderBar
                            Layout.fillWidth: true
                            Layout.preferredHeight: 6
                            radius: 3
                            color: MusicStyle.colSurfaceHighest
                            Rectangle {
                                width: 28; height: 6; radius: 3
                                x: Math.max(0, Math.min(parent.width - width, (MusicMix.playback.inTransition ? MusicMix.playback.transitionProgress : 0.0) * (parent.width - width)))
                                color: MusicStyle.colPrimary
                                Behavior on x { enabled: MusicStyle.animate; NumberAnimation { duration: 90 } }
                            }
                        }

                        AbstractButton {
                            id: styleCycleBtn
                            Layout.fillWidth: true
                            Layout.preferredHeight: 26
                            implicitHeight: 26
                            padding: 0
                            hoverEnabled: true
                            onClicked: mixStyleMenu.open()
                            HoverHandler { cursorShape: Qt.PointingHandCursor }
                            background: Rectangle {
                                radius: 13
                                color: styleCycleBtn.hovered ? MusicStyle.colLayer2Hover : MusicStyle.colLayer2
                            }
                            contentItem: MusicText {
                                leftPadding: 10
                                rightPadding: 10
                                horizontalAlignment: Text.AlignHCenter
                                verticalAlignment: Text.AlignVCenter
                                elide: Text.ElideRight
                                text: Translation.tr("Cruce: %1 ▾").arg(MixLogic.transitionLabel({ mode: "preset", presetName: root.mixNowPreset }))
                                color: MusicStyle.colSubtext
                                font.pixelSize: 10; font.weight: Font.DemiBold
                            }
                            Menu {
                                id: mixStyleMenu
                                y: styleCycleBtn.height + 4
                                padding: 6
                                background: Rectangle {
                                    implicitWidth: 196
                                    radius: MusicStyle.radiusLarge
                                    color: MusicStyle.colFloatingSurface
                                    border.width: 1
                                    border.color: Qt.rgba(MusicStyle.colOnSurface.r, MusicStyle.colOnSurface.g, MusicStyle.colOnSurface.b, 0.16)
                                }
                                Repeater {
                                    model: ["sonic", "auto", "buildup", "echo", "brake", "rise", "blend"]
                                    delegate: MenuItem {
                                        id: msi
                                        required property string modelData
                                        readonly property bool current: root.mixNowPreset === modelData
                                        implicitHeight: 32
                                        onTriggered: root.mixNowPreset = modelData
                                        background: Rectangle {
                                            radius: MusicStyle.radiusNormal
                                            color: msi.highlighted
                                                ? MusicStyle.colLayer2Hover
                                                : (msi.current ? MusicStyle.colPrimaryContainer : "transparent")
                                        }
                                        contentItem: MusicText {
                                            leftPadding: 8
                                            verticalAlignment: Text.AlignVCenter
                                            text: MixLogic.transitionLabel({ mode: "preset", presetName: msi.modelData })
                                            color: msi.current ? MusicStyle.colOnPrimaryContainer : MusicStyle.colOnSurface
                                            font.pixelSize: 12
                                            font.weight: msi.current ? Font.Bold : Font.Medium
                                        }
                                    }
                                }
                            }
                        }
                    }
                }

                // RIGHT: SIGUIENTE EN COLA (DECK B)
                Rectangle {
                    Layout.fillWidth: true
                    Layout.preferredWidth: 1
                    Layout.minimumWidth: 180
                    implicitHeight: 108
                    radius: MusicStyle.radiusLarge
                    color: MusicStyle.colLayer1
                    border.width: MusicMix.playback.inTransition ? 1 : 0
                    border.color: Qt.rgba(MusicStyle.colPrimary.r, MusicStyle.colPrimary.g, MusicStyle.colPrimary.b, 0.5)
                    clip: true

                    RowLayout {
                        anchors.fill: parent
                        anchors.margins: 12
                        spacing: 10

                        MusicCover {
                            size: 56
                            radius: MusicStyle.radiusNormal
                            url: root.nextTrack?.coverUrl || root.nextTrack?.thumbnail || ""
                        }
                        ColumnLayout {
                            Layout.fillWidth: true
                            Layout.minimumWidth: 0
                            spacing: 4
                            RowLayout {
                                Layout.fillWidth: true
                                spacing: 6
                                Rectangle {
                                    Layout.preferredHeight: 20; implicitWidth: Math.ceil(nextPillLbl.implicitWidth) + 18; Layout.preferredWidth: implicitWidth; radius: 10
                                    color: MusicMix.playback.inTransition ? MusicStyle.colPrimary : MusicStyle.colSecondaryContainer
                                    MusicText {
                                        id: nextPillLbl
                                        anchors.centerIn: parent
                                        wrapMode: Text.NoWrap
                                        text: "SIGUIENTE"
                                        color: MusicMix.playback.inTransition ? MusicStyle.colOnPrimary : MusicStyle.colOnSecondaryContainer
                                        font.pixelSize: 9; font.weight: Font.Bold
                                    }
                                }
                                MusicText {
                                    Layout.fillWidth: true
                                    elide: Text.ElideRight
                                    visible: root.baseBpmB > 0
                                    text: Math.round(root.baseBpmB) + " BPM" + (root.metaB?.camelot ? (" · " + root.metaB.camelot) : "")
                                    color: MusicStyle.colSubtext
                                    font.pixelSize: 11; font.weight: Font.DemiBold
                                }
                            }
                            MusicText {
                                Layout.fillWidth: true
                                text: root.nextTrack?.title || Translation.tr("No hay más temas en cola")
                                elide: Text.ElideRight
                                color: MusicStyle.colOnSurface
                                font.pixelSize: MusicStyle.textBodySize
                                font.weight: Font.DemiBold
                            }
                            Rectangle {
                                Layout.fillWidth: true
                                Layout.preferredHeight: 6; radius: 3
                                color: MusicStyle.colSurfaceHighest
                                Rectangle {
                                    width: parent.width * Math.min(1.0, MusicMix.playback.vuB)
                                    height: parent.height; radius: 3
                                    color: MusicStyle.colTertiary
                                    Behavior on width { enabled: MusicStyle.animate; NumberAnimation { duration: 70 } }
                                }
                            }
                        }
                    }
                }
            }

            // ── 3. Spacious 2-Panel Sound Shaper (EQ 3 Bandas + Filtro & Velocidad) ─
            RowLayout {
                Layout.fillWidth: true
                Layout.fillHeight: true
                spacing: 12

                // LEFT CARD: ECUALIZADOR CLARO EN ESPAÑOL
                Rectangle {
                    Layout.fillWidth: true
                    Layout.preferredWidth: 1
                    Layout.fillHeight: true
                    radius: MusicStyle.radiusLarge
                    color: MusicStyle.colLayer1

                    ColumnLayout {
                        anchors.fill: parent
                        anchors.margins: 14
                        spacing: 10

                        ColumnLayout {
                            spacing: 1
                            MusicText {
                                text: Translation.tr("1. Ecualizador en vivo")
                                color: MusicStyle.colOnSurface
                                font.pixelSize: MusicStyle.textBodySize; font.weight: Font.Bold
                            }
                            MusicText {
                                text: Translation.tr("Subí, bajá o silenciá partes de la canción al instante")
                                color: MusicStyle.colSubtext
                                font.pixelSize: 11
                            }
                        }

                        Repeater {
                            model: [
                                { key: "eqHigh", label: Translation.tr("Agudos"), sub: Translation.tr("Brillo"),  val: MusicMix.playback.liveEqHigh, col: "#F279E8" },
                                { key: "eqMid",  label: Translation.tr("Medios"), sub: Translation.tr("Voces"),   val: MusicMix.playback.liveEqMid,  col: "#F5C242" },
                                { key: "eqLow",  label: Translation.tr("Graves"), sub: Translation.tr("Bombo"),   val: MusicMix.playback.liveEqLow,  col: "#5AC8FA" }
                            ]
                            delegate: RowLayout {
                                id: eqRow
                                required property var modelData
                                readonly property bool mutedBand: modelData.val < 0.05
                                Layout.fillWidth: true
                                spacing: 10

                                ColumnLayout {
                                    Layout.preferredWidth: 64
                                    spacing: 0
                                    MusicText {
                                        text: eqRow.modelData.label
                                        color: eqRow.mutedBand ? MusicStyle.colSubtext : MusicStyle.colOnSurface
                                        font.pixelSize: 12; font.weight: Font.Bold
                                    }
                                    MusicText {
                                        text: eqRow.modelData.sub + " · " + Math.round(eqRow.modelData.val * 100) + "%"
                                        color: MusicStyle.colSubtext
                                        font.pixelSize: 10
                                    }
                                }

                                Slider {
                                    id: eqSl
                                    Layout.fillWidth: true
                                    from: 0.0; to: 1.4
                                    value: eqRow.modelData.val
                                    onMoved: {
                                        const patch = {};
                                        patch[eqRow.modelData.key] = value;
                                        MusicMix.playback.setLiveControl(patch);
                                    }
                                    background: Rectangle {
                                        x: eqSl.leftPadding
                                        y: eqSl.topPadding + eqSl.availableHeight / 2 - 3
                                        width: eqSl.availableWidth; height: 6; radius: 3
                                        color: MusicStyle.colSurfaceHighest
                                        Rectangle {
                                            width: eqSl.visualPosition * parent.width
                                            height: parent.height; radius: 3
                                            color: eqRow.modelData.col
                                        }
                                    }
                                    handle: Rectangle {
                                        x: eqSl.leftPadding + eqSl.visualPosition * (eqSl.availableWidth - width)
                                        y: eqSl.topPadding + eqSl.availableHeight / 2 - height / 2
                                        width: 15; height: 15; radius: 7.5
                                        color: MusicStyle.colOnSurface
                                    }
                                }

                                AbstractButton {
                                    implicitWidth: Math.max(84, Math.ceil(eqMuteLbl.implicitWidth) + 24); implicitHeight: 28; padding: 0
                                    hoverEnabled: true
                                    onClicked: {
                                        const patch = {};
                                        patch[eqRow.modelData.key] = eqRow.mutedBand ? 1.0 : 0.0;
                                        MusicMix.playback.setLiveControl(patch);
                                    }
                                    HoverHandler { cursorShape: Qt.PointingHandCursor }
                                    background: Rectangle {
                                        radius: 14
                                        color: eqRow.mutedBand ? MusicStyle.colErrorContainer : MusicStyle.colLayer2
                                    }
                                    contentItem: MusicText {
                                        id: eqMuteLbl
                                        wrapMode: Text.NoWrap
                                        horizontalAlignment: Text.AlignHCenter
                                        verticalAlignment: Text.AlignVCenter
                                        text: eqRow.mutedBand ? Translation.tr("Silenciado") : Translation.tr("Silenciar")
                                        color: eqRow.mutedBand ? MusicStyle.colError : MusicStyle.colOnSurface
                                        font.pixelSize: 10; font.weight: Font.Bold
                                    }
                                }
                            }
                        }
                    }
                }

                // RIGHT CARD: FILTRO DJ + VELOCIDAD BPM
                Rectangle {
                    Layout.fillWidth: true
                    Layout.preferredWidth: 1
                    Layout.fillHeight: true
                    radius: MusicStyle.radiusLarge
                    color: MusicStyle.colLayer1

                    ColumnLayout {
                        anchors.fill: parent
                        anchors.margins: 14
                        spacing: 10

                        // FILTRO DJ
                        ColumnLayout {
                            Layout.fillWidth: true
                            spacing: 4
                            RowLayout {
                                Layout.fillWidth: true
                                MusicText {
                                    text: Translation.tr("2. Filtro DJ")
                                    color: MusicStyle.colOnSurface
                                    font.pixelSize: MusicStyle.textBodySize; font.weight: Font.Bold
                                }
                                Item { Layout.fillWidth: true }
                                MusicText {
                                    text: root.filterLabel
                                    color: Math.abs(MusicMix.playback.liveFilter) > 0.03 ? MusicStyle.colPrimary : MusicStyle.colSubtext
                                    font.pixelSize: 11; font.weight: Font.Bold
                                }
                            }
                            RowLayout {
                                Layout.fillWidth: true; spacing: 8
                                Slider {
                                    id: fltSl
                                    Layout.fillWidth: true
                                    from: -1.0; to: 1.0
                                    value: MusicMix.playback.liveFilter
                                    onMoved: MusicMix.playback.setLiveControl({ filter: Math.abs(value) < 0.04 ? 0.0 : value })
                                    background: Rectangle {
                                        x: fltSl.leftPadding
                                        y: fltSl.topPadding + fltSl.availableHeight / 2 - 3
                                        width: fltSl.availableWidth; height: 6; radius: 3
                                        color: MusicStyle.colSurfaceHighest
                                        Rectangle {
                                            readonly property real mid: parent.width * 0.5
                                            readonly property real cur: fltSl.visualPosition * parent.width
                                            x: Math.min(mid, cur)
                                            width: Math.abs(cur - mid)
                                            height: parent.height; radius: 3
                                            color: MusicMix.playback.liveFilter < 0 ? "#5AC8FA" : "#F279E8"
                                        }
                                    }
                                    handle: Rectangle {
                                        x: fltSl.leftPadding + fltSl.visualPosition * (fltSl.availableWidth - width)
                                        y: fltSl.topPadding + fltSl.availableHeight / 2 - height / 2
                                        width: 15; height: 15; radius: 7.5
                                        color: MusicStyle.colOnSurface
                                    }
                                }
                                MusicButton {
                                    kind: "tonal"; size: 26
                                    label: Translation.tr("Centro")
                                    onClicked: MusicMix.playback.setLiveControl({ filter: 0.0 })
                                }
                            }
                            RowLayout {
                                Layout.fillWidth: true
                                MusicText { text: Translation.tr("◄ Más grave (bajo el agua)"); color: MusicStyle.colSubtext; font.pixelSize: 10 }
                                Item { Layout.fillWidth: true }
                                MusicText { text: Translation.tr("Más agudo (sin bajo) ►"); color: MusicStyle.colSubtext; font.pixelSize: 10 }
                            }
                        }

                        Rectangle { Layout.fillWidth: true; Layout.preferredHeight: 1; color: Qt.rgba(1, 1, 1, 0.08) }

                        // VELOCIDAD / BPM EN VIVO
                        ColumnLayout {
                            Layout.fillWidth: true
                            spacing: 4
                            RowLayout {
                                Layout.fillWidth: true
                                MusicText {
                                    text: Translation.tr("3. Velocidad (sin cambiar tono de voz)")
                                    color: MusicStyle.colOnSurface
                                    font.pixelSize: MusicStyle.textBodySize; font.weight: Font.Bold
                                }
                                Item { Layout.fillWidth: true }
                                MusicText {
                                    readonly property real pct: Math.round((MusicMix.playback.liveTempoScale - 1.0) * 1000) / 10
                                    text: (root.liveBpmA > 0 ? (root.liveBpmA.toFixed(1) + " BPM · ") : "") + (pct > 0 ? "+" : "") + pct.toFixed(1) + "%"
                                    color: Math.abs(pct) >= 0.1 ? MusicStyle.colPrimary : MusicStyle.colSubtext
                                    font.pixelSize: 11; font.weight: Font.Bold
                                }
                            }
                            RowLayout {
                                Layout.fillWidth: true; spacing: 8
                                Slider {
                                    id: tempoSl
                                    Layout.fillWidth: true
                                    from: 0.92; to: 1.08
                                    value: MusicMix.playback.liveTempoScale
                                    onMoved: MusicMix.playback.setLiveControl({ tempoScale: Math.abs(value - 1.0) < 0.004 ? 1.0 : value })
                                    background: Rectangle {
                                        x: tempoSl.leftPadding
                                        y: tempoSl.topPadding + tempoSl.availableHeight / 2 - 3
                                        width: tempoSl.availableWidth; height: 6; radius: 3
                                        color: MusicStyle.colSurfaceHighest
                                        Rectangle {
                                            readonly property real mid: parent.width * 0.5
                                            readonly property real cur: tempoSl.visualPosition * parent.width
                                            x: Math.min(mid, cur)
                                            width: Math.abs(cur - mid)
                                            height: parent.height; radius: 3
                                            color: MusicStyle.colPrimary
                                        }
                                    }
                                    handle: Rectangle {
                                        x: tempoSl.leftPadding + tempoSl.visualPosition * (tempoSl.availableWidth - width)
                                        y: tempoSl.topPadding + tempoSl.availableHeight / 2 - height / 2
                                        width: 15; height: 15; radius: 7.5
                                        color: MusicStyle.colOnSurface
                                    }
                                }
                                MusicButton {
                                    kind: "tonal"; size: 26
                                    label: "0%"
                                    onClicked: MusicMix.playback.setLiveControl({ tempoScale: 1.0 })
                                }
                            }
                            RowLayout {
                                Layout.fillWidth: true
                                MusicText { text: Translation.tr("◄ Más lento (-8%)"); color: MusicStyle.colSubtext; font.pixelSize: 10 }
                                Item { Layout.fillWidth: true }
                                MusicText { text: Translation.tr("Más rápido (+8%) ►"); color: MusicStyle.colSubtext; font.pixelSize: 10 }
                            }
                        }
                    }
                }
            }

            // ── 4. 6 Descriptive Rhythm-Synced FX Pads ───────────────────────
            ColumnLayout {
                Layout.fillWidth: true
                spacing: 6

                RowLayout {
                    Layout.fillWidth: true
                    MusicText {
                        text: Translation.tr("4. Efectos Rítmicos Instantáneos")
                        color: MusicStyle.colOnSurface
                        font.pixelSize: MusicStyle.textBodySize; font.weight: Font.Bold
                    }
                    MusicText {
                        Layout.fillWidth: true
                        elide: Text.ElideRight
                        text: Translation.tr("· Tocá uno para activarlo al ritmo; tocalo otra vez para apagarlo")
                        color: MusicStyle.colSubtext
                        font.pixelSize: 11
                    }
                }

                RowLayout {
                    Layout.fillWidth: true
                    spacing: 8

                    Repeater {
                        model: MixLogic.LIVE_FX_PADS
                        delegate: AbstractButton {
                            id: fxPad
                            required property var modelData
                            readonly property bool lit: MusicMix.playback.liveFxPad === modelData.id
                            Layout.fillWidth: true
                            Layout.preferredWidth: 1
                            implicitHeight: 64
                            hoverEnabled: true
                            onClicked: MusicMix.playback.setLiveControl({ fxPad: fxPad.lit ? "none" : fxPad.modelData.id })
                            HoverHandler { cursorShape: Qt.PointingHandCursor }

                            background: Rectangle {
                                radius: MusicStyle.radiusLarge
                                color: fxPad.lit
                                    ? MusicStyle.colPrimary
                                    : (fxPad.hovered ? MusicStyle.colLayer2Hover : MusicStyle.colLayer2)
                                border.width: fxPad.lit ? 0 : 1
                                border.color: Qt.rgba(MusicStyle.colOnSurface.r, MusicStyle.colOnSurface.g, MusicStyle.colOnSurface.b, 0.10)
                                Behavior on color { enabled: MusicStyle.animate; ColorAnimation { duration: 110 } }
                            }
                            contentItem: ColumnLayout {
                                anchors.centerIn: parent
                                width: parent.width - 8
                                spacing: 2
                                MusicIcon {
                                    Layout.alignment: Qt.AlignHCenter
                                    symbol: fxPad.modelData.icon
                                    size: 18
                                    color: fxPad.lit ? MusicStyle.colOnPrimary : MusicStyle.colPrimary
                                }
                                MusicText {
                                    Layout.fillWidth: true
                                    horizontalAlignment: Text.AlignHCenter
                                    elide: Text.ElideRight
                                    text: fxPad.modelData.label
                                    color: fxPad.lit ? MusicStyle.colOnPrimary : MusicStyle.colOnSurface
                                    font.pixelSize: 11; font.weight: Font.Bold
                                }
                                MusicText {
                                    Layout.fillWidth: true
                                    horizontalAlignment: Text.AlignHCenter
                                    elide: Text.ElideRight
                                    text: fxPad.modelData.sub
                                    color: fxPad.lit ? MusicStyle.colOnPrimary : MusicStyle.colSubtext
                                    opacity: fxPad.lit ? 0.9 : 0.8
                                    font.pixelSize: 9
                                }
                            }
                        }
                    }
                }
            }
        }
    }
}
