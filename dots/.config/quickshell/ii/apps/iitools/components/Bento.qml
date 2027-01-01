import QtQuick
import Quickshell
import qs.modules.common.widgets
import qs.services
import qs.iitools
import qs.monitor
import qs.monitor.components

/**
 * Home's cards on a grid that fills its gaps: each one takes columns and rows, the next free place
 * is its own. While editing, cards are dragged (or moved with the arrow keys), resized and removed.
 */
Item {
    id: root
    property int columns: 6
    property real cell: 88
    readonly property bool editing: ToolsStore.editing
    readonly property bool narrow: root.columns === 2
    readonly property real gap: 12
    readonly property real columnWidth: (root.width - root.gap * (root.columns - 1)) / root.columns

    /// Heights cards asked for (a phone-wide window lets the notifications run).
    property var wanted: ({})
    function want(id: string, height: real): void {
        if (root.wanted[id] !== height)
            root.wanted = Object.assign({}, root.wanted, { [id]: height });
    }

    // Cards that have nothing to show step aside, except while editing.
    readonly property var shown: ToolsStore.cards.filter(c => root.editing || c.id !== "media" || ToolsPlayer.player !== null)
    readonly property var spans: {
        const last = root.shown.length - 1;
        return root.shown.map((card, i) => {
            const [cols, rows] = ToolsStore.cardKinds[card.id].sizes[card.size] ?? ToolsStore.cardKinds[card.id].sizes[0];
            let c = Math.min(cols, root.columns), r = rows;
            if (root.narrow && !root.editing) {
                r = card.id === "use" ? 4 : card.id === "apps" ? 3
                    : card.id === "now" && root.wanted.now ? Math.max(2, Math.ceil((root.wanted.now + root.gap) / (root.cell + root.gap))) : rows;
            } else if (root.columns === 4 && !root.editing && i === last && card.id === "clip") {
                c = 4; // alone on its row: one strip instead of a hole beside it
                r = 1;
            }
            return { id: card.id, size: card.size, cols: c, rows: r };
        });
    }
    readonly property var places: {
        const taken = [], places = {};
        const free = (x, y, c, r) => {
            for (let j = y; j < y + r; j++)
                for (let i = x; i < x + c; i++)
                    if (taken[j]?.[i])
                        return false;
            return true;
        };
        const put = (id, c, r) => {
            for (let y = 0; ; y++)
                for (let x = 0; x + c <= root.columns; x++)
                    if (free(x, y, c, r)) {
                        for (let j = y; j < y + r; j++) {
                            taken[j] = taken[j] ?? [];
                            for (let i = x; i < x + c; i++)
                                taken[j][i] = true;
                        }
                        places[id] = { x: x, y: y, cols: c, rows: r };
                        return;
                    }
        };
        for (const s of root.spans)
            put(s.id, s.cols, s.rows);
        if (root.editing && ToolsStore.hiddenCards.length > 0)
            put("+", 2, 1);
        places.rows = taken.length;
        return places;
    }
    implicitHeight: root.places.rows > 0 ? root.places.rows * (root.cell + root.gap) - root.gap : 0

    function leftOf(place: var): real {
        return (place?.x ?? 0) * (root.columnWidth + root.gap);
    }
    function topOf(place: var): real {
        return (place?.y ?? 0) * (root.cell + root.gap);
    }
    function wideOf(place: var): real {
        return (place?.cols ?? 2) * (root.columnWidth + root.gap) - root.gap;
    }
    function highOf(place: var): real {
        return (place?.rows ?? 2) * (root.cell + root.gap) - root.gap;
    }
    /// The card under a point, for a drag to trade places with.
    function at(x: real, y: real, but: string): string {
        for (const s of root.shown) {
            const p = root.places[s.id];
            if (s.id !== but && p && x >= root.leftOf(p) && x <= root.leftOf(p) + root.wideOf(p) && y >= root.topOf(p) && y <= root.topOf(p) + root.highOf(p))
                return s.id;
        }
        return "";
    }

    component Glide: NumberAnimation {
        duration: MonitorStyle.spatial
        easing.type: Easing.OutCubic
    }

    Repeater {
        model: ScriptModel { values: root.shown.map(c => c.id) }
        Rectangle {
            id: card
            required property string modelData
            readonly property string cardId: card.modelData
            readonly property var place: root.places[card.cardId]
            readonly property string title: ToolsStore.cardKinds[card.cardId]?.title ?? ""
            readonly property bool held: grab.active
            property bool ready: false
            x: card.held ? x : root.leftOf(card.place)
            y: card.held ? y : root.topOf(card.place)
            z: card.held ? 9 : 0
            width: root.wideOf(card.place)
            height: root.highOf(card.place)
            radius: MonitorStyle.radiusCard
            color: card.cardId === "use" ? "transparent" : card.cardId === "media" ? MonitorStyle.sc : MonitorStyle.l1
            clip: card.cardId !== "use"
            scale: card.held ? 1.02 : card.ready ? 1 : 0.96
            opacity: card.ready ? 1 : 0
            Behavior on x { enabled: card.ready && !card.held && !MonitorStyle.still; Glide {} }
            Behavior on y { enabled: card.ready && !card.held && !MonitorStyle.still; Glide {} }
            Behavior on width { enabled: card.ready && !MonitorStyle.still; Glide {} }
            Behavior on height { enabled: card.ready && !MonitorStyle.still; Glide {} }
            Behavior on scale { enabled: !MonitorStyle.still; Glide {} }
            Behavior on opacity { enabled: !MonitorStyle.still; NumberAnimation { duration: MonitorStyle.spatial; easing.type: Easing.OutCubic } }
            Component.onCompleted: Qt.callLater(() => card.ready = true)

            Loader {
                id: content
                anchors.fill: parent
                enabled: !root.editing
                readonly property int columns: card.place?.cols ?? 2
                readonly property int rows: card.place?.rows ?? 2
                asynchronous: true
                source: Qt.resolvedUrl(`../cards/${card.cardId[0].toUpperCase()}${card.cardId.slice(1)}Card.qml`)
                Binding { target: content.item; when: content.item !== null; property: "columns"; value: content.columns }
                Binding { target: content.item; when: content.item !== null; property: "rows"; value: content.rows }
                Binding { target: content.item; when: content.item !== null && card.cardId === "now"; property: "open"; value: root.narrow && !root.editing }
            }
            Connections {
                target: card.cardId === "now" ? content.item : null
                function onFullHeightChanged() {
                    root.want("now", content.item.fullHeight);
                }
            }

            Loader {
                anchors.fill: parent
                active: root.editing
                sourceComponent: Rectangle {
                    radius: card.radius
                    color: MonitorStyle.alpha(MonitorStyle.bg, 0.66)
                    border.width: over.hovered ? 3 : 2
                    border.color: over.hovered || card.held ? MonitorStyle.p : MonitorStyle.m3.m3outlineVariant
                    HoverHandler { id: over; cursorShape: card.held ? Qt.ClosedHandCursor : Qt.OpenHandCursor }
                    RoundButton {
                        x: 10
                        y: 10
                        size: 36
                        icon: "resize"
                        base: MonitorStyle.hi
                        ink: MonitorStyle.tx
                        visible: (ToolsStore.cardKinds[card.cardId]?.sizes.length ?? 1) > 1
                        text: Translation.tr("Change the size of %1").arg(card.title)
                        onClicked: ToolsStore.resizeCard(card.cardId)
                    }
                    RoundButton {
                        anchors.right: parent.right
                        anchors.rightMargin: 10
                        y: 10
                        size: 36
                        icon: "close"
                        base: MonitorStyle.hi
                        ink: MonitorStyle.tx
                        text: Translation.tr("Take %1 off Home").arg(card.title)
                        onClicked: ToolsStore.removeCard(card.cardId)
                    }
                    DynCard {
                        id: grip
                        x: 10
                        anchors.bottom: parent.bottom
                        anchors.bottomMargin: 10
                        width: Math.min(name.implicitWidth + 44, parent.width - 20)
                        height: 38
                        radii: 19
                        base: card.held ? MonitorStyle.p : MonitorStyle.hi
                        activeFocusOnTab: true
                        label: Translation.tr("Move %1. Use the arrow keys").arg(card.title)
                        function step(by: int): void {
                            ToolsStore.moveCard(card.cardId, ToolsStore.cards.findIndex(c => c.id === card.cardId) + by);
                        }
                        Keys.onLeftPressed: grip.step(-1)
                        Keys.onUpPressed: grip.step(-1)
                        Keys.onRightPressed: grip.step(1)
                        Keys.onDownPressed: grip.step(1)
                        MaterialSymbol {
                            x: 8
                            anchors.verticalCenter: parent.verticalCenter
                            text: "drag_indicator"
                            iconSize: 20
                            color: name.color
                        }
                        MText {
                            id: name
                            x: 32
                            width: parent.width - 44
                            anchors.verticalCenter: parent.verticalCenter
                            text: card.title
                            size: 14
                            axes: MonitorStyle.axesStrong
                            color: card.held ? MonitorStyle.onp : MonitorStyle.tx
                        }
                    }
                }
            }
            DragHandler {
                id: grab
                enabled: root.editing
                cursorShape: Qt.ClosedHandCursor
                onCentroidChanged: {
                    if (!grab.active || pause.running)
                        return;
                    const spot = card.mapToItem(root, grab.centroid.position.x, grab.centroid.position.y);
                    const other = root.at(spot.x, spot.y, card.cardId);
                    if (other) {
                        ToolsStore.moveCard(card.cardId, ToolsStore.cards.findIndex(c => c.id === other));
                        pause.restart();
                    }
                }
            }
            Timer { id: pause; interval: 260 } // cards settle before they trade places again
        }
    }
    DynCard {
        visible: root.editing && root.places["+"] !== undefined
        x: root.leftOf(root.places["+"])
        y: root.topOf(root.places["+"])
        width: root.wideOf(root.places["+"])
        height: root.highOf(root.places["+"])
        clickable: true
        base: "transparent"
        color: hovered ? MonitorStyle.l1 : "transparent"
        label: Translation.tr("Add cards")
        onClicked: ToolsStore.sheet = "cards"
        DashedBorder {
            anchors.fill: parent
            color: MonitorStyle.m3.m3outlineVariant
            borderWidth: 2
            radius: MonitorStyle.radiusCard
        }
        Row {
            anchors.centerIn: parent
            spacing: 8
            MaterialSymbol { anchors.verticalCenter: parent.verticalCenter; text: "add"; iconSize: 22; color: MonitorStyle.tx }
            MText { anchors.verticalCenter: parent.verticalCenter; text: Translation.tr("Add cards"); axes: MonitorStyle.axesStrong }
        }
    }
}
