pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Layouts
import Quickshell.Widgets
import qs.modules.common.functions
import qs.modules.common.widgets
import qs.services
import qs.music

Rectangle {
    id: root

    signal createPlaylistRequested()

    readonly property var navItems: (!MusicSources.online || MusicStore.signedIn)
        ? [
            { id: "home", label: Translation.tr("Home"), symbol: "home" },
            { id: "explore", label: Translation.tr("Explore"), symbol: "explore" },
            { id: "library", label: Translation.tr("Library"), symbol: "library_music" },
            { id: "liked", label: Translation.tr("Liked"), symbol: "favorite" }
        ]
        : [
            { id: "home", label: Translation.tr("Home"), symbol: "home" },
            { id: "explore", label: Translation.tr("Explore"), symbol: "explore" },
            { id: "library", label: Translation.tr("Library"), symbol: "library_music" }
        ]
    readonly property bool showPlaylists: !MusicSources.online || MusicStore.signedIn
    readonly property var activePlaylists: MusicSources.online ? MusicStore.playlists : MusicSources.playlists

    implicitWidth: MusicStyle.railWidth
    radius: MusicStyle.radiusHuge
    color: MusicStyle.colLayer1

    function isNavSelected(idx: int): bool {
        if (idx < 0 || idx >= root.navItems.length) return false;
        return root.navItems[idx].id === MusicNav.currentPage;
    }

    ColumnLayout {
        anchors.fill: parent
        anchors.margins: MusicStyle.railPadding
        spacing: MusicStyle.rowGap

        // Seletor de fonte (Online | Local | Servidor) no topo da barra lateral
        Rectangle {
            id: sourceSwitcher
            Layout.fillWidth: true
            Layout.bottomMargin: MusicSources.online ? MusicStyle.gapSmall : 0
            implicitHeight: sourceRow.implicitHeight + MusicStyle.gapTiny * 2
            topLeftRadius: MusicStyle.radiusLarge
            topRightRadius: MusicStyle.radiusLarge
            bottomLeftRadius: MusicSources.online ? MusicStyle.radiusLarge : MusicStyle.radiusTiny
            bottomRightRadius: MusicSources.online ? MusicStyle.radiusLarge : MusicStyle.radiusTiny
            color: MusicStyle.colLayer2
            Behavior on bottomLeftRadius { enabled: MusicStyle.animate; NumberAnimation {
                    duration: MusicStyle.motion.duration
                    easing.type: MusicStyle.motion.type
                    easing.bezierCurve: MusicStyle.motion.bezierCurve
                } }
            Behavior on bottomRightRadius { enabled: MusicStyle.animate; NumberAnimation {
                    duration: MusicStyle.motion.duration
                    easing.type: MusicStyle.motion.type
                    easing.bezierCurve: MusicStyle.motion.bezierCurve
                } }
            Behavior on Layout.bottomMargin { enabled: MusicStyle.animate; NumberAnimation {
                    duration: MusicStyle.motion.duration
                    easing.type: MusicStyle.motion.type
                    easing.bezierCurve: MusicStyle.motion.bezierCurve
                } }

            // Selection indicator: one pill that slides to the chosen source (the buttons
            // themselves stay transparent when selected), so switching mode moves instead of
            // blinking from one button to the other. It can also be dragged: it follows the hand
            // and, let go, settles on the nearest source.
            property bool sliding: false
            property bool follow: false      // off first on release, so the pill glides to rest
            property real slideX: 0
            readonly property int slideIndex: {
                if (!sliding) return -1;
                let best = 0, gap = Infinity;
                for (let i = 0; i < sourceRepeater.count; i++) {
                    const d = Math.abs((sourceRepeater.itemAt(i)?.x ?? 0) - slideX);
                    if (d < gap) { gap = d; best = i; }
                }
                return best;
            }
            function choose(id: string, anchor: Item): void {
                if (id !== "server") {
                    MusicSources.select(id);
                } else if (MusicSources.servers.length === 0) {
                    MusicSources.select("server");
                    MusicSources.addServer("");
                } else if (!MusicSources.isServer) {
                    MusicSources.select(MusicSources.servers[0].id);
                } else if (anchor) {
                    MusicSources.openServerMenu(anchor);
                }
            }
            DragHandler {
                id: sourceDrag
                target: null
                yAxis.enabled: false
                cursorShape: active ? Qt.ClosedHandCursor : undefined
                property real grabX: 0
                onActiveChanged: {
                    if (active) {
                        // Grabbed by the pill it keeps its offset; from elsewhere the pill comes under the hand.
                        const rest = sourceIndicator.x - sourceRow.x;
                        const press = centroid.pressPosition.x - sourceRow.x;
                        grabX = press >= rest && press <= rest + sourceIndicator.width ? rest : press - sourceIndicator.width / 2;
                        sourceSwitcher.follow = true;
                        slide();
                        sourceSwitcher.sliding = true;
                        return;
                    }
                    const at = sourceSwitcher.slideIndex;
                    sourceSwitcher.follow = false;
                    if (at >= 0 && at !== sourceIndicator.selectedIndex)
                        sourceSwitcher.choose(sourceSwitcher.options[at].id, null);
                    sourceSwitcher.sliding = false;
                }
                onTranslationChanged: if (active) slide()
                function slide(): void {
                    const last = sourceRepeater.itemAt(sourceRepeater.count - 1);
                    sourceSwitcher.slideX = Math.max(0, Math.min(last ? last.x : 0, grabX + translation.x));
                }
            }
            readonly property var options: [
                { id: "online", label: Translation.tr("Online"), symbol: "language" },
                { id: "local", label: Translation.tr("Local"), symbol: "computer" },
                { id: "server", label: Translation.tr("Server"), symbol: "dns" }
            ]
            Rectangle {
                id: sourceIndicator
                readonly property int selectedIndex: MusicSources.online ? 0 : (MusicSources.local ? 1 : 2)
                readonly property Item target: sourceRepeater.count > selectedIndex ? sourceRepeater.itemAt(selectedIndex) : null
                x: sourceRow.x + (sourceSwitcher.sliding ? sourceSwitcher.slideX : target ? target.x : 0)
                y: sourceRow.y + (target ? target.y : 0)
                width: target ? target.width : 0
                height: target ? target.height : 0
                radius: height / 2
                color: MusicStyle.colPrimary
                visible: target !== null
                Behavior on x {
                    enabled: MusicStyle.animate && sourceIndicator.width > 0 && !sourceSwitcher.follow
                    NumberAnimation {
                        duration: MusicStyle.motion.duration
                        easing.type: MusicStyle.motion.type
                        easing.bezierCurve: MusicStyle.motion.bezierCurve
                    }
                }
            }

            RowLayout {
                id: sourceRow
                anchors.fill: parent
                anchors.margins: MusicStyle.gapTiny
                spacing: MusicStyle.gapTiny

                Repeater {
                    id: sourceRepeater
                    model: sourceSwitcher.options
                    delegate: RippleButton {
                        id: srcBtn
                        required property var modelData
                        required property int index
                        // While sliding, the icon under the pill is the lit one.
                        readonly property bool picked: index === (sourceSwitcher.sliding ? sourceSwitcher.slideIndex : sourceIndicator.selectedIndex)
                        Layout.fillWidth: true
                        implicitHeight: MusicStyle.railSourceHeight
                        padding: 0
                        leftPadding: 0
                        rightPadding: 0
                        topPadding: 0
                        bottomPadding: 0
                        leftInset: 0
                        rightInset: 0
                        topInset: 0
                        bottomInset: 0
                        buttonRadius: MusicStyle.pill(MusicStyle.railSourceHeight)
                        animationsEnabled: MusicStyle.animate
                        // Clear versions of the same colour: "transparent" is black, and the hover
                        // fade went through it.
                        readonly property bool plain: picked || sourceSwitcher.sliding
                        colBackground: ColorUtils.transparentize(MusicStyle.colLayer2Hover, 1)
                        colBackgroundHover: plain ? colBackground : MusicStyle.colLayer2Hover
                        colBackgroundActive: plain ? colBackground : MusicStyle.colLayer2Active
                        colRipple: srcBtn.picked ? MusicStyle.colPrimaryActive : MusicStyle.colLayer2Active
                        Accessible.name: srcBtn.modelData.label
                        Accessible.checkable: true
                        Accessible.checked: index === sourceIndicator.selectedIndex
                        onClicked: sourceSwitcher.choose(srcBtn.modelData.id, srcBtn)

                        // Icons only: three labels in the rail's width read cramped; the name
                        // lives in the tooltip and the accessible name.
                        contentItem: Item {
                            MusicIcon {
                                anchors.centerIn: parent
                                symbol: srcBtn.modelData.symbol
                                size: MusicStyle.iconMedium
                                color: srcBtn.picked ? MusicStyle.colOnPrimary : MusicStyle.colOnSurface
                                Behavior on color {
                                    enabled: MusicStyle.animate
                                    ColorAnimation {
                                        duration: MusicStyle.motionFast.duration
                                        easing.type: MusicStyle.motionFast.type
                                        easing.bezierCurve: MusicStyle.motionFast.bezierCurve
                                    }
                                }
                            }
                        }

                        Loader {
                            anchors.fill: parent
                            active: srcBtn.hovered && !sourceSwitcher.sliding
                            sourceComponent: MusicToolTip {
                                requireOverlay: false
                                text: srcBtn.modelData.label
                            }
                        }

                        MusicFocusRing {
                            target: srcBtn
                            radiusValue: srcBtn.buttonEffectiveRadius
                        }
                    }
                }
            }
        }

        // Linha de resumo contextual: Local -> pastas/músicas (abre Fontes); Servidor -> nome/status (abre menu).
        RippleButton {
            id: sourceSummaryBtn
            visible: !MusicSources.online
            Layout.fillWidth: true
            Layout.bottomMargin: MusicStyle.gapSmall
            implicitHeight: 46
            padding: 0
            leftPadding: 0
            rightPadding: 0
            topPadding: 0
            bottomPadding: 0
            leftInset: 0
            rightInset: 0
            topInset: 0
            bottomInset: 0
            topLeftRadius: MusicStyle.radiusTiny
            topRightRadius: MusicStyle.radiusTiny
            bottomLeftRadius: MusicStyle.radiusLarge
            bottomRightRadius: MusicStyle.radiusLarge
            animationsEnabled: MusicStyle.animate
            colBackground: MusicStyle.colLayer2
            colBackgroundHover: MusicStyle.colLayer2Hover
            colBackgroundActive: MusicStyle.colLayer2Active
            colRipple: MusicStyle.colLayer2Active
            onClicked: {
                if (MusicSources.local)
                    MusicSources.openSettings();
                else if (MusicSources.serverEmpty)
                    MusicSources.addServer("");
                else
                    MusicSources.openServerMenu(sourceSummaryBtn);
            }

            contentItem: RowLayout {
                anchors.fill: parent
                anchors.leftMargin: MusicStyle.gap
                anchors.rightMargin: MusicStyle.gapSmall
                spacing: MusicStyle.gapSmall

                MusicIcon {
                    symbol: MusicSources.local ? "folder" : (MusicSources.serverEmpty ? "add" : (MusicSources.currentOffline ? "cloud_off" : "dns"))
                    size: MusicStyle.iconSmall
                    color: MusicSources.currentOffline ? MusicStyle.colError : MusicStyle.colSubtext
                }
                ColumnLayout {
                    Layout.fillWidth: true
                    spacing: 0
                    MusicText {
                        Layout.fillWidth: true
                        text: MusicSources.local
                            ? (MusicSources.folders.length === 1
                                ? Translation.tr("1 folder")
                                : Translation.tr("%1 folders").arg(MusicSources.folders.length))
                            : (MusicSources.serverEmpty ? Translation.tr("No server") : MusicSources.name)
                        font.family: MusicStyle.fontMain
                        font.pixelSize: MusicStyle.textSmallSize
                        font.weight: Font.DemiBold
                        color: MusicStyle.colOnSurface
                        elide: Text.ElideRight
                    }
                    MusicText {
                        Layout.fillWidth: true
                        text: MusicSources.local
                            ? (MusicSources.localTrackCount === 1
                                ? Translation.tr("1 song")
                                : Translation.tr("%1 songs").arg(MusicSources.localTrackCount))
                            : (MusicSources.serverEmpty
                                ? Translation.tr("Add a server")
                                : (MusicSources.currentOffline
                                    ? Translation.tr("%1 · offline").arg(MusicSources.serverTypeName(MusicSources.currentServer))
                                    : Translation.tr("%1 · connected").arg(MusicSources.serverTypeName(MusicSources.currentServer))))
                        font.family: MusicStyle.fontMain
                        font.pixelSize: MusicStyle.textCaptionSize
                        font.weight: Font.Medium
                        color: MusicSources.currentOffline ? MusicStyle.colError : MusicStyle.colSubtext
                        elide: Text.ElideRight
                    }
                }
                MusicIcon {
                    symbol: (MusicSources.local || MusicSources.serverEmpty) ? "chevron_right" : "unfold_more"
                    size: MusicStyle.iconSmall
                    color: MusicStyle.colSubtext
                }
            }

            MusicFocusRing {
                target: sourceSummaryBtn
                radiusValue: sourceSummaryBtn.buttonEffectiveRadius
            }
        }

        Repeater {
            model: root.navItems
            delegate: RippleButton {
                id: navBtn
                required property var modelData
                required property int index

                readonly property bool selected: root.isNavSelected(index)
                readonly property bool topGroupEdge: index === 0 || root.isNavSelected(index - 1)
                readonly property bool bottomGroupEdge: index === root.navItems.length - 1 || root.isNavSelected(index + 1)
                property real topR: selected ? MusicStyle.pill(MusicStyle.railNavRow) : (topGroupEdge ? MusicStyle.radiusLarge : MusicStyle.radiusTiny)
                property real botR: selected ? MusicStyle.pill(MusicStyle.railNavRow) : (bottomGroupEdge ? MusicStyle.radiusLarge : MusicStyle.radiusTiny)
                readonly property color fg: selected ? MusicStyle.colOnPrimary : MusicStyle.colOnSurface
                Behavior on topR {
                    enabled: MusicStyle.animate
                    NumberAnimation {
                        duration: MusicStyle.motionFast.duration
                        easing.type: MusicStyle.motionFast.type
                        easing.bezierCurve: MusicStyle.motionFast.bezierCurve
                    }
                }
                Behavior on botR {
                    enabled: MusicStyle.animate
                    NumberAnimation {
                        duration: MusicStyle.motionFast.duration
                        easing.type: MusicStyle.motionFast.type
                        easing.bezierCurve: MusicStyle.motionFast.bezierCurve
                    }
                }

                Layout.fillWidth: true
                implicitHeight: MusicStyle.railNavRow
                padding: 0
                leftPadding: 0
                rightPadding: 0
                topPadding: 0
                bottomPadding: 0
                leftInset: 0
                rightInset: 0
                topInset: 0
                bottomInset: 0
                animationsEnabled: MusicStyle.animate
                topLeftRadius: navBtn.topR
                topRightRadius: navBtn.topR
                bottomLeftRadius: navBtn.botR
                bottomRightRadius: navBtn.botR

                colBackground: selected ? MusicStyle.colPrimary : MusicStyle.colLayer2
                colBackgroundHover: selected ? MusicStyle.colPrimaryHover : MusicStyle.colLayer2Hover
                colBackgroundActive: selected ? MusicStyle.colPrimaryActive : MusicStyle.colLayer2Active
                colRipple: selected ? MusicStyle.colPrimaryActive : MusicStyle.colLayer2Active

                Accessible.name: modelData.label
                Accessible.checkable: true
                Accessible.checked: selected
                onClicked: MusicNav.go(modelData.id)

                contentItem: RowLayout {
                    anchors.fill: parent
                    anchors.leftMargin: MusicStyle.railNavPadX
                    anchors.rightMargin: MusicStyle.railNavPadX
                    spacing: MusicStyle.railNavGap

                    MusicIcon {
                        symbol: navBtn.modelData.symbol
                        size: MusicStyle.iconMedium
                        color: navBtn.fg
                    }

                    MusicText {
                        Layout.fillWidth: true
                        text: navBtn.modelData.label
                        font.family: MusicStyle.fontMain
                        font.pixelSize: MusicStyle.textLabelSize
                        font.weight: navBtn.selected ? MusicStyle.textTitleRowWeight : Font.DemiBold
                        color: navBtn.fg
                        elide: Text.ElideRight
                        verticalAlignment: Text.AlignVCenter
                    }
                }

                MusicFocusRing {
                    target: navBtn
                    radiusValue: navBtn.topR
                }
            }
        }

        // Cabeçalho de Playlists
        RowLayout {
            visible: root.showPlaylists
            Layout.fillWidth: true
            Layout.topMargin: MusicStyle.railSectionTop
            Layout.bottomMargin: MusicStyle.railSectionBottom
            Layout.leftMargin: MusicStyle.railSectionPadLeft
            Layout.rightMargin: MusicStyle.railSectionPadRight

            MusicText {
                Layout.fillWidth: true
                text: Translation.tr("PLAYLISTS")
                font.family: MusicStyle.fontMain
                font.pixelSize: MusicStyle.textCaptionSize
                font.weight: MusicStyle.textCaptionWeight
                font.letterSpacing: MusicStyle.textCaptionTracking
                color: MusicStyle.colSubtext
            }

            MusicIconButton {
                symbol: "add"
                label: Translation.tr("New playlist")
                kind: "tonal"
                size: MusicStyle.iconButtonSmall
                iconPx: MusicStyle.iconNormal
                onClicked: root.createPlaylistRequested()
            }
        }

        // Lista de playlists: a grouped list like the navigation above. The mask rounds what is
        // on screen, so all four corners match wherever the list is scrolled.
        ClippingRectangle {
            visible: root.showPlaylists
            Layout.fillWidth: true
            Layout.fillHeight: true
            color: "transparent"
            radius: MusicStyle.radiusLarge

            ListView {
                id: playlistList
                width: parent.width
                height: Math.min(parent.height, contentHeight)
                spacing: MusicStyle.rowGap
                boundsBehavior: MusicStyle.scrollBounce ? Flickable.DragOverBounds : Flickable.StopAtBounds
                model: root.activePlaylists
                TouchpadScrollHandler {
                    flickable: playlistList
                    forceEnabled: true
                    bounce: MusicStyle.scrollBounce
                }

                delegate: RippleButton {
                    id: plRow
                    required property var modelData
                    required property int index
                    readonly property bool selected: MusicNav.currentPage === "playlist"
                        && (MusicNav.currentArgs?.id ?? "") === (modelData.id ?? "")
                    function selectedAt(at: int): bool {
                        return MusicNav.currentPage === "playlist" && at >= 0 && at < root.activePlaylists.length
                            && (MusicNav.currentArgs?.id ?? "") === (root.activePlaylists[at]?.id ?? "");
                    }
                    readonly property bool topGroupEdge: index === 0 || selectedAt(index - 1)
                    readonly property bool bottomGroupEdge: index === root.activePlaylists.length - 1 || selectedAt(index + 1)
                    property real topR: selected ? MusicStyle.pill(height) : topGroupEdge ? MusicStyle.radiusLarge : MusicStyle.radiusTiny
                    property real botR: selected ? MusicStyle.pill(height) : bottomGroupEdge ? MusicStyle.radiusLarge : MusicStyle.radiusTiny
                    Behavior on topR {
                        enabled: MusicStyle.animate
                        NumberAnimation {
                            duration: MusicStyle.motionFast.duration
                            easing.type: MusicStyle.motionFast.type
                            easing.bezierCurve: MusicStyle.motionFast.bezierCurve
                        }
                    }
                    Behavior on botR {
                        enabled: MusicStyle.animate
                        NumberAnimation {
                            duration: MusicStyle.motionFast.duration
                            easing.type: MusicStyle.motionFast.type
                            easing.bezierCurve: MusicStyle.motionFast.bezierCurve
                        }
                    }

                    width: ListView.view.width
                    implicitHeight: MusicStyle.railPlaylistRow
                    padding: 0
                    leftPadding: 0
                    rightPadding: 0
                    topPadding: 0
                    bottomPadding: 0
                    leftInset: 0
                    rightInset: 0
                    topInset: 0
                    bottomInset: 0
                    topLeftRadius: topR
                    topRightRadius: topR
                    bottomLeftRadius: botR
                    bottomRightRadius: botR
                    animationsEnabled: MusicStyle.animate

                    colBackground: selected ? MusicStyle.colPrimary : MusicStyle.colLayer2
                    colBackgroundHover: selected ? MusicStyle.colPrimaryHover : MusicStyle.colLayer2Hover
                    colBackgroundActive: selected ? MusicStyle.colPrimaryActive : MusicStyle.colLayer2Active
                    colRipple: selected ? MusicStyle.colPrimaryActive : MusicStyle.colLayer2Active

                    Accessible.name: modelData.title ?? ""
                    onClicked: MusicNav.openPlaylist(modelData.title ?? "", modelData.id ?? "")

                    contentItem: RowLayout {
                        anchors.fill: parent
                        anchors.leftMargin: MusicStyle.railPlaylistPadX
                        anchors.rightMargin: MusicStyle.railPlaylistPadX
                        spacing: MusicStyle.gap

                        MusicCover {
                            url: plRow.modelData.coverUrl ?? ""
                            size: MusicStyle.railPlaylistCover
                            radius: MusicStyle.radiusCoverSmall
                        }

                        Column {
                            Layout.fillWidth: true
                            Layout.alignment: Qt.AlignVCenter

                            MusicText {
                                width: parent.width
                                text: plRow.modelData.title ?? ""
                                font.family: MusicStyle.fontMain
                                font.pixelSize: MusicStyle.textLabelSize
                                font.weight: Font.DemiBold
                                lineHeightMode: Text.FixedHeight
                                lineHeight: MusicStyle.textLabelLineHeight
                                color: plRow.selected ? MusicStyle.colOnPrimary : MusicStyle.colOnSurface
                                elide: Text.ElideRight
                            }

                            MusicText {
                                width: parent.width
                                visible: (plRow.modelData.subtitle ?? "").length > 0
                                text: plRow.modelData.subtitle ?? ""
                                font.family: MusicStyle.fontMain
                                font.pixelSize: MusicStyle.textCaptionSize
                                font.weight: Font.Medium
                                lineHeightMode: Text.FixedHeight
                                lineHeight: MusicStyle.textCaptionLineHeight
                                color: plRow.selected ? MusicStyle.colOnPrimary : MusicStyle.colSubtext
                                elide: Text.ElideRight
                            }
                        }
                    }

                    MusicDropZone {
                        label: Translation.tr("Add")
                        symbol: "playlist_add"
                        radiusValue: Math.min(plRow.topR, plRow.botR)
                        accepts: items => plRow.modelData.editable !== false && !String(plRow.modelData.id ?? "").startsWith("m3u:")
                            && !["LM", "SE"].includes(plRow.modelData.id) && items.every(t => MusicSources.sourceKindOf(t.videoId) === MusicSources.current)
                        onDropped: items => MusicStore.dropOnPlaylist(plRow.modelData.id, plRow.modelData.title ?? "", items)
                    }
                    MusicFocusRing {
                        target: plRow
                        radiusValue: plRow.topR
                    }
                }
            }
        }

        // Card de visitante (§8.4 item 5)
        Rectangle {
            visible: MusicSources.online && !MusicStore.signedIn
            Layout.fillWidth: true
            Layout.topMargin: MusicStyle.railSectionTop
            implicitHeight: guestCol.implicitHeight + MusicStyle.railGuestCardPad * 2
            radius: MusicStyle.radiusLarge
            color: MusicStyle.colTertiaryContainer

            ColumnLayout {
                id: guestCol
                anchors.fill: parent
                anchors.margins: MusicStyle.railGuestCardPad
                spacing: MusicStyle.gap

                MusicText {
                    Layout.fillWidth: true
                    text: Translation.tr("Sign in to see your playlists, likes and history")
                    font.family: MusicStyle.fontMain
                    font.pixelSize: MusicStyle.textSmallSize
                    font.weight: Font.Medium
                    lineHeightMode: Text.FixedHeight
                    lineHeight: MusicStyle.textSmallLineHeight
                    color: MusicStyle.colOnTertiaryContainer
                    wrapMode: Text.Wrap
                }

                MusicButton {
                    label: Translation.tr("Sign in")
                    kind: "filled"
                    size: MusicStyle.buttonHeightSmall
                    onClicked: MusicNav.go("signin")
                }
            }
        }

        Item {
            visible: !root.showPlaylists
            Layout.fillHeight: true
        }

        // Rodapé: Preferências
        RippleButton {
            id: prefsBtn
            readonly property bool selected: MusicNav.currentPage === "preferences"
            readonly property color fg: selected ? MusicStyle.colOnPrimary : MusicStyle.colOnSurface

            Layout.fillWidth: true
            Layout.topMargin: MusicStyle.gapSmall
            implicitHeight: MusicStyle.railFooterHeight
            padding: 0
            leftPadding: 0
            rightPadding: 0
            topPadding: 0
            bottomPadding: 0
            leftInset: 0
            rightInset: 0
            topInset: 0
            bottomInset: 0
            buttonRadius: selected ? MusicStyle.pill(MusicStyle.railFooterHeight) : MusicStyle.radiusLarge
            buttonRadiusPressed: MusicStyle.radiusSmall
            animationsEnabled: MusicStyle.animate

            colBackground: selected ? MusicStyle.colPrimary : MusicStyle.colLayer2
            colBackgroundHover: selected ? MusicStyle.colPrimaryHover : MusicStyle.colLayer2Hover
            colBackgroundActive: selected ? MusicStyle.colPrimaryActive : MusicStyle.colLayer2Active
            colRipple: selected ? MusicStyle.colPrimaryActive : MusicStyle.colLayer2Active

            Accessible.name: Translation.tr("Preferences")
            onClicked: MusicNav.go("preferences")

            contentItem: RowLayout {
                anchors.fill: parent
                anchors.leftMargin: MusicStyle.railNavPadX
                anchors.rightMargin: MusicStyle.railNavPadX
                spacing: MusicStyle.railNavGap

                MusicIcon {
                    symbol: "settings"
                    size: MusicStyle.iconNormal
                    color: prefsBtn.fg
                }

                MusicText {
                    Layout.fillWidth: true
                    text: Translation.tr("Preferences")
                    font.family: MusicStyle.fontMain
                    font.pixelSize: MusicStyle.textLabelSize
                    font.weight: prefsBtn.selected ? MusicStyle.textTitleRowWeight : Font.DemiBold
                    color: prefsBtn.fg
                    elide: Text.ElideRight
                    verticalAlignment: Text.AlignVCenter
                }
            }

            MusicFocusRing {
                target: prefsBtn
                radiusValue: prefsBtn.buttonEffectiveRadius
            }
        }
    }
}
