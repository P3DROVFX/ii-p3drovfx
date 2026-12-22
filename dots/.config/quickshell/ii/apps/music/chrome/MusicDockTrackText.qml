import QtQuick
import QtQuick.Layouts
import qs.services
import qs.music

// Title + artists of the dock's track. The title opens Now Playing; artists are links.
ColumnLayout {
    id: root
    property var track: null
    property color tint: MusicStyle.colOnPrimaryContainer
    property int titleSize: MusicStyle.dockTitle
    property int titleLine: MusicStyle.dockTitleLine
    property var titleAxes: null
    property bool showSource: false
    property bool showArtists: true
    signal activated()

    readonly property string sourceText: String(track?.source || "").trim()
    readonly property var artistLinks: MusicNav.artistsOf(track)

    spacing: 0
    MusicText {
        Layout.fillWidth: true
        text: root.track?.title || ""
        textFormat: Text.PlainText
        elide: Text.ElideRight
        color: root.tint
        axes: root.titleAxes
        font.pixelSize: root.titleSize
        font.weight: MusicStyle.dockTitleWeight
        lineHeightMode: Text.FixedHeight
        lineHeight: root.titleLine
        HoverHandler { cursorShape: Qt.PointingHandCursor }
        TapHandler { onTapped: root.activated() }
        MusicTapTarget { label: Translation.tr("Open Now playing"); onActivated: root.activated() }
    }
    MusicArtistLinks {
        Layout.fillWidth: true
        visible: root.showArtists && (root.artistLinks.length > 0 || fallbackText.length > 0)
        artists: root.artistLinks
        suffixText: root.showSource && root.artistLinks.length > 0 && root.sourceText.length > 0 ? " · " + root.sourceText : ""
        fallbackText: root.showSource ? root.sourceText : ""
        color: root.tint
        hoverColor: root.tint
        baseOpacity: 0.8
        hoverOpacity: 1.0
        pixelSize: MusicStyle.dockSub
        weight: MusicStyle.textSmallWeight
        lineHeight: MusicStyle.dockSubLine
    }
}
