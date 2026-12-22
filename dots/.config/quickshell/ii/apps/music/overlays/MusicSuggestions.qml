pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Layouts
import qs.services
import qs.music

// Search suggestions (§9.3): an in-scene popup under the header field, same width,
// hi background, r23, pad 6. Empty + focused: recent searches. Typing: text suggestions
// (typed part 600, rest 400, north_west copies without searching) + up to 3 direct results.
// Debounce 200 ms; a reply for an older term is dropped.
Item {
    id: root
    property Item field: null       // the header TextInput
    property Item frame: null       // the header search box (position and width)
    property bool dismissed: false
    property int current: -1
    property string term: field?.text?.trim() ?? ""
    property var textHits: []
    property var directHits: []
    property int serial: 0
    signal submitted(string query)

    readonly property bool focused: field?.activeFocus ?? false
    readonly property var rows: term.length === 0
        ? MusicStore.recentSearches.map(q => ({ kind: "recent", text: q }))
        : textHits.map(q => ({ kind: "text", text: q })).concat(directHits.map(i => ({ kind: "item", item: i })))
    readonly property bool open: focused && !dismissed && rows.length > 0

    onTermChanged: {
        dismissed = false;
        current = -1;
        if (!term) {
            textHits = [];
            directHits = [];
            return;
        }
        debounce.restart();
    }
    onFocusedChanged: if (focused) dismissed = false

    Timer {
        id: debounce
        interval: MusicStyle.searchDebounce
        onTriggered: {
            const id = ++root.serial;
            const asked = root.term;
            if (!MusicSources.online) {
                root.textHits = [];
                root.directHits = MusicSources.searchLocal(asked, MusicStyle.searchDirectMax);
                return;
            }
            MusicStore.backend.call({ op: "suggestions", query: asked }, result => {
                if (id !== root.serial || asked !== root.term) return;
                root.textHits = result.ok ? (result.data || []).filter(x => typeof x === "string").slice(0, MusicStyle.searchSuggestionsMax) : [];
            });
            MusicStore.backend.call({ op: "search", query: asked, filter: "songs", limit: MusicStyle.searchDirectMax }, result => {
                if (id !== root.serial || asked !== root.term) return;
                root.directHits = result.ok ? (result.data || []).slice(0, MusicStyle.searchDirectMax) : [];
            });
        }
    }

    // Keys forwarded by the field. Return true when consumed.
    function key(name: string): bool {
        if (!open) return false;
        if (name === "down") current = Math.min(rows.length - 1, current + 1);
        else if (name === "up") current = Math.max(-1, current - 1);
        else if (name === "escape") dismissed = true;
        else if (name === "enter") {
            if (current < 0) return false;
            activate(rows[current]);
        } else return false;
        return true;
    }
    function activate(row) {
        dismissed = true;
        if (row.kind === "item") {
            if (!MusicSources.isTrackPlayable(row.item)) {
                const isExplicitUnavailable = row.item?.available === false;
                MusicStore.toast(
                    isExplicitUnavailable
                        ? Translation.tr("This song is not available")
                        : Translation.tr("Unavailable while offline"),
                    isExplicitUnavailable ? "block" : "cloud_off", "info", "", null);
                return;
            }
            MusicPlayer.playCollection([row.item], 0, "");
            return;
        }
        field.text = row.text;
        submitted(row.text);
    }
    function highlight(text: string): string {
        const esc = s => s.replace(/&/g, "&amp;").replace(/</g, "&lt;");
        const lower = text.toLowerCase();
        const t = term.toLowerCase();
        if (!t || !lower.startsWith(t)) return esc(text);
        return "<b>" + esc(text.slice(0, t.length)) + "</b>" + esc(text.slice(t.length));
    }

    visible: open
    z: 25
    readonly property point origin: frame && open ? frame.mapToItem(parent, 0, frame.height) : Qt.point(0, 0)
    x: origin.x
    y: origin.y + MusicStyle.gapTiny
    width: frame?.width ?? 0
    height: panel.implicitHeight

    Rectangle {
        id: panel
        width: parent.width
        implicitHeight: list.implicitHeight + MusicStyle.menuPad * 2
        radius: MusicStyle.trackGroupRadius
        color: MusicStyle.colFloatingSurface
        ColumnLayout {
            id: list
            anchors.left: parent.left
            anchors.right: parent.right
            anchors.top: parent.top
            anchors.margins: MusicStyle.menuPad
            spacing: 0
            MusicText {
                visible: root.term.length === 0
                Layout.leftMargin: MusicStyle.gapLarge
                Layout.topMargin: MusicStyle.gapSmall
                Layout.bottomMargin: MusicStyle.gapTiny
                text: Translation.tr("Recent searches")
                color: MusicStyle.colSubtext
                font.pixelSize: MusicStyle.textCaptionSize
                font.weight: MusicStyle.textCaptionWeight
                font.letterSpacing: MusicStyle.textCaptionTracking
                font.capitalization: Font.AllUppercase
            }
            Repeater {
                model: root.rows
                Rectangle {
                    id: row
                    required property var modelData
                    required property int index
                    readonly property bool isItem: modelData.kind === "item"
                    readonly property bool isPressed: rowMouse.pressed
                    readonly property bool isHighlighted: isPressed || root.current === index || hover.hovered
                    Layout.fillWidth: true
                    implicitHeight: isItem ? MusicStyle.trackRowHeight : MusicStyle.searchSuggestionRow
                    radius: MusicStyle.trackInnerRadius * 3
                    color: "transparent"
                    Rectangle {
                        id: rowFill
                        anchors.fill: parent
                        radius: row.radius
                        color: row.isPressed ? MusicStyle.colSurfaceHighestActive : MusicStyle.colSurfaceHighest
                        opacity: row.isHighlighted ? 1 : 0
                        Behavior on opacity {
                            enabled: MusicStyle.animate
                            NumberAnimation {
                                duration: MusicStyle.motionFast.duration
                                easing.type: MusicStyle.motionFast.type
                                easing.bezierCurve: MusicStyle.motionFast.bezierCurve
                            }
                        }
                        Behavior on color {
                            enabled: MusicStyle.animate
                            ColorAnimation {
                                duration: MusicStyle.motionFast.duration
                                easing.type: MusicStyle.motionFast.type
                                easing.bezierCurve: MusicStyle.motionFast.bezierCurve
                            }
                        }
                    }
                    HoverHandler {
                        id: hover
                        cursorShape: Qt.PointingHandCursor
                    }
                    Accessible.role: Accessible.ListItem
                    Accessible.name: String(modelData.item?.title || modelData.text || modelData.query || "")
                    Accessible.focused: root.current === index
                    Accessible.onPressAction: root.activate(row.modelData)
                    MouseArea {
                        id: rowMouse
                        anchors.fill: parent
                        acceptedButtons: Qt.LeftButton
                        cursorShape: Qt.PointingHandCursor
                        onClicked: root.activate(row.modelData)
                    }
                    MusicFocusRing {
                        active: root.current === row.index && MusicStore.keyboardNav
                        inset: true
                        radiusValue: row.radius
                    }
                    RowLayout {
                        anchors.fill: parent
                        anchors.leftMargin: MusicStyle.gapLarge
                        anchors.rightMargin: MusicStyle.gapSmall
                        spacing: MusicStyle.gap
                        MusicIcon {
                            visible: !row.isItem
                            symbol: row.modelData.kind === "recent" ? "history" : "search"
                            size: MusicStyle.iconSmall
                            color: MusicStyle.colSubtext
                        }
                        MusicCover {
                            visible: row.isItem
                            size: MusicStyle.iconButtonSmall
                            radius: MusicStyle.radiusSmall
                            url: row.modelData.item?.thumbnail || ""
                        }
                        ColumnLayout {
                            Layout.fillWidth: true
                            spacing: 0
                            MusicText {
                                Layout.fillWidth: true
                                text: row.isItem ? row.modelData.item.title : row.modelData.kind === "text" ? root.highlight(row.modelData.text) : row.modelData.text
                                textFormat: row.modelData.kind === "text" ? Text.StyledText : Text.PlainText
                                elide: Text.ElideRight
                                color: MusicStyle.colOnSurface
                                font.pixelSize: MusicStyle.textLabelSize
                                font.weight: row.isItem ? MusicStyle.textLabelWeight : Font.Normal
                            }
                            MusicArtistLinks {
                                Layout.fillWidth: true
                                visible: row.isItem && (hasLinks || fallbackText.length > 0)
                                artists: row.isItem ? MusicNav.artistsOf(row.modelData.item) : []
                                readonly property bool itemPlayable: row.isItem && MusicSources.isTrackPlayable(row.modelData.item)
                                readonly property string statusLabel: !row.isItem || itemPlayable
                                    ? ""
                                    : (row.modelData.item?.available === false ? Translation.tr("Unavailable") : Translation.tr("Offline"))
                                prefixText: statusLabel.length > 0
                                    ? statusLabel + " · " + Translation.tr("Song") + " · "
                                    : Translation.tr("Song") + " · "
                                fallbackText: row.isItem
                                    ? (statusLabel.length > 0 ? statusLabel + " · " + Translation.tr("Song") : Translation.tr("Song"))
                                    : ""
                                color: MusicStyle.colSubtext
                                hoverColor: MusicStyle.colPrimary
                                pixelSize: MusicStyle.textSmallSize
                                weight: MusicStyle.textSmallWeight
                                lineHeightMode: Text.FixedHeight
                                lineHeight: MusicStyle.textSmallLineHeight
                                onNavigated: root.dismissed = true
                            }
                        }
                        MusicIconButton {
                            visible: !row.isItem
                            size: MusicStyle.iconButtonSmall
                            symbol: row.modelData.kind === "recent" ? "close" : "north_west"
                            label: row.modelData.kind === "recent" ? Translation.tr("Remove from recent searches") : Translation.tr("Copy to the search field")
                            onClicked: {
                                if (row.modelData.kind === "recent") MusicStore.removeRecent(row.modelData.text);
                                else {
                                    root.field.text = row.modelData.text;
                                    root.field.forceActiveFocus();
                                }
                            }
                        }
                    }
                }
            }
        }
    }
}
