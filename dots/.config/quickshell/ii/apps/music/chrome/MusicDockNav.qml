pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Layouts
import qs.services
import qs.music

// The dock's tabs, every one labelled (Início B · dock variações). `from`/`to` slice the
// list so a style can put the player between tabs (E); `fill` stretches them over a
// given width (stacked, C).
RowLayout {
    id: root
    property int itemHeight: MusicStyle.dockBarItem
    property int itemPad: MusicStyle.dockBarItemPad
    property int from: 0
    property int to: -1
    property bool fill: false

    readonly property var allItems: (!MusicSources.online || MusicStore.signedIn) ? [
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
    readonly property int currentIndex: allItems.findIndex(it => it.id === MusicNav.currentPage)
    readonly property var shown: allItems.slice(from, to < 0 ? allItems.length : to)

    spacing: MusicStyle.dockGap
    visible: shown.length > 0

    Repeater {
        model: root.shown
        MusicButton {
            required property var modelData
            readonly property bool selected: MusicNav.currentPage === modelData.id
            Layout.fillWidth: root.fill
            stretch: root.fill
            size: root.itemHeight
            iconSize: MusicStyle.iconMedium
            padX: root.itemPad
            labelWeight: selected ? MusicStyle.textSectionWeight : MusicStyle.textLabelWeight
            symbol: modelData.symbol
            fillIcon: selected
            label: modelData.label
            kind: selected ? "filled" : modelData.accent ? "tertiary-container" : "text-surface"
            onClicked: MusicNav.go(modelData.id)
        }
    }
}
