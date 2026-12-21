pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Layouts
import qs.services
import qs.modules.common
import qs.modules.common.widgets
import ".."

/**
 * Phase 8E — GitHub contribution heatmap, mapped 1:1 to Home.tsx:Contributions.
 *
 * Real data from contrib_helper.py (gh api graphql contribution calendar cached
 * 30 min, local git log fallback). The 53-week grid, step/cell sizing, month
 * labels, Mon/Wed/Fri labels, today's square, hover tooltip, streak pills and
 * Less→More legend all follow the prototype and trim to the available width.
 */
Rectangle {
    id: card
    radius: 28
    color: FileManagerStyle.colSurfaceContainer
    clip: true

    required property var store
    property int paneIndex: 0
    property var contribData: null

    readonly property var days: {
        const a = card.contribData?.days ?? [];
        if (Array.isArray(a) && a.length === 371)
            return a;
        const empty = [];
        for (let i = 0; i < 371; i++)
            empty.push(0);
        return empty;
    }
    readonly property bool available: !!(card.contribData && card.contribData.ok)
    readonly property string login: String(card.contribData?.login ?? "")
    readonly property int total: Number(card.contribData?.total ?? 0)
    readonly property int maxCount: Number(card.contribData?.maxCount ?? 0)
    readonly property int currentStreak: Number(card.contribData?.currentStreak ?? 0)
    readonly property int longestStreak: Number(card.contribData?.longestStreak ?? 0)
    readonly property int repoCount: (card.store?.trackedRepos ?? []).length

    // ── prototype geometry: LABEL_W=30, STEP=clamp(12..19, (w-30)/53) ────
    readonly property real labelW: 30
    readonly property int step: Math.max(12, Math.min(19, Math.floor((heatArea.width - card.labelW) / 53)))
    readonly property int cell: card.step - (card.step > 15 ? 4 : 3)
    readonly property int weeks: Math.max(10, Math.min(53, Math.floor((heatArea.width - card.labelW) / card.step)))
    readonly property int dow: new Date().getDay()
    readonly property int shown: (card.weeks - 1) * 7 + card.dow + 1
    readonly property var slice: {
        const out = [];
        const start = Math.max(0, card.days.length - card.shown);
        for (let i = start; i < card.days.length; i++)
            out.push(card.days[i]);
        return out;
    }

    property int hoverCol: -1
    property int hoverRow: -1

    function dayAt(col: int, row: int): var {
        const i = col * 7 + row;
        if (i >= card.slice.length)
            return null;
        const ms = Date.now() - (card.slice.length - 1 - i) * 86400000;
        return { count: Number(card.slice[i] ?? 0), date: new Date(ms) };
    }

    readonly property var monthLabels: {
        const out = [];
        const months = ["Jan", "Feb", "Mar", "Apr", "May", "Jun", "Jul", "Aug", "Sep", "Oct", "Nov", "Dec"];
        for (let c = 0; c < card.weeks; c++) {
            const d = card.dayAt(c, 0);
            if (!d)
                continue;
            const m = d.date.getMonth();
            const prev = c > 0 ? (card.dayAt(c - 1, 0)?.date.getMonth() ?? -1) : -1;
            if (m !== prev && c < card.weeks - 2) {
                if (out.length && out[out.length - 1].col > c - 3)
                    out.pop();
                out.push({ col: c, label: months[m] });
            }
        }
        return out;
    }

    function prettyDate(d: var): string {
        const daysNames = ["Sun", "Mon", "Tue", "Wed", "Thu", "Fri", "Sat"];
        const months = ["Jan", "Feb", "Mar", "Apr", "May", "Jun", "Jul", "Aug", "Sep", "Oct", "Nov", "Dec"];
        return `${daysNames[d.getDay()]}, ${months[d.getMonth()]} ${d.getDate()}`;
    }

    function goRepos(): void {
        card.store.navigate("repos", card.paneIndex);
    }

    // ── Header ───────────────────────────────────────────────────────────
    RowLayout {
        anchors.left: parent.left
        anchors.right: parent.right
        anchors.top: parent.top
        anchors.margins: 20
        spacing: 12

        RippleButton {
            Layout.fillWidth: true
            Layout.minimumWidth: 0
            Layout.alignment: Qt.AlignTop
            implicitHeight: 64
            buttonRadius: 16
            padding: 0
            colBackground: "transparent"
            colBackgroundHover: "transparent"
            visualScale: hovered ? 1.02 : 1.0
            Behavior on visualScale {
                enabled: !FileManagerStyle.reducedMotion
                NumberAnimation { duration: 150 }
            }
            onClicked: card.goRepos()

            contentItem: Item {
                anchors.fill: parent

                ColumnLayout {
                    anchors.left: parent.left
                    anchors.right: parent.right
                    anchors.verticalCenter: parent.verticalCenter
                    spacing: 4

                    Row {
                        spacing: 6
                        MaterialSymbol {
                            anchors.verticalCenter: parent.verticalCenter
                            text: "commit"
                            iconSize: 16
                            color: FileManagerStyle.colOnSurfaceVariant
                        }
                        StyledText {
                            anchors.verticalCenter: parent.verticalCenter
                            text: card.login.length > 0
                                ? `github.com/${card.login}`
                                : Translation.tr("GitHub")
                            elide: Text.ElideRight
                            font.pixelSize: 12
                            font.weight: Font.Bold
                            color: FileManagerStyle.colOnSurfaceVariant
                        }
                    }

                    Row {
                        spacing: 8

                        StyledText {
                            anchors.bottom: parent.bottom
                            anchors.bottomMargin: 2
                            text: card.total.toLocaleString()
                            font.family: FileManagerStyle.fontDigits
                            font.pixelSize: 38
                            font.weight: Font.Bold
                            font.variableAxes: FileManagerStyle.axesDigits
                            color: FileManagerStyle.colOnSurface
                        }
                        StyledText {
                            anchors.bottom: parent.bottom
                            anchors.bottomMargin: 6
                            text: Translation.tr("contributions in the last year")
                            font.pixelSize: 14
                            font.weight: Font.DemiBold
                            font.variableAxes: FileManagerStyle.axesRound
                            color: FileManagerStyle.colOnSurface
                        }
                    }
                }
            }
        }

        // Stat pills: prototype hides them below its @xl container (576px).
        Row {
            visible: card.width >= 576
            spacing: 6

            Repeater {
                model: [
                    { label: Translation.tr("Current streak"), value: `${card.currentStreak} d` },
                    { label: Translation.tr("Longest streak"), value: `${card.longestStreak} d` },
                    { label: Translation.tr("Repositories"), value: String(card.repoCount) }
                ]

                delegate: Rectangle {
                    id: pill
                    required property var modelData
                    required property int index
                    width: 92
                    height: 52
                    color: FileManagerStyle.colSurfaceHigh
                    // Prototype: outer corners 16px, inner joins 5px.
                    topLeftRadius: index === 0 ? 16 : 5
                    topRightRadius: index === 2 ? 16 : 5
                    bottomRightRadius: index === 2 ? 16 : 5
                    bottomLeftRadius: index === 0 ? 16 : 5

                    ColumnLayout {
                        anchors.centerIn: parent
                        spacing: 1

                        StyledText {
                            text: String(pill.modelData.label)
                            font.pixelSize: 10
                            font.weight: Font.Bold
                            color: FileManagerStyle.colSubtext
                        }
                        StyledText {
                            text: String(pill.modelData.value)
                            font.family: FileManagerStyle.fontDigits
                            font.pixelSize: 22
                            font.weight: Font.Bold
                            font.variableAxes: FileManagerStyle.axesDigits
                            color: FileManagerStyle.colOnSurface
                        }
                    }
                }
            }
        }
    }

    // ── Heatmap area (margin-top:auto in the prototype) ──────────────────
    Item {
        id: heatArea
        anchors.left: parent.left
        anchors.right: parent.right
        anchors.top: parent.top
        anchors.bottom: parent.bottom
        anchors.margins: 20
        anchors.topMargin: 96 // directly under the header, not pinned to the card bottom

        // Month labels row (h-4, margin-left LABEL_W)
        Item {
            anchors.left: parent.left
            anchors.right: parent.right
            anchors.top: parent.top
            anchors.leftMargin: card.labelW
            height: 16

            Repeater {
                model: card.monthLabels

                delegate: StyledText {
                    required property var modelData
                    x: modelData.col * card.step
                    text: String(modelData.label)
                    font.pixelSize: 10
                    font.weight: Font.Bold
                    color: FileManagerStyle.colSubtext
                }
            }
        }

        Item {
            id: gridArea
            anchors.left: parent.left
            anchors.right: parent.right
            anchors.top: parent.top
            anchors.topMargin: 16
            height: 7 * card.step

            // Mon / Wed / Fri labels
            Column {
                anchors.left: parent.left
                anchors.top: parent.top
                width: card.labelW
                spacing: card.step - card.cell

                Repeater {
                    model: ["", "Mon", "", "Wed", "", "Fri", ""]
                    delegate: StyledText {
                        required property string modelData
                        width: card.labelW
                        height: card.cell
                        verticalAlignment: Text.AlignVCenter
                        text: modelData
                        font.pixelSize: 10
                        font.weight: Font.Bold
                        color: FileManagerStyle.colSubtext
                    }
                }
            }

            // The 53x7 grid, trimmed to the available width.
            Grid {
                anchors.left: parent.left
                anchors.leftMargin: card.labelW
                anchors.top: parent.top
                rows: 7
                // Prototype's `grid-flow-col`: fill each 7-day column top-to-bottom,
                // then move to the next week (delegates are indexed col = i/7).
                flow: Grid.TopToBottom
                rowSpacing: card.step - card.cell
                columnSpacing: card.step - card.cell

                Repeater {
                    model: card.weeks * 7

                    delegate: Item {
                        id: square
                        required property int index
                        readonly property int col: Math.floor(square.index / 7)
                        readonly property int row: square.index % 7
                        readonly property var day: card.dayAt(square.col, square.row)
                        readonly property bool isToday: square.col === card.weeks - 1 && square.row === card.dow
                        width: card.cell
                        height: card.cell
                        opacity: FileManagerStyle.reducedMotion ? 1.0 : 0.0

                        // Today's inset white ring from the prototype, drawn as a
                        // soft backing fill (no border.width, per M3E rules).
                        Rectangle {
                            visible: square.isToday
                            anchors.centerIn: parent
                            width: card.cell + 3
                            height: card.cell + 3
                            radius: 5
                            color: Qt.alpha(FileManagerStyle.colOnSurface, 0.55)
                        }
                        Rectangle {
                            anchors.fill: parent
                            radius: 3
                            color: FileManagerStyle.ghColors[
                                FileManagerStyle.ghLevel(square.day ? square.day.count : 0, card.maxCount)
                            ]

                            HoverHandler {
                                id: cellHover
                                enabled: square.day !== null
                                onHoveredChanged: {
                                    if (hovered) {
                                        card.hoverCol = square.col;
                                        card.hoverRow = square.row;
                                    } else if (card.hoverCol === square.col && card.hoverRow === square.row) {
                                        card.hoverCol = -1;
                                        card.hoverRow = -1;
                                    }
                                }
                            }

                            SequentialAnimation {
                                id: fadeIn
                                PauseAnimation { duration: square.col * 9 }
                                NumberAnimation {
                                    target: square
                                    property: "opacity"
                                    from: 0
                                    to: 1
                                    duration: 360
                                    easing.type: Easing.OutQuad
                                }
                            }
                            Component.onCompleted: {
                                if (!FileManagerStyle.reducedMotion)
                                    fadeIn.start();
                                else
                                    square.opacity = 1;
                            }
                        }
                    }
                }
            }

            // Floating hover tooltip. The card clips its contents, so the bubble
            // has to stay inside the card bounds — hovering the first/last column
            // used to slice the text against the rounded edge.
            Rectangle {
                id: tooltip
                visible: card.hoverCol >= 0 && card.hoverRow >= 0
                z: 10
                // gridArea is inset 20px horizontally and 112px vertically
                // (20px heatArea margin + 96px header + 16px month labels).
                readonly property real edgeMargin: 8
                readonly property real insetX: 20
                readonly property real insetY: 112
                x: Math.max(-tooltip.insetX + tooltip.edgeMargin,
                            Math.min(card.labelW + card.hoverCol * card.step + card.cell / 2 - width / 2,
                                     card.width - tooltip.insetX - width - tooltip.edgeMargin))
                y: Math.max(-tooltip.insetY + tooltip.edgeMargin,
                            Math.min(16 + card.hoverRow * card.step - 34,
                                     card.height - tooltip.insetY - height - tooltip.edgeMargin))
                implicitHeight: tipText.implicitHeight + 12
                implicitWidth: tipText.implicitWidth + 20
                radius: 10
                color: FileManagerStyle.colSurfaceBright
                StyledRectangularShadow { target: tooltip }

                StyledText {
                    id: tipText
                    anchors.centerIn: parent
                    readonly property var d: card.dayAt(card.hoverCol, card.hoverRow)
                    text: d && d.count > 0
                        ? Translation.tr("%1 contributions on %2").arg(d.count).arg(card.prettyDate(d.date))
                        : Translation.tr("No contributions on %1").arg(d ? card.prettyDate(d.date) : "")
                    font.pixelSize: 11
                    font.weight: Font.DemiBold
                    color: FileManagerStyle.colOnSurface
                }
            }
        }

        // Footer: "Learn how we count contributions" + Less→More legend.
        RowLayout {
            anchors.left: parent.left
            anchors.right: parent.right
            anchors.bottom: parent.bottom
            height: 20
            spacing: 8

            RippleButton {
                id: learnBtn
                implicitHeight: 20
                implicitWidth: learnText.implicitWidth
                buttonRadius: 10
                padding: 0
                colBackground: "transparent"
                colBackgroundHover: "transparent"
                onClicked: card.goRepos()
                contentItem: StyledText {
                    id: learnText
                    anchors.centerIn: parent
                    text: Translation.tr("Learn how we count contributions")
                    font.pixelSize: 11
                    font.weight: Font.DemiBold
                    color: learnBtn.hovered ? FileManagerStyle.colPrimary : FileManagerStyle.colSubtext
                }
            }

            Row {
                Layout.alignment: Qt.AlignRight
                spacing: 3

                StyledText {
                    anchors.verticalCenter: parent.verticalCenter
                    text: Translation.tr("Less")
                    font.pixelSize: 11
                    font.weight: Font.DemiBold
                    color: FileManagerStyle.colSubtext
                }
                Repeater {
                    model: FileManagerStyle.ghColors
                    delegate: Rectangle {
                        required property color modelData
                        anchors.verticalCenter: parent.verticalCenter
                        width: 11
                        height: 11
                        radius: 3
                        color: modelData
                    }
                }
                StyledText {
                    anchors.verticalCenter: parent.verticalCenter
                    text: Translation.tr("More")
                    font.pixelSize: 11
                    font.weight: Font.DemiBold
                    color: FileManagerStyle.colSubtext
                }
            }
        }
    }

    // Honest disconnected/empty state.
    StyledText {
        visible: !card.available
        anchors.horizontalCenter: parent.horizontalCenter
        anchors.top: parent.top
        anchors.topMargin: 96
        text: Translation.tr("No contribution data available")
        font.pixelSize: 13
        color: FileManagerStyle.colSubtext
    }
}
