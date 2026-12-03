pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Layouts
import qs
import qs.services
import qs.modules.common
import qs.modules.common.widgets
import qs.modules.common.functions
import qs.modules.ii.background.widgets

/*
 * GitHub Contributions (2x1, horizontal).
 *
 * Full 12-month (53-week) contribution calendar with true square cells filling
 * the full width of the 2x1 card, paired with an expressive header and streak
 * pills matching the File Manager home card.
 */
ExpressiveCardWidget {
    id: root

    configEntryName: "github_contributions_2x1"
    designWidth: 492
    designHeight: 240

    Component.onCompleted: GithubContributions.hold()
    Component.onDestruction: GithubContributions.release()

    readonly property real pad: 10
    readonly property real innerW: root.designWidth - root.pad * 2
    readonly property bool showStats: GithubContributions.showStats
    readonly property bool showLegend: GithubContributions.showLegend
    readonly property bool showLabels: GithubContributions.showLabels
    readonly property bool highlightToday: GithubContributions.highlightToday
    readonly property var palette: GithubContributions.paletteColors(
        GithubContributions.colorMode,
        WidgetColorScheme.innerShapeColor
    )

    // Show the most recent ~10 months (44 weeks) with strict 1:1 square cells
    // filling the full width of the 2x1 card.
    readonly property int weeks: 44
    readonly property real monthRowH: root.showLabels ? 15 : 0
    readonly property real gap: 2.0
    readonly property real step: (root.innerW + root.gap) / root.weeks
    readonly property real cell: Math.max(4, root.step - root.gap)
    readonly property real gridW: root.weeks * root.step - root.gap
    readonly property real gridH: 7 * root.step - root.gap

    readonly property int dow: new Date().getDay()
    readonly property int shown: (root.weeks - 1) * 7 + root.dow + 1
    readonly property var slice: {
        const src = GithubContributions.days ?? [];
        const out = [];
        const start = Math.max(0, src.length - root.shown);
        for (let i = start; i < src.length; i++)
            out.push(Number(src[i] ?? 0));
        return out;
    }

    property int hoverCol: -1
    property int hoverRow: -1

    function dayAt(col: int, row: int): var {
        const i = col * 7 + row;
        if (i < 0 || i >= root.slice.length)
            return null;
        const ms = Date.now() - (root.slice.length - 1 - i) * 86400000;
        return { count: Number(root.slice[i] ?? 0), date: new Date(ms) };
    }

    readonly property var hoveredDay: (root.hoverCol >= 0 && root.hoverRow >= 0)
        ? root.dayAt(root.hoverCol, root.hoverRow) : null

    readonly property var monthLabels: {
        const out = [];
        const months = ["Jan", "Feb", "Mar", "Apr", "May", "Jun", "Jul", "Aug", "Sep", "Oct", "Nov", "Dec"];
        for (let c = 0; c < root.weeks; c++) {
            const d = root.dayAt(c, 0);
            if (!d)
                continue;
            const m = d.date.getMonth();
            const prev = c > 0 ? (root.dayAt(c - 1, 0)?.date.getMonth() ?? -1) : -1;
            if ((c === 0 || m !== prev) && c < root.weeks - 2) {
                if (out.length && out[out.length - 1].col > c - 3)
                    out.pop();
                out.push({ col: c, label: months[m] });
            }
        }
        return out;
    }

    onPaletteChanged: heatCanvas.requestPaint()
    onSliceChanged: heatCanvas.requestPaint()
    onHighlightTodayChanged: heatCanvas.requestPaint()
    onHoverColChanged: heatCanvas.requestPaint()
    onHoverRowChanged: heatCanvas.requestPaint()
    onStepChanged: heatCanvas.requestPaint()

    Connections {
        target: GithubContributions
        function onMaxCountChanged() { heatCanvas.requestPaint(); }
        function onDaysChanged() { heatCanvas.requestPaint(); }
    }

    // ── Expressive Header (matches HomeContribBlock proportions) ─────────
    RowLayout {
        id: headerRow
        x: root.pad + 2
        y: 14
        width: root.innerW - 4
        height: 54
        spacing: 10

        ColumnLayout {
            Layout.fillWidth: true
            Layout.minimumWidth: 0
            Layout.alignment: Qt.AlignVCenter
            spacing: 2

            Row {
                spacing: 5

                MaterialSymbol {
                    anchors.verticalCenter: parent.verticalCenter
                    text: "commit"
                    iconSize: 15
                    color: WidgetColorScheme.subtextColorOnBg
                }
                StyledText {
                    anchors.verticalCenter: parent.verticalCenter
                    text: GithubContributions.login.length > 0
                        ? `github.com/${GithubContributions.login}`
                        : Translation.tr("GitHub")
                    elide: Text.ElideRight
                    font.pixelSize: 11
                    font.weight: Font.Bold
                    color: WidgetColorScheme.subtextColorOnBg
                }
            }

            Row {
                spacing: 7

                StyledText {
                    anchors.bottom: parent.bottom
                    text: GithubContributions.total.toLocaleString()
                    font.family: Appearance.font.family.main
                    font.pixelSize: 36
                    font.weight: Font.Bold
                    font.variableAxes: ({ "wght": 760, "wdth": 75, "ROND": 100 })
                    color: WidgetColorScheme.textColorOnBg
                }
                StyledText {
                    anchors.bottom: parent.bottom
                    anchors.bottomMargin: 5
                    text: Translation.tr("contributions in the last year")
                    font.pixelSize: 12
                    font.weight: Font.DemiBold
                    color: WidgetColorScheme.subtextColorOnBg
                }
            }
        }

        // Streak pills (joined M3E pair matching HomeContribBlock)
        Row {
            visible: root.showStats
            Layout.alignment: Qt.AlignVCenter
            spacing: 4

            Repeater {
                model: [
                    { label: Translation.tr("Streak"), value: `${GithubContributions.currentStreak}d` },
                    { label: Translation.tr("Longest"), value: `${GithubContributions.longestStreak}d` }
                ]

                delegate: Rectangle {
                    id: statPill
                    required property var modelData
                    required property int index
                    width: 72
                    height: 50
                    color: WidgetColorScheme.pillBgColor
                    topLeftRadius: index === 0 ? Appearance.rounding.normal : 4
                    bottomLeftRadius: index === 0 ? Appearance.rounding.normal : 4
                    topRightRadius: index === 1 ? Appearance.rounding.normal : 4
                    bottomRightRadius: index === 1 ? Appearance.rounding.normal : 4

                    Column {
                        anchors.centerIn: parent
                        spacing: 0

                        StyledText {
                            anchors.horizontalCenter: parent.horizontalCenter
                            text: String(statPill.modelData.label)
                            font.pixelSize: 9
                            font.weight: Font.Bold
                            color: WidgetColorScheme.subtextColorOnBg
                        }
                        StyledText {
                            anchors.horizontalCenter: parent.horizontalCenter
                            text: String(statPill.modelData.value)
                            font.family: Appearance.font.family.main
                            font.pixelSize: 20
                            font.weight: Font.Bold
                            font.variableAxes: ({ "wght": 760, "wdth": 75, "ROND": 100 })
                            color: WidgetColorScheme.textColorOnBg
                        }
                    }
                }
            }
        }
    }

    // ── 44-Week Square Heatmap ───────────────────────────────────────────
    Item {
        id: heatArea
        readonly property real blockH: root.monthRowH + root.gridH
        x: root.pad
        y: Math.round(74 + Math.max(0, (132 - blockH) / 2))
        width: root.innerW
        height: blockH

        // Month labels row
        Item {
            visible: root.showLabels
            x: 0
            y: 0
            width: root.gridW
            height: root.monthRowH

            Repeater {
                model: root.monthLabels
                delegate: StyledText {
                    required property var modelData
                    x: Math.round(modelData.col * root.step)
                    text: String(modelData.label)
                    font.pixelSize: 9
                    font.weight: Font.Bold
                    color: WidgetColorScheme.subtextColorOnBg
                }
            }
        }

        // 53x7 Square Contribution Heatmap Canvas
        Canvas {
            id: heatCanvas
            x: 0
            y: root.monthRowH
            width: root.gridW
            height: root.gridH
            antialiasing: true
            renderStrategy: Canvas.Cooperative

            onPaint: {
                const ctx = getContext("2d");
                ctx.clearRect(0, 0, width, height);

                const pal = root.palette;
                const maxC = GithubContributions.maxCount;
                const s = root.step;
                const cSize = root.cell;
                const rad = Math.min(2.4, cSize * 0.32);
                const todayCol = root.weeks - 1;
                const todayRow = root.dow;

                function fillRoundRect(rx, ry, rw, rh, r, fillStyle) {
                    ctx.beginPath();
                    ctx.moveTo(rx + r, ry);
                    ctx.lineTo(rx + rw - r, ry);
                    ctx.quadraticCurveTo(rx + rw, ry, rx + rw, ry + r);
                    ctx.lineTo(rx + rw, ry + rh - r);
                    ctx.quadraticCurveTo(rx + rw, ry + rh, rx + rw - r, ry + rh);
                    ctx.lineTo(rx + r, ry + rh);
                    ctx.quadraticCurveTo(rx, ry + rh, rx, ry + rh - r);
                    ctx.lineTo(rx, ry + r);
                    ctx.quadraticCurveTo(rx, ry, rx + r, ry);
                    ctx.closePath();
                    ctx.fillStyle = fillStyle;
                    ctx.fill();
                }

                for (let col = 0; col < root.weeks; col++) {
                    for (let row = 0; row < 7; row++) {
                        const i = col * 7 + row;
                        if (i >= root.slice.length)
                            continue;
                        const count = root.slice[i];
                        const lvl = GithubContributions.ghLevel(count, maxC);
                        const cx = col * s;
                        const cy = row * s;
                        const isToday = root.highlightToday && col === todayCol && row === todayRow;
                        const isHover = col === root.hoverCol && row === root.hoverRow;

                        if (isToday || isHover) {
                            const ringColor = isHover
                                ? Qt.alpha(WidgetColorScheme.textColorOnBg, 0.80)
                                : Qt.alpha(WidgetColorScheme.textColorOnBg, 0.55);
                            fillRoundRect(cx - 1.1, cy - 1.1, cSize + 2.2, cSize + 2.2, rad + 0.9, ringColor.toString());
                        }
                        fillRoundRect(cx, cy, cSize, cSize, rad, pal[lvl].toString());
                    }
                }
            }

            HoverHandler {
                enabled: root.actionsEnabled
                onPointChanged: {
                    if (!hovered)
                        return;
                    const col = Math.floor(point.position.x / root.step);
                    const row = Math.floor(point.position.y / root.step);
                    if (col >= 0 && col < root.weeks && row >= 0 && row < 7 && (col * 7 + row) < root.slice.length) {
                        root.hoverCol = col;
                        root.hoverRow = row;
                    } else {
                        root.hoverCol = -1;
                        root.hoverRow = -1;
                    }
                }
                onHoveredChanged: {
                    if (!hovered) {
                        root.hoverCol = -1;
                        root.hoverRow = -1;
                    }
                }
            }
        }
    }

    // ── Footer ───────────────────────────────────────────────────────────
    RowLayout {
        x: root.pad + 2
        anchors.bottom: parent.bottom
        anchors.bottomMargin: 14
        width: root.innerW - 4
        height: 18
        spacing: 8

        StyledText {
            Layout.fillWidth: true
            Layout.minimumWidth: 0
            elide: Text.ElideRight
            text: {
                if (root.hoveredDay) {
                    const d = root.hoveredDay;
                    return d.count > 0
                        ? Translation.tr("%1 contributions on %2").arg(d.count).arg(GithubContributions.prettyDate(d.date))
                        : Translation.tr("No contributions on %1").arg(GithubContributions.prettyDate(d.date));
                }
                if (GithubContributions.loading && !GithubContributions.loaded)
                    return Translation.tr("Loading contributions…");
                if (!GithubContributions.available)
                    return Translation.tr("Not connected · configure in Settings");
                return Translation.tr("Last 365 days");
            }
            font.pixelSize: 10
            font.weight: root.hoveredDay ? Font.Bold : Font.Medium
            color: root.hoveredDay ? WidgetColorScheme.textColorOnBg : WidgetColorScheme.subtextColorOnBg
        }

        Row {
            visible: root.showLegend
            Layout.alignment: Qt.AlignRight | Qt.AlignVCenter
            spacing: 3

            StyledText {
                anchors.verticalCenter: parent.verticalCenter
                text: Translation.tr("Less")
                font.pixelSize: 10
                font.weight: Font.Bold
                color: WidgetColorScheme.subtextColorOnBg
            }
            Repeater {
                model: root.palette
                delegate: Rectangle {
                    required property color modelData
                    anchors.verticalCenter: parent.verticalCenter
                    width: 10
                    height: 10
                    radius: 3
                    color: modelData
                }
            }
            StyledText {
                anchors.verticalCenter: parent.verticalCenter
                text: Translation.tr("More")
                font.pixelSize: 10
                font.weight: Font.Bold
                color: WidgetColorScheme.subtextColorOnBg
            }
        }
    }
}
