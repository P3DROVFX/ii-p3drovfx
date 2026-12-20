pragma ComponentBehavior: Bound
import QtQuick
import qs.services
import qs.music

// The expressive layout's bottom dock in the style picked in Preferences (stacked, or
// A split · B widget · C cover · D ring · E tabs). A style wider than the room it gets
// falls back to stacked, which narrows. `preview` shows a sample track when nothing plays.
Item {
    id: root
    property string style: MusicStore.dockStyle
    property bool preview: false
    signal expandRequested()
    signal contextMenuRequested()

    readonly property var sampleTrack: ({
        title: Translation.tr("Song title"),
        artists: [Translation.tr("Artist")],
        source: Translation.tr("Your mix"),
        coverUrl: ""
    })
    readonly property var track: MusicPlayer.hasTrack ? MusicPlayer.current : (preview ? sampleTrack : null)
    readonly property bool fancyShown: style !== "stacked" && !!fancy.item && fancy.item.implicitWidth <= width
    readonly property Item current: fancyShown ? fancy.item : stacked
    readonly property Item originItem: current?.originItem ?? current

    implicitHeight: current ? current.implicitHeight : 0

    Loader {
        id: fancy
        active: root.style !== "stacked"
        visible: root.fancyShown
        anchors.bottom: parent.bottom
        anchors.horizontalCenter: parent.horizontalCenter
        width: item?.fillsWidth ? root.width : (item?.implicitWidth ?? 0)
        height: item?.implicitHeight ?? 0
        sourceComponent: {
            switch (root.style) {
            case "split": return splitDock;
            case "widget": return widgetDock;
            case "cover": return coverDock;
            case "ring": return ringDock;
            case "tabs": return tabsDock;
            default: return null;
            }
        }
    }

    MusicDock {
        id: stacked
        visible: !root.fancyShown
        anchors.bottom: parent.bottom
        anchors.horizontalCenter: parent.horizontalCenter
        width: Math.min(MusicStyle.dockWidth, root.width)
        track: root.track
        onExpandRequested: root.expandRequested()
        onContextMenuRequested: root.contextMenuRequested()
    }

    Component {
        id: splitDock
        MusicDockSplit {
            track: root.track
            onExpandRequested: root.expandRequested()
            onContextMenuRequested: root.contextMenuRequested()
        }
    }
    Component {
        id: widgetDock
        MusicDockWidget {
            track: root.track
            onExpandRequested: root.expandRequested()
            onContextMenuRequested: root.contextMenuRequested()
        }
    }
    Component {
        id: coverDock
        MusicDockCover {
            track: root.track
            onExpandRequested: root.expandRequested()
            onContextMenuRequested: root.contextMenuRequested()
        }
    }
    Component {
        id: ringDock
        MusicDockRing {
            track: root.track
            preview: root.preview
            onExpandRequested: root.expandRequested()
            onContextMenuRequested: root.contextMenuRequested()
        }
    }
    Component {
        id: tabsDock
        MusicDockTabs {
            track: root.track
            onExpandRequested: root.expandRequested()
            onContextMenuRequested: root.contextMenuRequested()
        }
    }
}
