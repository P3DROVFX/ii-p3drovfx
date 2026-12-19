pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Layouts
import qs.services
import qs.music

// Estilo B (§8.3): mini player on top (pc, 36 36 8 8, no progress bar) and the
// navigation bar below (hst, 8 8 34 34), one pill split in half.
ColumnLayout {
    id: root
    signal expandRequested()
    signal contextMenuRequested(real xPos, real yPos)

    readonly property bool narrow: width < MusicStyle.dockNarrowWidth
    readonly property var navItems: MusicStore.signedIn ? [
        { id: "home", label: Translation.tr("Home"), symbol: "home" },
        { id: "explore", label: Translation.tr("Explore"), symbol: "explore" },
        { id: "library", label: Translation.tr("Library"), symbol: "library_music" },
        { id: "liked", label: Translation.tr("Liked"), symbol: "favorite" },
        { id: "history", label: Translation.tr("History"), symbol: "history" }
    ] : [
        { id: "home", label: Translation.tr("Home"), symbol: "home" },
        { id: "explore", label: Translation.tr("Explore"), symbol: "explore" },
        { id: "library", label: Translation.tr("Library"), symbol: "library_music" },
        { id: "signin", label: Translation.tr("Sign in"), symbol: "login", accent: true }
    ]

    spacing: MusicStyle.dockGap

    Rectangle {
        id: mini
        Layout.fillWidth: true
        Layout.preferredHeight: MusicStyle.dockMiniHeight
        visible: MusicPlayer.hasTrack
        topLeftRadius: MusicStyle.dockMiniRadius
        topRightRadius: MusicStyle.dockMiniRadius
        bottomLeftRadius: MusicStyle.dockJoinRadius
        bottomRightRadius: MusicStyle.dockJoinRadius
        color: MusicStyle.colFloatingPrimaryContainer

        // Opaque to the page underneath: clicks, hover and wheel stop here.
        MouseArea {
            anchors.fill: parent
            acceptedButtons: Qt.AllButtons
            hoverEnabled: true
            onWheel: wheel => wheel.accepted = true
            onClicked: mouse => { if (mouse.button === Qt.RightButton) root.contextMenuRequested(mouse.x + mini.x, mouse.y + mini.y); }
        }

        RowLayout {
            anchors.fill: parent
            anchors.leftMargin: MusicStyle.dockMiniPadX
            anchors.rightMargin: MusicStyle.dockMiniPadX
            spacing: MusicStyle.gap

            MusicCover {
                size: MusicStyle.dockCover
                shape: "Cookie12Sided"
                url: MusicPlayer.current?.coverUrl || ""
                fallbackBackground: MusicStyle.colOnPrimaryContainerSoft
                fallbackColor: MusicStyle.colOnPrimaryContainer
            }
            Item {
                Layout.fillWidth: true
                Layout.fillHeight: true
                ColumnLayout {
                    anchors.verticalCenter: parent.verticalCenter
                    width: parent.width
                    spacing: 0
                    MusicText {
                        Layout.fillWidth: true
                        text: MusicPlayer.current?.title || ""
                        textFormat: Text.PlainText
                        elide: Text.ElideRight
                        color: MusicStyle.colOnPrimaryContainer
                        font.pixelSize: MusicStyle.textTitleRowSize
                        font.weight: MusicStyle.textTitleRowWeight
                        lineHeightMode: Text.FixedHeight
                        lineHeight: MusicStyle.textTitleRowLineHeight
                    }
                    MusicText {
                        Layout.fillWidth: true
                        text: [MusicPlayer.current?.artistsText || "", MusicPlayer.current?.source || ""].filter(x => x).join(" · ")
                        visible: text.length > 0
                        textFormat: Text.PlainText
                        elide: Text.ElideRight
                        color: MusicStyle.colOnPrimaryContainer
                        opacity: 0.8
                        font.pixelSize: MusicStyle.textSmallSize
                        font.weight: MusicStyle.textSmallWeight
                    }
                }
                MouseArea {
                    anchors.fill: parent
                    cursorShape: Qt.PointingHandCursor
                    onClicked: root.expandRequested()
                }
            }
            MusicIconButton {
                visible: MusicStore.caps.like
                symbol: "favorite"
                label: Translation.tr("Like")
                kind: "onpc-soft"
                fillIcon: (MusicPlayer.current?.liked ?? "unknown") === "yes"
                size: MusicStyle.iconButton
                iconPx: MusicStyle.iconNormal
            }
            MusicIconButton {
                symbol: MusicPlayer.isPlaying || MusicPlayer.isLoading ? "pause" : "play_arrow"
                label: MusicPlayer.isPlaying ? Translation.tr("Pause") : Translation.tr("Play")
                kind: "onpc"
                fillIcon: true
                busy: MusicPlayer.isLoading
                size: MusicStyle.iconButtonLarge
                iconPx: MusicStyle.iconPlay
                onClicked: MusicPlayer.togglePlay()
            }
            MusicIconButton {
                symbol: "skip_next"
                label: Translation.tr("Next")
                kind: "onpc-soft"
                fillIcon: true
                isEnabled: MusicPlayer.canNext
                size: MusicStyle.iconButton
                iconPx: MusicStyle.iconMedium
                onClicked: MusicPlayer.next()
            }
        }
    }

    Rectangle {
        Layout.fillWidth: true
        Layout.preferredHeight: MusicStyle.dockNavHeight
        readonly property real joined: MusicPlayer.hasTrack ? MusicStyle.dockJoinRadius : MusicStyle.dockNavRadius
        topLeftRadius: joined
        topRightRadius: joined
        bottomLeftRadius: MusicStyle.dockNavRadius
        bottomRightRadius: MusicStyle.dockNavRadius
        color: MusicStyle.colFloatingSurface
        // Opaque to the page underneath: clicks, hover and wheel stop here.
        MouseArea {
            anchors.fill: parent
            acceptedButtons: Qt.AllButtons
            hoverEnabled: true
            onWheel: wheel => wheel.accepted = true
        }

        RowLayout {
            anchors.fill: parent
            anchors.margins: MusicStyle.dockNavPad
            spacing: MusicStyle.dockGap
            Repeater {
                model: root.navItems
                MusicButton {
                    required property var modelData
                    readonly property bool selected: MusicNav.currentPage === modelData.id
                    Layout.fillWidth: true
                    stretch: true
                    size: MusicStyle.dockNavItemHeight
                    iconSize: MusicStyle.iconMedium
                    padX: root.narrow ? MusicStyle.dockItemPadNarrow : MusicStyle.dockItemPad
                    labelWeight: selected ? MusicStyle.textSectionWeight : MusicStyle.textLabelWeight
                    symbol: modelData.symbol
                    fillIcon: selected
                    label: modelData.label
                    kind: selected ? "filled" : modelData.accent ? "tertiary-container" : "text-surface"
                    onClicked: MusicNav.go(modelData.id)
                }
            }
        }
    }
}
