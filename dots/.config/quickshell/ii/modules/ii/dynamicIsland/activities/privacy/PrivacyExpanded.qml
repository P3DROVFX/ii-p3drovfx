pragma ComponentBehavior: Bound

import QtQuick
import Quickshell
import Quickshell.Wayland
import qs.services
import qs.modules.common
import qs.modules.common.widgets
import qs.modules.ii.dynamicIsland.core
import qs.modules.ii.dynamicIsland.activities.parts

/**
 * Who is using the microphone, the camera or the screen: the app itself, what it holds and
 * for how long, the way to its window, and silence for the microphone. One app is a card;
 * more are a line each.
 */
Item {
    id: root

    /** Example data from the Settings preview (IslandPreviewStage); null on the island. */
    property var sample: null
    readonly property var source: root.sample ? null : IslandPolicy.sourceFor(root.parent, "privacy")
    readonly property var items: Array.from((root.sample ? root.sample.items : Privacy.activeItems) ?? [])
    /** One per app: { name, kinds, since }. */
    readonly property var held: {
        const apps = [];
        for (const item of root.items) {
            const name = String(item.app ?? "");
            const kind = String(item.kind);
            const since = root.sample ? Number(item.since ?? 0) : root.source?.sinceOf ? root.source.sinceOf(kind, name) : 0;
            const known = apps.find(app => app.name === name);
            if (!known) {
                apps.push({ name: name, kinds: [kind], since: since });
                continue;
            }
            if (known.kinds.indexOf(kind) === -1)
                known.kinds.push(kind);
            if (since > 0 && (known.since <= 0 || since < known.since))
                known.since = since;
        }
        for (const app of apps)
            app.kinds.sort((a, b) => Privacy.kindOrder.indexOf(a) - Privacy.kindOrder.indexOf(b));
        return apps;
    }
    /** Kept through the fold, when the last app has let go. */
    property var apps: []
    onHeldChanged: if (root.held.length > 0) root.apps = root.held
    readonly property bool single: root.apps.length <= 1
    readonly property var app: root.apps[0] ?? { name: "", kinds: [], since: 0 }
    readonly property bool listens: root.apps.some(app => app.kinds.indexOf("microphone") !== -1)
    readonly property bool micMuted: Audio.source?.audio?.muted ?? false
    readonly property var appWindow: root.windowOf(root.app.name)

    readonly property real margin: 22
    readonly property real rowHeight: 56
    readonly property real inner: root.preferredExpandedWidth - 2 * root.margin
    readonly property real preferredExpandedWidth: 400
    readonly property real preferredExpandedRadius: Math.round(1.4 * Appearance.rounding.large)
    readonly property bool hasButtons: root.listens || root.single && root.appWindow !== null
    readonly property real buttonsY: root.margin + (root.single ? 88 : list.height) + 16
    readonly property real preferredExpandedHeight: root.buttonsY + (root.hasButtons ? 52 + root.margin : root.margin - 16)
    implicitHeight: root.preferredExpandedHeight

    /** A badge per sensor in `Privacy.activeKinds` order, as the pill has its markers. */
    readonly property var heroItems: {
        const rows = [];
        if (root.single)
            rows.push(badges);
        for (let i = 0; i < rowsOf.count; i++)
            rows.push(rowsOf.itemAt(i)?.badges ?? null);
        return Privacy.activeKinds.map(kind => {
            for (const row of rows) {
                const found = row ? row.badgeFor(kind) : null;
                if (found)
                    return found;
            }
            return null;
        });
    }

    function windowOf(name) {
        const wanted = String(name).toLowerCase().replace(/[^a-z0-9]/g, "");
        if (wanted.length < 3)
            return null;
        return Array.from(ToplevelManager.toplevels?.values ?? []).find(window => {
            const id = String(window?.appId ?? "").toLowerCase().replace(/[^a-z0-9.]/g, "");
            return id !== "" && (id.indexOf(wanted) !== -1 || id.length > 2 && wanted.indexOf(id.split(".").pop()) !== -1);
        }) ?? null;
    }
    function iconOf(name) {
        return name === "" ? "" : Quickshell.iconPath(AppSearch.guessIcon(name), true);
    }
    function sinceText(app) {
        DateTime.time;
        const minutes = app.since > 0 ? Math.floor((Date.now() - app.since) / 60000) : 0;
        return minutes < 1 ? "" : minutes < 60 ? Translation.tr("%1 min").arg(minutes)
            : Translation.tr("%1 h %2 min").arg(Math.floor(minutes / 60)).arg(minutes % 60);
    }
    function kindsText(kinds) {
        return kinds.map(kind => Privacy.labelFor(kind)).join(Translation.tr(" & "));
    }

    component Badges: Row {
        id: badgeRow
        property var kinds: []
        property real size: 28
        function badgeFor(kind) {
            for (let i = 0; i < repeater.count; i++)
                if (repeater.itemAt(i)?.modelData === kind)
                    return repeater.itemAt(i);
            return null;
        }
        spacing: 4
        Repeater {
            id: repeater
            model: badgeRow.kinds
            delegate: MaterialShapeWrappedMaterialSymbol {
                required property string modelData
                readonly property bool silent: modelData === "microphone" && root.micMuted
                shape: MaterialShape.Shape.Circle
                implicitSize: badgeRow.size
                iconSize: Math.round(badgeRow.size * 0.64)
                padding: 2
                text: silent ? "mic_off" : Privacy.iconFor(modelData)
                color: silent ? Appearance.colors.colSurfaceContainerHighest : Appearance.colors.colTertiary
                colSymbol: silent ? Appearance.colors.colOnSurfaceVariant : Appearance.colors.colOnTertiary
            }
        }
    }

    // ── One app ──────────────────────────────────────────────────────────────
    Item {
        visible: root.single
        x: root.margin
        y: root.margin
        width: root.inner
        height: 88
        DevicePortrait {
            id: portrait
            size: 88
            source: root.iconOf(root.app.name)
            symbol: Privacy.iconFor(root.app.kinds[0] ?? "")
            pictureScale: 0.56
            fill: Appearance.colors.colSecondaryContainer
            ink: Appearance.colors.colOnSecondaryContainer
        }
        Column {
            anchors.verticalCenter: parent.verticalCenter
            x: portrait.size + 18
            width: parent.width - x
            spacing: 2
            StyledText {
                width: parent.width
                // GeoClue names nobody: then the sensor is the news.
                text: root.app.name !== "" ? root.app.name : root.kindsText(root.app.kinds)
                textFormat: Text.PlainText
                elide: Text.ElideRight
                font.family: Appearance.font.family.title
                font.pixelSize: 28
                font.variableAxes: ({ "wght": 740, "wdth": 104, "ROND": 100 })
                color: Appearance.colors.colOnLayer0
            }
            Row {
                spacing: 8
                Badges {
                    id: badges
                    kinds: root.single ? root.app.kinds : []
                }
                CardTitle {
                    anchors.verticalCenter: parent.verticalCenter
                    readonly property string since: root.sinceText(root.app)
                    // The badges say which; with only one there is room to say it in words.
                    text: root.app.name === "" ? Translation.tr("Unknown app") : root.app.kinds.length === 1 ? root.kindsText(root.app.kinds) + (since !== "" ? " · " + since : "") : since
                    font.pixelSize: Appearance.font.pixelSize.normal
                }
            }
        }
    }

    // ── Several ──────────────────────────────────────────────────────────────
    Column {
        id: list
        visible: !root.single
        x: root.margin
        y: root.margin
        width: root.inner
        Repeater {
            id: rowsOf
            model: root.single ? [] : root.apps
            delegate: Item {
                id: row
                required property var modelData
                readonly property alias badges: rowBadges
                readonly property var appWindow: root.windowOf(row.modelData.name)
                readonly property string since: root.sinceText(row.modelData)
                width: list.width
                height: root.rowHeight
                DevicePortrait {
                    id: face
                    anchors.verticalCenter: parent.verticalCenter
                    size: 44
                    source: root.iconOf(row.modelData.name)
                    symbol: Privacy.iconFor(row.modelData.kinds[0])
                    pictureScale: 0.6
                    fill: Appearance.colors.colSecondaryContainer
                    ink: Appearance.colors.colOnSecondaryContainer
                }
                Column {
                    anchors.verticalCenter: parent.verticalCenter
                    x: face.size + 14
                    width: rowBadges.x - x - 10
                    spacing: -1
                    StyledText {
                        width: parent.width
                        text: row.modelData.name !== "" ? row.modelData.name : Translation.tr("Unknown app")
                        textFormat: Text.PlainText
                        elide: Text.ElideRight
                        font.family: Appearance.font.family.title
                        font.pixelSize: Appearance.font.pixelSize.large
                        font.variableAxes: ({ "wght": 700, "wdth": 104, "ROND": 100 })
                        color: Appearance.colors.colOnLayer0
                    }
                    StyledText {
                        width: parent.width
                        visible: row.since !== ""
                        text: row.since
                        font.pixelSize: Appearance.font.pixelSize.small
                        color: Appearance.colors.colSubtext
                    }
                }
                Badges {
                    id: rowBadges
                    x: parent.width - width
                    anchors.verticalCenter: parent.verticalCenter
                    kinds: row.modelData.kinds
                }
                TapHandler {
                    enabled: row.appWindow !== null
                    cursorShape: Qt.PointingHandCursor
                    onTapped: {
                        face.nudge();
                        row.appWindow.activate();
                    }
                }
            }
        }
    }

    // ── What to do about it ──────────────────────────────────────────────────
    NeuralGroup {
        visible: root.hasButtons
        x: root.margin
        y: root.buttonsY
        width: root.inner
        height: 52
        IconAction {
            visible: root.listens && root.single && root.appWindow !== null
            materialIcon: "open_in_new"
            hint: Translation.tr("Go to the app")
            onClicked: root.appWindow?.activate()
        }
        NeuralButton {
            id: main
            x: root.listens && root.single && root.appWindow !== null ? 60 : 0
            width: parent.width - x
            height: 52
            lightIndex: 1
            tone: root.listens && root.micMuted ? NeuralButton.Tone.Primary : NeuralButton.Tone.Tonal
            materialIcon: !root.listens ? "open_in_new" : root.micMuted ? "mic" : "mic_off"
            iconSize: 24
            mainText: !root.listens ? Translation.tr("Go to the app") : root.micMuted ? Translation.tr("Unmute microphone") : Translation.tr("Mute microphone")
            textWidth: 112
            textSize: Appearance.font.pixelSize.large
            onClicked: {
                if (root.listens)
                    Audio.toggleMicMute();
                else
                    root.appWindow?.activate();
            }
        }
    }
}
