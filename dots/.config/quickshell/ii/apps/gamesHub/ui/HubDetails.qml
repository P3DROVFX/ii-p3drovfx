pragma ComponentBehavior: Bound

import QtQuick
import Quickshell
import Quickshell.Widgets
import qs.modules.common
import qs.services

/**
 * The page of one game, with what the shops say of it. It exists only while it is open, and so
 * do its pictures in memory.
 *
 * The focus goes from the buttons to the pictures, and from there on the arrows go down the text.
 */
Item {
    id: root

    property real pageTop: 0
    readonly property var row: GameLibrary.find(HubState.details)
    /// The rest of it, from the library.
    readonly property var mine: GameLibrary.current?.id === HubState.details ? GameLibrary.current : null
    readonly property var about: HubAbout.about
    readonly property string number: root.about?.from === "steam" ? root.about.number : root.row?.source === "steam" ? root.row.id.split(":")[1] : ""
    /// The trailers and then the pictures: { trailer, name, url, file, picture }.
    readonly property var media: {
        const trailers = (root.about?.trailers ?? []).filter(t => t.url).map(t => ({ trailer: true, name: t.name, url: t.url, file: t.file, picture: -1 }));
        return trailers.concat((root.about?.pictures ?? []).map((p, i) => ({ trailer: false, name: "", url: "", file: p.file, picture: i })).filter(p => p.file));
    }
    /// The banner behind: a game that has none takes the first picture.
    readonly property var game: {
        const large = HubAbout.large[0];
        if (!root.row || root.row.art?.hero || !large)
            return root.row;
        return Object.assign({}, root.row, { art: Object.assign({}, root.row.art, { hero: large }) });
    }

    /// "actions", "media" or "text".
    property string stop: "actions"
    property int action: 0
    property int picture: 0
    /// One of `media`, as large as the screen, or -1.
    property int shown: -1

    onAboutChanged: if (root.about && !root.row?.art?.hero)
        HubAbout.enlarge(0)

    readonly property var actions: {
        const out = [
            { icon: HubText.action(root.row).icon, text: HubText.action(root.row).text, main: true, act: () => HubState.play(root.row) },
            { icon: "favorite", filled: root.row?.fav ?? false, act: () => HubState.toggleFavorite(root.row) }
        ];
        if (root.number !== "") {
            if (["installed", "updating"].includes(root.row?.state) && root.row?.source === "steam" && root.row?.needsUpdate)
                out.push({ icon: "download", text: HubText.tr("See the update in Steam"), act: () => HubState.seeDownload(root.row) });
            out.push({
                icon: "storefront",
                text: HubText.tr("Page in the store"),
                act: () => {
                    HubState.say(HubText.fill("Opening %1", HubText.sources.steam));
                    GameLibrary.openLauncher("steam", `store/${root.number}`);
                }
            });
        }
        out.push({ icon: "more_horiz", act: () => HubState.openSheet("game", root.row.id) });
        return out;
    }

    function act(name: string): void {
        if (root.shown >= 0) {
            if (name === "left" || name === "right")
                root.turn(name === "left" ? -1 : 1);
            else if (name === "back" || name === "accept" || name === "details")
                root.shown = -1;
            return;
        }
        const line = Math.round(320 * HubTheme.u), last = page.contentHeight - page.height;
        switch (name) {
        case "up":
            if (root.stop === "text" && page.contentY - line > root.mediaAt) {
                glide.go(page.contentY - line);
            } else if (root.stop !== "actions") {
                root.stop = root.stop === "text" && root.media.length > 0 ? "media" : "actions";
                glide.go(root.stop === "media" ? root.mediaAt : 0);
            } else {
                return;
            }
            break;
        case "down":
            if (root.stop === "actions" && root.media.length > 0) {
                root.stop = "media";
                glide.go(root.mediaAt);
            } else if (last > 0) {
                root.stop = "text";
                glide.go(Math.min(last, (glide.running ? glide.to : page.contentY) + line));
            }
            break;
        case "left":
        case "right": {
            const way = name === "left" ? -1 : 1;
            if (root.stop === "actions")
                root.action = Math.max(0, Math.min(root.actions.length - 1, root.action + way));
            else if (root.stop === "media")
                root.picture = Math.max(0, Math.min(root.media.length - 1, root.picture + way));
            break;
        }
        case "accept":
            if (root.stop === "actions")
                root.actions[Math.min(root.action, root.actions.length - 1)].act();
            else if (root.stop === "media")
                root.see(root.picture);
            break;
        case "favorite":
            HubState.toggleFavorite(root.row);
            break;
        case "menu":
            HubState.openSheet("game", root.row.id);
            break;
        case "back":
        case "details":
            HubState.closeDetails();
            break;
        }
    }

    /// Where the page has to be for the pictures to be whole in the screen.
    readonly property real mediaAt: Math.max(0, rail.y + rail.height + Math.round(40 * HubTheme.u) - page.height)

    function see(index: int): void {
        const one = root.media[index];
        root.stop = "media";
        root.picture = index;
        if (!one.trailer) {
            root.shown = index;
            HubAbout.enlarge(one.picture);
            return;
        }
        HubState.say(HubText.fill("Opening %1", one.name || "trailer"));
        // mpv plays it alone. Without it, the page of the shop has it too.
        Quickshell.execDetached(["sh", "-c", 'command -v mpv >/dev/null 2>&1 && exec mpv --fs --force-window=immediate -- "$0"; exec xdg-open "$1"', one.url, `https://store.steampowered.com/app/${root.number}/`]);
    }

    /// The pictures one after the other, over the trailers.
    function turn(way: int): void {
        const to = root.shown + way;
        if (root.media[to] && !root.media[to].trailer) {
            root.shown = to;
            root.picture = to;
            HubAbout.enlarge(root.media[to].picture);
        }
    }

    component Card: Rectangle {
        default property alias content: column.data
        property string title: ""
        width: parent.width
        height: column.height + Math.round(56 * HubTheme.u)
        radius: Math.round(32 * HubTheme.u)
        color: HubTheme.alpha(HubTheme.m3surfaceContainerLow, 0.9)

        Column {
            id: column
            x: Math.round(32 * HubTheme.u)
            y: Math.round(28 * HubTheme.u)
            width: parent.width - 2 * x
            spacing: Math.round(16 * HubTheme.u)

            HubLabel {
                visible: text !== ""
                text: parent.parent.title
                font.pixelSize: Math.round(24 * HubTheme.u)
                weight: Font.Bold
            }
        }
    }

    component Words: HubLabel {
        width: parent.width
        wrapMode: Text.Wrap
        elide: Text.ElideNone
        lineHeight: 1.25
        color: HubTheme.m3onSurfaceVariant
    }

    component Chip: Rectangle {
        property string face: ""
        property string label: ""
        visible: label !== ""
        width: inside.width + Math.round(36 * HubTheme.u)
        height: Math.round(44 * HubTheme.u)
        radius: height / 2
        color: HubTheme.alpha(HubTheme.m3surfaceContainerHigh, 0.92)

        Row {
            id: inside
            anchors.centerIn: parent
            spacing: Math.round(8 * HubTheme.u)
            HubIcon {
                anchors.verticalCenter: parent.verticalCenter
                text: parent.parent.face
                size: 20
                filled: true
                color: HubTheme.m3primary
            }
            HubLabel {
                anchors.verticalCenter: parent.verticalCenter
                text: parent.parent.label
                weight: Font.DemiBold
            }
        }
    }

    Flickable {
        id: page
        anchors.fill: parent
        anchors.topMargin: root.pageTop
        clip: true
        boundsBehavior: Flickable.StopAtBounds
        contentHeight: content.height + Math.round(60 * HubTheme.u)
        onMovementStarted: glide.stop()

        HubMove {
            id: glide
            target: page
            property: "contentY"
            motion: Appearance.animation.elementMoveEnter
            function go(y: real): void {
                glide.to = y;
                glide.restart();
            }
        }

        Column {
            id: content
            x: Math.round(56 * HubTheme.u)
            width: page.width - 2 * x
            topPadding: Math.round(90 * HubTheme.u)
            spacing: Math.round(22 * HubTheme.u)

            HubLabel {
                width: parent.width
                text: [HubText.source(root.row)].concat(root.about?.developers?.slice(0, 2) ?? [], root.about?.date || [], root.about?.genres?.slice(0, 3).join(", ") || []).join("  ·  ")
                color: HubTheme.m3onSurfaceVariant
                font.pixelSize: Math.round(20 * HubTheme.u)
                weight: Font.DemiBold
            }
            HubLabel {
                width: Math.round(1300 * HubTheme.u)
                height: Math.round(84 * HubTheme.u)
                text: root.row?.title ?? ""
                weight: Font.Bold
                font.pixelSize: Math.round(72 * HubTheme.u)
                fontSizeMode: Text.HorizontalFit
                minimumPixelSize: Math.round(36 * HubTheme.u)
            }
            HubLabel {
                text: root.row ? HubText.line(root.row) : ""
                color: HubTheme.m3onSurfaceVariant
                font.pixelSize: Math.round(20 * HubTheme.u)
            }
            HubProgress {
                visible: transfer !== null
                transfer: HubDownloads.of(HubState.details)
                width: Math.round(480 * HubTheme.u)
            }
            Row {
                spacing: Math.round(10 * HubTheme.u)
                visible: height > 0

                Chip {
                    readonly property var rating: root.about?.rating ?? null
                    face: (rating?.good ?? 100) >= 50 ? "thumb_up" : "thumb_down"
                    label: rating ? `${rating.text}, ${rating.good}%` : ""
                }
                Chip {
                    face: "star"
                    label: root.about?.critics > 0 ? `Metacritic ${root.about.critics}` : ""
                }
                Chip {
                    face: "group"
                    label: HubAbout.players > 0 ? HubText.fill("%1 playing now", HubAbout.players.toLocaleString(Qt.locale(HubText.language), "f", 0)) : ""
                }
                Chip {
                    readonly property int total: HubAbout.unlocked?.total ?? root.about?.achievements ?? 0
                    face: "trophy"
                    label: total === 0 ? "" : HubText.fill("%1 achievements", HubAbout.unlocked?.total ? `${HubAbout.unlocked.have}/${total}` : total)
                }
            }
            Row {
                spacing: Math.round(12 * HubTheme.u)

                Repeater {
                    model: root.actions.length

                    HubButton {
                        required property int index
                        readonly property var what: root.actions[index] ?? ({})
                        face: what.icon ?? ""
                        label: what.text ?? ""
                        filled: what.main || what.filled || false
                        selected: what.main ?? false
                        focused: root.stop === "actions" && root.action === index
                        onActivated: {
                            root.stop = "actions";
                            root.action = index;
                            what.act();
                        }
                    }
                }
            }
            HubLabel {
                visible: text !== ""
                text: HubAbout.asking && !root.about ? HubText.tr("Asking the stores about it…") : HubAbout.offline && !root.about ? HubText.tr("The stores did not answer. What is known without them is below.") : !HubAbout.asking && !root.about?.from ? HubText.tr("No store knows this game. What is known without them is below.") : ""
                color: HubTheme.m3onSurfaceVariant
            }

            ListView {
                id: rail
                visible: root.media.length > 0
                // To the edges of the screen.
                x: -content.x
                width: page.width
                height: Math.round(252 * HubTheme.u)
                orientation: ListView.Horizontal
                spacing: Math.round(16 * HubTheme.u)
                leftMargin: content.x
                rightMargin: content.x
                boundsBehavior: Flickable.StopAtBounds
                cacheBuffer: 0
                model: root.media.length
                currentIndex: root.picture
                highlightFollowsCurrentItem: true
                highlightRangeMode: ListView.ApplyRange
                preferredHighlightBegin: leftMargin
                preferredHighlightEnd: width - Math.round(300 * HubTheme.u)
                highlightMoveDuration: Appearance.animation.elementMoveEnter.duration
                highlightMoveVelocity: -1

                delegate: Rectangle {
                    id: one
                    required property int index
                    readonly property var what: root.media[index] ?? ({})
                    readonly property bool focused: root.stop === "media" && root.picture === index
                    width: Math.round(424 * HubTheme.u)
                    height: ListView.view.height
                    radius: Math.round(28 * HubTheme.u)
                    color: HubTheme.alpha(HubTheme.m3primary, one.focused ? 1 : 0)
                    Behavior on color {
                        HubTint {}
                    }

                    ClippingRectangle {
                        anchors.fill: parent
                        anchors.margins: Math.round(7 * HubTheme.u)
                        radius: Math.round(22 * HubTheme.u)
                        color: HubTheme.m3surfaceContainerHigh

                        Image {
                            anchors.fill: parent
                            source: one.what.file ? `file://${one.what.file}` : ""
                            sourceSize.width: width
                            fillMode: Image.PreserveAspectCrop
                            asynchronous: true
                        }
                        Rectangle {
                            visible: one.what.trailer ?? false
                            anchors.centerIn: parent
                            width: Math.round(72 * HubTheme.u)
                            height: width
                            radius: width / 2
                            color: HubTheme.alpha(HubTheme.m3surfaceContainerLow, 0.86)
                            HubIcon {
                                anchors.centerIn: parent
                                text: "play_arrow"
                                filled: true
                                size: 40
                            }
                        }
                    }
                    MouseArea {
                        anchors.fill: parent
                        cursorShape: Qt.PointingHandCursor
                        onClicked: root.see(one.index)
                    }
                }
            }

            Row {
                width: parent.width
                spacing: Math.round(20 * HubTheme.u)

                Column {
                    width: Math.round((parent.width - parent.spacing) * 0.64)
                    spacing: Math.round(20 * HubTheme.u)

                    Card {
                        visible: (root.about?.short || root.about?.text || "") !== ""
                        title: HubText.tr("About the game")
                        Words {
                            id: short
                            visible: text !== ""
                            text: root.about?.short ?? ""
                            color: HubTheme.m3onSurface
                            font.pixelSize: Math.round(20 * HubTheme.u)
                        }
                        Words {
                            id: long
                            visible: text !== "" && text !== short.text
                            text: root.about?.text ?? ""
                        }
                    }
                    Card {
                        visible: root.about?.reviews?.length > 0
                        title: HubText.tr("Reviews")
                        Repeater {
                            model: root.about?.reviews ?? []
                            Row {
                                id: review
                                required property var modelData
                                width: parent.width
                                spacing: Math.round(16 * HubTheme.u)
                                HubIcon {
                                    text: review.modelData.up ? "thumb_up" : "thumb_down"
                                    filled: true
                                    color: review.modelData.up ? HubTheme.m3primary : HubTheme.m3onSurfaceVariant
                                }
                                Column {
                                    width: parent.width - Math.round(44 * HubTheme.u)
                                    Words {
                                        text: review.modelData.text
                                        maximumLineCount: 5
                                        elide: Text.ElideRight
                                    }
                                    HubLabel {
                                        text: HubText.fill("%1 h played", review.modelData.hours)
                                        color: HubTheme.m3outline
                                        font.pixelSize: Math.round(15 * HubTheme.u)
                                    }
                                }
                            }
                        }
                    }
                }

                Column {
                    width: parent.width - parent.spacing - Math.round((parent.width - parent.spacing) * 0.64)
                    spacing: Math.round(20 * HubTheme.u)

                    Card {
                        title: HubText.tr("Details")
                        Repeater {
                            model: [
                                [HubText.tr("Developer"), root.about?.developers?.join(", ")],
                                [HubText.tr("Publisher"), root.about?.publishers?.join(", ")],
                                [HubText.tr("Released"), root.about?.date],
                                [HubText.tr("Genres"), root.about?.genres?.join(", ")],
                                [HubText.tr("Features"), root.about?.features?.join(", ")],
                                [HubText.tr("Languages"), root.about?.languages],
                                [HubText.tr("Runs with"), root.mine?.runner],
                                [HubText.tr("Size"), HubText.size(root.mine?.size ?? 0)],
                                [HubText.tr("Folder"), root.mine?.folder || root.mine?.file],
                                [HubText.tr("It needs"), root.about?.needs],
                                // Found by its name, and it can be another one.
                                [HubText.tr("According to"), root.about?.from === "steam" && root.row?.source !== "steam" ? HubText.fill("Steam's page of “%1”", root.about.name) : root.about?.from === "nintendo" ? HubText.fill("Nintendo's page of “%1”", root.about.name) : ""]
                            ].filter(fact => fact[1])
                            Column {
                                id: fact
                                required property var modelData
                                width: parent.width
                                HubLabel {
                                    text: fact.modelData[0]
                                    color: HubTheme.m3outline
                                    font.pixelSize: Math.round(15 * HubTheme.u)
                                }
                                Words {
                                    text: fact.modelData[1]
                                    color: HubTheme.m3onSurface
                                    wrapMode: Text.WrapAtWordBoundaryOrAnywhere
                                    font.pixelSize: Math.round(17 * HubTheme.u)
                                }
                            }
                        }
                    }
                    Card {
                        visible: root.about?.news?.length > 0
                        title: HubText.tr("News")
                        Repeater {
                            model: root.about?.news ?? []
                            Column {
                                id: news
                                required property var modelData
                                width: parent.width
                                spacing: Math.round(4 * HubTheme.u)
                                Words {
                                    text: news.modelData.title
                                    color: HubTheme.m3onSurface
                                    weight: Font.DemiBold
                                }
                                HubLabel {
                                    text: HubText.ago(news.modelData.date)
                                    color: HubTheme.m3outline
                                    font.pixelSize: Math.round(15 * HubTheme.u)
                                }
                                Words {
                                    text: news.modelData.text
                                    maximumLineCount: 4
                                    elide: Text.ElideRight
                                    font.pixelSize: Math.round(17 * HubTheme.u)
                                }
                            }
                        }
                    }
                }
            }
        }
    }

    HubButton {
        x: Math.round(56 * HubTheme.u)
        y: root.pageTop - height - Math.round(12 * HubTheme.u)
        size: 52
        face: "arrow_back"
        label: HubText.tr("Back")
        onActivated: HubState.closeDetails()
    }

    // One picture, as large as the screen.
    Rectangle {
        anchors.fill: parent
        color: HubTheme.m3background
        opacity: root.shown >= 0 ? 1 : 0
        visible: opacity > 0
        Behavior on opacity {
            HubMove {}
        }

        Image {
            readonly property var what: root.media[root.shown] ?? null
            anchors.fill: parent
            source: what ? `file://${HubAbout.large[what.picture] ?? what.file}` : ""
            sourceSize.width: width
            fillMode: Image.PreserveAspectFit
            asynchronous: true
            // The small one stays until the large one is read.
            retainWhileLoading: true
        }
        MouseArea {
            anchors.fill: parent
            onClicked: root.shown = -1
            onWheel: event => root.turn(event.angleDelta.y > 0 ? -1 : 1)
        }
    }
}
