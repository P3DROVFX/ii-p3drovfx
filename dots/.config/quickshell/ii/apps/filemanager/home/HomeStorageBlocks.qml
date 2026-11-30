pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Layouts
import qs.services
import qs.modules.common
import qs.modules.common.widgets
import ".."
import "../views"
import "../FileManagerFormat.js" as Fmt

/**
 * Phase 8C — Storage & System Insights bento blocks, matching Home.tsx exactly:
 *   8. Types    — 60-cell (4x15) waffle chart of the real storage breakdown by category.
 *   9. Activity — 7-day vertical pill bar chart of real modified-file counts this week.
 *  10. Continue — real recently opened documents/media with real playback progress.
 *  11. Cleanup  — real scannable targets + harmony switches + real clean action.
 *
 * All numbers come from FileManagerService.homeInsights (home_insights_helper.py).
 * Only the selected block is instantiated; the subtree is destroyed with HomeView.
 */
Item {
    id: root

    required property var store
    property int paneIndex: 0
    property string blockId: "types"
    property var insights: null

    function hueColor(hue: string): color {
        switch (hue) {
        case "violet": return FileManagerStyle.colViolet;
        case "tertiary": return FileManagerStyle.colTertiary;
        case "rose": return FileManagerStyle.colRose;
        case "amber": return FileManagerStyle.colAmber;
        case "blue": return FileManagerStyle.colBlue;
        case "primary": return FileManagerStyle.colPrimary;
        case "outline":
        default: return FileManagerStyle.colOutline;
        }
    }

    function sizeParts(bytes): var {
        const p = Fmt.fmtSize(bytes, 1).split(" ");
        return { number: p[0], unit: p[1] || "B" };
    }

    Loader {
        anchors.fill: parent
        sourceComponent: {
            if (root.blockId === "types") return compTypes;
            if (root.blockId === "activity") return compActivity;
            if (root.blockId === "continue") return compContinue;
            return compCleanup;
        }
    }

    // ── 8. Types — waffle chart ──────────────────────────────────────────
    Component {
        id: compTypes

        Rectangle {
            id: card
            radius: 28
            color: FileManagerStyle.colSurfaceContainer
            clip: true

            readonly property var rows: {
                const a = root.insights?.types ?? [];
                return Array.isArray(a) ? a : [];
            }
            readonly property real total: Number(root.insights?.typesTotal ?? 0)
            readonly property var parts: root.sizeParts(card.total)
            readonly property var seq: {
                const out = [];
                const t = card.total;
                const list = card.rows;
                for (let i = 0; i < list.length; i++) {
                    const n = t > 0 ? Math.max(1, Math.round((Number(list[i].bytes ?? 0) / t) * 60)) : 0;
                    for (let j = 0; j < n && out.length < 60; j++)
                        out.push(String(list[i].hue ?? "other"));
                }
                while (out.length < 60)
                    out.push("outline");
                return out.slice(0, 60);
            }

            // Prototype: flex h-full items-center gap-5 px-5, left shrink-0, right min-w-0 flex-1.
            // Left column is content-sized (never a fixed width), so S/M/L and narrow split
            // panes all keep the same proportions as Home.tsx:Types.

            Column {
                id: leftCol
                x: 20
                anchors.verticalCenter: parent.verticalCenter
                width: Math.max(cap.implicitWidth, dig.implicitWidth, unit.implicitWidth)
                spacing: 0

                StyledText {
                    id: cap
                    text: Translation.tr("By type")
                    font.pixelSize: 11
                    font.weight: Font.Bold
                    font.variableAxes: FileManagerStyle.axesCaption
                    color: FileManagerStyle.colOnSurfaceVariant
                }

                Item { width: 1; height: 4 } // mt-1

                StyledText {
                    id: dig
                    text: card.parts.number
                    font.family: FileManagerStyle.fontDigits
                    font.pixelSize: 46
                    font.weight: Font.Bold
                    font.variableAxes: FileManagerStyle.axesDigits
                    color: FileManagerStyle.colOnSurface
                }

                StyledText {
                    id: unit
                    text: Translation.tr("%1 in use").arg(card.parts.unit)
                    font.pixelSize: 12
                    font.weight: Font.DemiBold
                    color: FileManagerStyle.colSubtext
                }
            }

            Item {
                id: rightArea
                anchors.left: leftCol.right
                anchors.leftMargin: 20
                anchors.right: parent.right
                anchors.rightMargin: 20
                anchors.top: parent.top
                anchors.bottom: parent.bottom

                // grid-flow-col grid-rows-4 gap-[3px] + aspect-square cells:
                // the cell size follows the available WIDTH (15 columns), exactly
                // like the web prototype. The height only clamps oversized L cards.
                readonly property real cellSide: Math.max(1, Math.min(
                    (width - 14 * 3) / 15,
                    (card.height - legend.implicitHeight - 8 - 9) / 4
                ))

                Column {
                    id: rightStack
                    anchors.horizontalCenter: parent.horizontalCenter
                    anchors.verticalCenter: parent.verticalCenter
                    width: parent.width
                    spacing: 8 // mt-2

                    Grid {
                        id: waffle
                        width: rightArea.width
                        rows: 4
                        columns: 15
                        rowSpacing: 3
                        columnSpacing: 3

                        Repeater {
                            model: card.seq

                            delegate: Rectangle {
                                id: cell
                                required property string modelData
                                required property int index
                                width: rightArea.cellSide
                                height: rightArea.cellSide
                                radius: Math.min(4, width / 4)
                                color: root.hueColor(cell.modelData)
                                opacity: FileManagerStyle.reducedMotion ? 1.0 : 0.0

                                SequentialAnimation {
                                    id: fadeIn
                                    PauseAnimation { duration: cell.index * 8 }
                                    NumberAnimation {
                                        target: cell
                                        property: "opacity"
                                        from: 0
                                        to: 1
                                        duration: 400
                                        easing.type: Easing.OutQuad
                                    }
                                }
                                Component.onCompleted: {
                                    if (!FileManagerStyle.reducedMotion)
                                        fadeIn.start();
                                }
                            }
                        }
                    }

                    // flex-wrap gap-x-3 gap-y-0.5: wraps to 2-3 lines in S.
                    Flow {
                        id: legend
                        width: rightArea.width
                        flow: Flow.LeftToRight
                        spacing: 2 // gap-y-0.5

                        Repeater {
                            model: card.rows.slice(0, 5) // prototype: cats.slice(0, 5), declaration order
                            delegate: Item {
                                id: legendItem
                                required property var modelData
                                width: legendRow.implicitWidth + 10 // total gap-x = 12
                                height: 14

                                Row {
                                    id: legendRow
                                    spacing: 4

                                    Rectangle {
                                        anchors.verticalCenter: parent.verticalCenter
                                        width: 8
                                        height: 8
                                        radius: 3
                                        color: root.hueColor(String(legendItem.modelData.hue ?? "outline"))
                                    }
                                    StyledText {
                                        anchors.verticalCenter: parent.verticalCenter
                                        text: String(legendItem.modelData.label ?? "")
                                        font.pixelSize: 11
                                        font.weight: Font.DemiBold
                                        color: FileManagerStyle.colOnSurfaceVariant
                                    }
                                }
                            }
                        }
                    }
                }
            }

            // Honest empty state while the bounded scan has not produced data.
            StyledText {
                visible: card.total <= 0
                anchors.centerIn: parent
                text: Translation.tr("No storage data yet")
                font.pixelSize: 13
                color: FileManagerStyle.colSubtext
            }
        }
    }

    // ── 9. Activity — weekly bars ────────────────────────────────────────
    Component {
        id: compActivity

        Rectangle {
            id: card
            radius: 28
            color: FileManagerStyle.colSurfaceContainer
            clip: true

            readonly property var vals: {
                const a = root.insights?.activity ?? [];
                return Array.isArray(a) && a.length === 7 ? a : [0, 0, 0, 0, 0, 0, 0];
            }
            readonly property int today: Number(root.insights?.todayIndex ?? 0)
            readonly property int total: Number(root.insights?.activityTotal ?? 0)
            readonly property int maxVal: Math.max(1, Math.max(
                Number(card.vals[0] ?? 0), Number(card.vals[1] ?? 0), Number(card.vals[2] ?? 0),
                Number(card.vals[3] ?? 0), Number(card.vals[4] ?? 0), Number(card.vals[5] ?? 0),
                Number(card.vals[6] ?? 0)
            ))

            ColumnLayout {
                anchors.fill: parent
                anchors.margins: 20
                spacing: 0

                StyledText {
                    text: Translation.tr("This week")
                    font.pixelSize: 11
                    font.weight: Font.Bold
                    font.variableAxes: FileManagerStyle.axesCaption
                    color: FileManagerStyle.colOnSurfaceVariant
                }

                Row {
                    Layout.topMargin: 2
                    spacing: 6

                    StyledText {
                        anchors.bottom: parent.bottom
                        anchors.bottomMargin: -3
                        text: "+" + card.total
                        font.family: FileManagerStyle.fontDigits
                        font.pixelSize: 52
                        font.weight: Font.Bold
                        font.variableAxes: FileManagerStyle.axesDigits
                        color: FileManagerStyle.colPrimary
                    }
                    StyledText {
                        anchors.bottom: parent.bottom
                        anchors.bottomMargin: 8
                        text: Translation.tr("files")
                        font.pixelSize: 13
                        font.weight: Font.DemiBold
                        color: FileManagerStyle.colOnSurfaceVariant
                    }
                }

                Item {
                    id: barsArea
                    Layout.fillWidth: true
                    Layout.fillHeight: true
                    Layout.topMargin: 10

                    Row {
                        anchors.fill: parent
                        spacing: 6

                        Repeater {
                            model: 7

                            delegate: Item {
                                id: dayCol
                                required property int index
                                readonly property int v: Number(card.vals[dayCol.index] ?? 0)
                                width: (barsArea.width - 36) / 7
                                height: barsArea.height

                                Rectangle {
                                    id: bar
                                    anchors.horizontalCenter: parent.horizontalCenter
                                    anchors.bottom: dayLabel.top
                                    anchors.bottomMargin: 6
                                    width: dayCol.width
                                    height: Math.max(8, (dayCol.v / card.maxVal) * 100)
                                    radius: height / 2
                                    transformOrigin: Item.Bottom
                                    scale: FileManagerStyle.reducedMotion ? 1.0 : 0.0
                                    color: dayCol.index === card.today
                                        ? FileManagerStyle.colPrimary
                                        : (dayCol.index < card.today
                                            ? FileManagerStyle.colSecondaryContainer
                                            : Qt.alpha(FileManagerStyle.colOnSurface, 0.06))

                                    SequentialAnimation {
                                        id: growIn
                                        PauseAnimation { duration: dayCol.index * 50 }
                                        NumberAnimation {
                                            target: bar
                                            property: "scale"
                                            from: 0
                                            to: 1
                                            duration: 700
                                            easing.type: Easing.OutQuad
                                        }
                                    }
                                    Component.onCompleted: {
                                        if (!FileManagerStyle.reducedMotion)
                                            growIn.start();
                                    }
                                }

                                StyledText {
                                    id: dayLabel
                                    anchors.horizontalCenter: parent.horizontalCenter
                                    anchors.bottom: parent.bottom
                                    text: ["M", "T", "W", "T", "F", "S", "S"][dayCol.index]
                                    font.pixelSize: 11
                                    font.weight: Font.Bold
                                    color: dayCol.index === card.today ? FileManagerStyle.colPrimary : FileManagerStyle.colSubtext
                                }
                            }
                        }
                    }
                }
            }

            StyledText {
                visible: root.insights === null
                anchors.centerIn: parent
                text: Translation.tr("No activity data yet")
                font.pixelSize: 13
                color: FileManagerStyle.colSubtext
            }
        }
    }

    // ── 10. Continue — recent documents/media ───────────────────────────
    Component {
        id: compContinue

        Rectangle {
            id: card
            radius: 28
            color: FileManagerStyle.colSurfaceContainer
            clip: true

            readonly property var rows: {
                const a = root.insights ? (root.insights["continue"] ?? []) : [];
                return Array.isArray(a) ? a.slice(0, 4) : [];
            }

            ColumnLayout {
                anchors.fill: parent
                anchors.margins: 20
                spacing: 12

                StyledText {
                    text: Translation.tr("Pick up where you left off")
                    Layout.fillWidth: true
                    elide: Text.ElideRight
                    font.pixelSize: 15
                    font.weight: Font.Bold
                    font.variableAxes: FileManagerStyle.axesRound
                    color: FileManagerStyle.colOnSurface
                }

                Repeater {
                    model: card.rows

                    delegate: RippleButton {
                        id: row
                        required property var modelData
                        Layout.fillWidth: true
                        implicitHeight: 42
                        buttonRadius: 14
                        padding: 0
                        colBackground: "transparent"
                        colBackgroundHover: Qt.alpha(FileManagerStyle.colOnSurface, 0.06)
                        onClicked: FileManagerService.openWithDefault(String(row.modelData.path ?? ""))

                        contentItem: Item {
                            anchors.fill: parent

                            RowLayout {
                                anchors.fill: parent
                                spacing: 12

                                Item {
                                    Layout.preferredWidth: 40
                                    Layout.preferredHeight: 40

                                    FileThumb {
                                        anchors.fill: parent
                                        item: row.modelData
                                        thumbBucket: 128
                                        radius: row.hovered ? 20 : 12
                                        Behavior on radius {
                                            enabled: !FileManagerStyle.reducedMotion
                                            NumberAnimation {
                                                duration: 300
                                                easing.type: Easing.BezierSpline
                                                easing.bezierCurve: FileManagerStyle.motionDefault.bezierCurve
                                            }
                                        }
                                    }
                                }

                                ColumnLayout {
                                    Layout.fillWidth: true
                                    spacing: 3

                                    StyledText {
                                        Layout.fillWidth: true
                                        elide: Text.ElideRight
                                        text: String(row.modelData.name ?? "")
                                        font.pixelSize: 13
                                        font.weight: Font.DemiBold
                                        color: FileManagerStyle.colOnSurface
                                    }

                                    Item {
                                        Layout.fillWidth: true
                                        Layout.preferredHeight: 6

                                        Rectangle {
                                            anchors.fill: parent
                                            radius: 3
                                            color: Qt.alpha(FileManagerStyle.colOnSurface, 0.10)
                                        }
                                        Rectangle {
                                            anchors.left: parent.left
                                            anchors.top: parent.top
                                            anchors.bottom: parent.bottom
                                            width: Number(row.modelData.progress ?? -1) >= 0
                                                ? Math.max(0, Math.min(1, Number(row.modelData.progress))) * parent.width
                                                : 0
                                            radius: 3
                                            color: FileManagerStyle.colPrimary
                                            Behavior on width {
                                                enabled: !FileManagerStyle.reducedMotion
                                                NumberAnimation { duration: 300 }
                                            }
                                        }
                                    }

                                    StyledText {
                                        Layout.fillWidth: true
                                        elide: Text.ElideRight
                                        text: String(row.modelData.label ?? "").length > 0
                                            ? String(row.modelData.label)
                                            : Fmt.fmtAgo(Number(row.modelData.mtime ?? 0))
                                        font.pixelSize: 11
                                        font.variableAxes: FileManagerStyle.axesCondensed
                                        color: FileManagerStyle.colSubtext
                                    }
                                }
                            }
                        }
                    }
                }

                StyledText {
                    visible: card.rows.length === 0
                    Layout.fillWidth: true
                    Layout.fillHeight: true
                    horizontalAlignment: Text.AlignHCenter
                    verticalAlignment: Text.AlignVCenter
                    text: Translation.tr("No recently opened files")
                    font.pixelSize: 13
                    color: FileManagerStyle.colSubtext
                }
            }
        }
    }

    // ── 11. Cleanup — real targets + real action ─────────────────────────
    Component {
        id: compCleanup

        Rectangle {
            id: card
            radius: 28
            color: FileManagerStyle.colSecondaryContainer
            clip: true

            property bool dupOn: true
            property bool cacheOn: true
            property bool trashOn: false
            property bool busy: false
            property bool confirming: false

            readonly property var opts: [
                { key: "duplicates", label: Translation.tr("Duplicates"), bytes: Number(root.insights?.duplicatesBytes ?? 0) },
                { key: "cache", label: Translation.tr("App cache"), bytes: Number(root.insights?.cacheBytes ?? 0) },
                { key: "trash", label: Translation.tr("Trash"), bytes: Number(root.insights?.trashBytes ?? 0) }
            ]
            readonly property real totalBytes:
                (card.dupOn ? Number(opts[0].bytes) : 0) +
                (card.cacheOn ? Number(opts[1].bytes) : 0) +
                (card.trashOn ? Number(opts[2].bytes) : 0)
            readonly property var parts: root.sizeParts(card.totalBytes)

            function doClean(): void {
                const targets = [];
                if (card.dupOn && Number(opts[0].bytes) > 0) targets.push("duplicates");
                if (card.cacheOn && Number(opts[1].bytes) > 0) targets.push("cache");
                if (card.trashOn && Number(opts[2].bytes) > 0) targets.push("trash");
                if (targets.length === 0)
                    return;
                card.busy = true;
                FileManagerService.cleanHomeInsights(targets, res => {
                    card.busy = false;
                    if (res && res.ok) {
                        store.showToast(
                            Translation.tr("Freed %1").arg(Fmt.fmtSize(Number(res.freed ?? 0), 1)),
                            "cleaning_services", "", null
                        );
                        FileManagerService.directoryMutated("trash");
                        FileManagerService.loadHomeInsights(null, true);
                    } else {
                        store.showToast(
                            String(res?.error ?? Translation.tr("Cleanup failed")),
                            "error", "", null
                        );
                    }
                });
            }

            Timer {
                id: confirmTimer
                interval: 4000
                repeat: false
                onTriggered: card.confirming = false
            }

            ColumnLayout {
                anchors.fill: parent
                anchors.margins: 20
                spacing: 4

                StyledText {
                    text: Translation.tr("Free up space")
                    font.pixelSize: 11
                    font.weight: Font.Bold
                    font.variableAxes: FileManagerStyle.axesCaption
                    color: Qt.alpha(FileManagerStyle.colOnSecondaryContainer, 0.75)
                }

                Row {
                    Layout.topMargin: 2
                    spacing: 5

                    StyledText {
                        anchors.bottom: parent.bottom
                        anchors.bottomMargin: -2
                        text: card.parts.number
                        font.family: FileManagerStyle.fontDigits
                        font.pixelSize: 48
                        font.weight: Font.Bold
                        font.variableAxes: FileManagerStyle.axesDigits
                        color: FileManagerStyle.colOnSecondaryContainer
                    }
                    StyledText {
                        anchors.bottom: parent.bottom
                        anchors.bottomMargin: 6
                        text: card.parts.unit
                        font.pixelSize: 15
                        font.weight: Font.Bold
                        font.variableAxes: FileManagerStyle.axesWide
                        color: FileManagerStyle.colOnSecondaryContainer
                    }
                }

                Column {
                    Layout.fillWidth: true
                    Layout.fillHeight: true
                    Layout.topMargin: 4
                    spacing: 6

                    Repeater {
                        model: card.opts

                        delegate: Item {
                            id: optRow
                            required property var modelData
                            required property int index
                            width: parent.width
                            height: 27

                            readonly property bool isOn:
                                (index === 0 && card.dupOn) || (index === 1 && card.cacheOn) || (index === 2 && card.trashOn)

                            StyledText {
                                anchors.left: parent.left
                                anchors.verticalCenter: parent.verticalCenter
                                width: Math.min(implicitWidth, parent.width - 120)
                                elide: Text.ElideRight
                                text: String(optRow.modelData.label ?? "")
                                font.pixelSize: 13
                                font.weight: Font.DemiBold
                                color: FileManagerStyle.colOnSecondaryContainer
                            }
                            StyledText {
                                anchors.right: sw.left
                                anchors.rightMargin: 10
                                anchors.verticalCenter: parent.verticalCenter
                                text: Fmt.fmtSize(Number(optRow.modelData.bytes ?? 0), 1)
                                font.pixelSize: 12
                                font.variableAxes: FileManagerStyle.axesCondensed
                                opacity: 0.75
                                color: FileManagerStyle.colOnSecondaryContainer
                            }

                            StyledSwitch {
                                id: sw
                                anchors.right: parent.right
                                anchors.verticalCenter: parent.verticalCenter
                                sizeScale: 0.85
                                checked: optRow.isOn
                                activeColor: FileManagerStyle.colOnSecondaryContainer
                                activeThumbColor: FileManagerStyle.colSecondaryContainer
                                inactiveColor: FileManagerStyle.colSurfaceHighest
                                inactiveThumbColor: FileManagerStyle.colOutline
                                onToggled: checked => {
                                    if (index === 0) card.dupOn = checked;
                                    else if (index === 1) card.cacheOn = checked;
                                    else card.trashOn = checked;
                                    card.confirming = false;
                                }
                            }
                        }
                    }
                }

                RippleButton {
                    id: cleanBtn
                    Layout.fillWidth: true
                    implicitHeight: 40
                    buttonRadius: 20
                    padding: 0
                    enabled: card.totalBytes > 0 && !card.busy
                    colBackground: FileManagerStyle.colOnSecondaryContainer
                    colBackgroundHover: Qt.alpha(FileManagerStyle.colOnSecondaryContainer, 0.86)
                    onClicked: {
                        if (!card.confirming) {
                            card.confirming = true;
                            confirmTimer.restart();
                        } else {
                            card.confirming = false;
                            confirmTimer.stop();
                            card.doClean();
                        }
                    }

                    contentItem: Item {
                        anchors.fill: parent
                        StyledText {
                            anchors.centerIn: parent
                            text: card.busy
                                ? Translation.tr("Cleaning…")
                                : (card.confirming ? Translation.tr("Confirm cleanup") : Translation.tr("Clean now"))
                            font.pixelSize: 14
                            font.weight: Font.Bold
                            color: FileManagerStyle.colSecondaryContainer
                        }
                    }
                }
            }
        }
    }
}
