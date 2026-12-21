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
 * GitHub Contributions (1x2, vertical).
 *
 * Full 12-month (53-week) contribution calendar arranged in two side-by-side
 * 7-day half-year columns (weeks 0..26 left, weeks 27..52 right) with tight
 * margins and large 11x11px square cells filling the entire 1x2 card.
 */
ExpressiveCardWidget {
    id: root

    configEntryName: "github_contributions_1x2"
    designWidth: 240
    designHeight: 492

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

    readonly property int weeks: 44
    readonly property int leftWeeks: 22
    readonly property int rightWeeks: 22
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

    // Exact full-card fill for 53 weeks (27 + 26) in 220 x 372px:
    // With labels: 18 + 89 + 6 + 18 + 89 = 220px (cell 11x11, gap 2, step 13)
    // Without labels: 104 + 12 + 104 = 220px (cell 13x13, gap 2, step 15 -> clamped by height to 13)
    readonly property real monthLabelW: root.showLabels ? 16 : 0
    readonly property real topAnchor: root.showStats ? 94 : 58
    readonly property real availH: (root.designHeight - 28) - root.topAnchor
    readonly property real stripGap: root.showLabels ? 4 : 8
    readonly property real gap: 2
    readonly property real stepX: ((root.innerW - root.monthLabelW * 2 - root.stripGap) / 2 + root.gap) / 7
    readonly property real stepY: (root.availH + root.gap) / root.leftWeeks
    readonly property real step: Math.max(10, Math.min(root.stepX, root.stepY))
    readonly property real cell: Math.max(6, root.step - root.gap)
    readonly property real stripW: 7 * root.step - root.gap
    readonly property real totalGridW: (root.monthLabelW + root.stripW) * 2 + root.stripGap
    readonly property real gridH: root.leftWeeks * root.step - root.gap

    property int hoverWeek: -1
    property int hoverDow: -1

    function dayAt(week: int, dayOfWeek: int): var {
        const i = week * 7 + dayOfWeek;
        if (i < 0 || i >= root.slice.length)
            return null;
        const ms = Date.now() - (root.slice.length - 1 - i) * 86400000;
        return { count: Number(root.slice[i] ?? 0), date: new Date(ms) };
    }

    readonly property var hoveredDay: (root.hoverWeek >= 0 && root.hoverDow >= 0)
        ? root.dayAt(root.hoverWeek, root.hoverDow) : null

    function _monthLabelsForRange(startWeek: int, count: int): var {
        const out = [];
        const months = ["Jan", "Feb", "Mar", "Apr", "May", "Jun", "Jul", "Aug", "Sep", "Oct", "Nov", "Dec"];
        for (let r = 0; r < count; r++) {
            const w = startWeek + r;
            const d = root.dayAt(w, 0);
            if (!d)
                continue;
            const m = d.date.getMonth();
            const prev = w > 0 ? (root.dayAt(w - 1, 0)?.date.getMonth() ?? -1) : -1;
            if ((r === 0 || m !== prev) && r < count - 1) {
                if (out.length && out[out.length - 1].row > r - 3)
                    out.pop();
                out.push({ row: r, label: months[m] });
            }
        }
        return out;
    }

    readonly property var leftMonths: root._monthLabelsForRange(0, root.leftWeeks)
    readonly property var rightMonths: root._monthLabelsForRange(root.leftWeeks, root.rightWeeks)

    onPaletteChanged: heatCanvas.requestPaint()
    onSliceChanged: heatCanvas.requestPaint()
    onHighlightTodayChanged: heatCanvas.requestPaint()
    onHoverWeekChanged: heatCanvas.requestPaint()
    onHoverDowChanged: heatCanvas.requestPaint()
    onStepChanged: heatCanvas.requestPaint()

    Connections {
        target: GithubContributions
        function onMaxCountChanged() { heatCanvas.requestPaint(); }
        function onDaysChanged() { heatCanvas.requestPaint(); }
    }

    // ── Compact Header ───────────────────────────────────────────────────
    Column {
        id: headerCol
        x: root.pad + 2
        y: 10
        width: root.innerW - 4
        spacing: 0

        Row {
            width: parent.width
            spacing: 4

            MaterialSymbol {
                anchors.verticalCenter: parent.verticalCenter
                text: "commit"
                iconSize: 13
                color: WidgetColorScheme.subtextColorOnBg
            }
            StyledText {
                anchors.verticalCenter: parent.verticalCenter
                width: parent.width - 18
                text: GithubContributions.login.length > 0
                    ? `github.com/${GithubContributions.login}`
                    : Translation.tr("GitHub")
                elide: Text.ElideRight
                font.pixelSize: 10
                font.weight: Font.Bold
                color: WidgetColorScheme.subtextColorOnBg
            }
        }

        Row {
            spacing: 5

            StyledText {
                anchors.bottom: parent.bottom
                text: GithubContributions.total.toLocaleString()
                font.family: Appearance.font.family.main
                font.pixelSize: 27
                font.weight: Font.Bold
                font.variableAxes: ({ "wght": 760, "wdth": 75, "ROND": 100 })
                color: WidgetColorScheme.textColorOnBg
            }
            StyledText {
                anchors.bottom: parent.bottom
                anchors.bottomMargin: 4
                text: Translation.tr("last year")
                font.pixelSize: 11
                font.weight: Font.DemiBold
                color: WidgetColorScheme.subtextColorOnBg
            }
        }
    }

    // ── Compact Joined Streak Pills ──────────────────────────────────────
    Row {
        id: streakRow
        visible: root.showStats
        x: root.pad + 2
        y: 60
        width: root.innerW - 4
        height: 28
        spacing: 4

        Repeater {
            model: [
                { label: Translation.tr("Streak"), value: `${GithubContributions.currentStreak}d` },
                { label: Translation.tr("Longest"), value: `${GithubContributions.longestStreak}d` }
            ]

            delegate: Rectangle {
                id: tallPill
                required property var modelData
                required property int index
                width: (streakRow.width - streakRow.spacing) / 2
                height: streakRow.height
                color: WidgetColorScheme.pillBgColor
                topLeftRadius: index === 0 ? Appearance.rounding.small + 4 : 4
                bottomLeftRadius: index === 0 ? Appearance.rounding.small + 4 : 4
                topRightRadius: index === 1 ? Appearance.rounding.small + 4 : 4
                bottomRightRadius: index === 1 ? Appearance.rounding.small + 4 : 4

                Row {
                    anchors.centerIn: parent
                    spacing: 5

                    StyledText {
                        anchors.verticalCenter: parent.verticalCenter
                        text: String(tallPill.modelData.label)
                        font.pixelSize: 9
                        font.weight: Font.Bold
                        color: WidgetColorScheme.subtextColorOnBg
                    }
                    StyledText {
                        anchors.verticalCenter: parent.verticalCenter
                        text: String(tallPill.modelData.value)
                        font.family: Appearance.font.family.main
                        font.pixelSize: 14
                        font.weight: Font.Bold
                        font.variableAxes: ({ "wght": 760, "wdth": 75, "ROND": 100 })
                        color: WidgetColorScheme.textColorOnBg
                    }
                }
            }
        }
    }

    // ── Vertical Full-Year (53-Week) Two-Half Heatmap ────────────────────
    Item {
        id: heatArea
        readonly property real blockH: root.gridH
        readonly property real bandH: (root.designHeight - 28) - root.topAnchor
        x: root.pad + Math.max(0, (root.innerW - root.totalGridW) / 2)
        y: Math.round(root.topAnchor + Math.max(0, (bandH - blockH) / 2))
        width: root.totalGridW
        height: blockH

        // Left half month labels
        Item {
            visible: root.showLabels
            x: 0
            y: 0
            width: root.monthLabelW
            height: root.gridH

            Repeater {
                model: root.leftMonths
                delegate: StyledText {
                    required property var modelData
                    y: modelData.row * root.step + (root.cell - implicitHeight) / 2
                    text: String(modelData.label)
                    font.pixelSize: 8
                    font.weight: Font.Bold
                    color: WidgetColorScheme.subtextColorOnBg
                }
            }
        }

        // Right half month labels
        Item {
            visible: root.showLabels
            x: root.monthLabelW + root.stripW + root.stripGap
            y: 0
            width: root.monthLabelW
            height: root.gridH

            Repeater {
                model: root.rightMonths
                delegate: StyledText {
                    required property var modelData
                    y: modelData.row * root.step + (root.cell - implicitHeight) / 2
                    text: String(modelData.label)
                    font.pixelSize: 8
                    font.weight: Font.Bold
                    color: WidgetColorScheme.subtextColorOnBg
                }
            }
        }

        // Canvas painting both 7-day vertical strips
        Canvas {
            id: heatCanvas
            x: 0
            y: 0
            width: root.totalGridW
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
                const rad = Math.min(3.0, cSize * 0.27);
                const todayWeek = root.weeks - 1;
                const todayDow = root.dow;
                const leftOriginX = root.monthLabelW;
                const rightOriginX = root.monthLabelW + root.stripW + root.stripGap + root.monthLabelW;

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

                for (let w = 0; w < root.weeks; w++) {
                    const isRight = w >= root.leftWeeks;
                    const row = isRight ? (w - root.leftWeeks) : w;
                    const originX = isRight ? rightOriginX : leftOriginX;

                    for (let d = 0; d < 7; d++) {
                        const i = w * 7 + d;
                        if (i >= root.slice.length)
                            continue;
                        const count = root.slice[i];
                        const lvl = GithubContributions.ghLevel(count, maxC);
                        const cx = originX + d * s;
                        const cy = row * s;
                        const isToday = root.highlightToday && w === todayWeek && d === todayDow;
                        const isHover = w === root.hoverWeek && d === root.hoverDow;

                        if (isToday || isHover) {
                            const ringColor = isHover
                                ? Qt.alpha(WidgetColorScheme.textColorOnBg, 0.80)
                                : Qt.alpha(WidgetColorScheme.textColorOnBg, 0.55);
                            fillRoundRect(cx - 1.1, cy - 1.1, cSize + 2.2, cSize + 2.2, rad + 1, ringColor.toString());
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
                    const px = point.position.x;
                    const py = point.position.y;
                    const row = Math.floor(py / root.step);
                    const leftX = root.monthLabelW;
                    const rightX = root.monthLabelW + root.stripW + root.stripGap + root.monthLabelW;

                    let week = -1;
                    let dowIdx = -1;
                    if (px >= leftX && px < leftX + root.stripW && row >= 0 && row < root.leftWeeks) {
                        dowIdx = Math.floor((px - leftX) / root.step);
                        week = row;
                    } else if (px >= rightX && px < rightX + root.stripW && row >= 0 && row < root.rightWeeks) {
                        dowIdx = Math.floor((px - rightX) / root.step);
                        week = root.leftWeeks + row;
                    }

                    if (week >= 0 && dowIdx >= 0 && dowIdx < 7 && (week * 7 + dowIdx) < root.slice.length) {
                        root.hoverWeek = week;
                        root.hoverDow = dowIdx;
                    } else {
                        root.hoverWeek = -1;
                        root.hoverDow = -1;
                    }
                }
                onHoveredChanged: {
                    if (!hovered) {
                        root.hoverWeek = -1;
                        root.hoverDow = -1;
                    }
                }
            }
        }
    }

    // ── Compact Footer ───────────────────────────────────────────────────
    Item {
        x: root.pad
        anchors.bottom: parent.bottom
        anchors.bottomMargin: 9
        width: root.innerW
        height: 16

        StyledText {
            visible: root.hoveredDay !== null || !GithubContributions.available || (GithubContributions.loading && !GithubContributions.loaded)
            anchors.centerIn: parent
            width: parent.width
            horizontalAlignment: Text.AlignHCenter
            elide: Text.ElideRight
            text: {
                if (root.hoveredDay) {
                    const d = root.hoveredDay;
                    return d.count > 0
                        ? Translation.tr("%1 on %2").arg(d.count).arg(GithubContributions.prettyDate(d.date))
                        : Translation.tr("0 on %1").arg(GithubContributions.prettyDate(d.date));
                }
                if (GithubContributions.loading && !GithubContributions.loaded)
                    return Translation.tr("Loading…");
                return Translation.tr("Configure in Settings");
            }
            font.pixelSize: 10
            font.weight: root.hoveredDay ? Font.Bold : Font.Medium
            color: root.hoveredDay ? WidgetColorScheme.textColorOnBg : WidgetColorScheme.subtextColorOnBg
        }

        Row {
            visible: root.showLegend && root.hoveredDay === null && GithubContributions.available
            anchors.centerIn: parent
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
