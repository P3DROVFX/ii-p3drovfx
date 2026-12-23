import QtQuick
import qs.modules.common
import qs.modules.common.widgets
import qs.services
import "EventTimeline.js" as Timeline
import "TimetableHelpers.js" as H

Item {
    id: root

    required property Flickable viewport
    required property var days
    required property real gutter
    required property real hourHeight
    required property int todayIndex
    required property real nowMinute
    required property string clockLabel
    readonly property color weekendTint: H.withOpacity(Appearance.colors.colOnSurface, Appearance.m3colors.darkmode ? 0.045 : 0.035)
    readonly property color todayTint: H.withOpacity(Appearance.colors.colPrimary, 0.075)
    readonly property int cardInset: columnWidth < 105 ? 4 : 7
    property var draft: null

    signal eventActivated(var event)
    signal editRequested(var event)
    signal deleteRequested(var event)
    signal rangeSelected(int day, int start, int end, bool existingDraft)
    signal timingSelected(var event, real start, real end, string kind)

    readonly property real columnWidth: Math.max(1, (width - gutter) / Math.max(1, days.length))
    readonly property real minuteHeight: hourHeight / 60
    readonly property int step: 15
    readonly property bool busy: intent !== null
    property var intent: null
    property var selection: null
    property var hovered: null
    onDaysChanged: {
        hovered = null;
        eventMenu.close();
    }
    property point pressPoint
    property point viewportPoint

    readonly property var previewRange: root.selection ?? root.draft
    readonly property var previewSegments: previewRange
        ? Timeline.fragments(previewRange.start, previewRange.end, days.length) : []

    height: 24 * hourHeight

    function columnAt(x) {
        return Timeline.clamp(Math.floor((x - gutter) / columnWidth), 0, days.length - 1);
    }

    function slotX(day, block) {
        return gutter + day * columnWidth + block.left * columnWidth + cardInset;
    }

    function slotWidth(block) {
        return Math.max(1, block.width * columnWidth - 2 * cardInset);
    }

    function cardRange(start, end) {
        const span = (end - start) * minuteHeight;
        const inset = Math.min(3, span / 6);
        return { y: start * minuteHeight + inset, height: Math.max(1, span - 2 * inset) };
    }

    function targetAt(x, y) {
        if (x < gutter || x >= width || y < 0 || y >= height || days.length === 0)
            return null;
        const day = columnAt(x);
        const preview = root.draft && root.previewSegments.find(piece => piece.day === day);
        if (preview && x >= gutter + day * columnWidth + cardInset && x <= gutter + (day + 1) * columnWidth - cardInset) {
            const range = cardRange(preview.start, preview.end);
            const offset = y - range.y;
            if (offset >= 0 && offset <= range.height)
                return hit(day, preview, offset, range.height, true);
        }
        const blocks = days[day].timed;
        for (let i = blocks.length - 1; i >= 0; i--) {
            const block = blocks[i];
            const left = slotX(day, block);
            const range = cardRange(block.start, block.end);
            const offset = y - range.y;
            if (x >= left && x < left + slotWidth(block) && offset >= 0 && offset <= range.height)
                return hit(day, block, offset, range.height, false);
        }
        return { day: day, kind: "create", minute: Math.floor(y / minuteHeight / step) * step };
    }

    function hit(day, block, offset, height, draft) {
        const edge = Math.min(7, height / 4);
        let kind = "click";
        if (draft || block.editable) {
            if (offset <= edge && block.startsHere)
                kind = "resizeStart";
            else if (height - offset <= edge && block.endsHere)
                kind = "resizeEnd";
            else
                kind = "move";
        }
        if (draft)
            kind = "draft" + kind[0].toUpperCase() + kind.slice(1);
        return { day: day, block: block, kind: kind, draft: draft };
    }

    function startGesture(target, x, y) {
        viewport.cancelFlick();
        pressPoint = root.mapToItem(viewport, x, y);
        viewportPoint = pressPoint;
        const absolute = target.day * Timeline.dayMinutes + y / minuteHeight;
        const draft = target.draft ? root.draft : null;
        intent = {
            kind: target.kind, day: target.day, event: target.block?.event ?? null,
            key: target.block?.key ?? "", anchor: target.kind === "create" ? y / minuteHeight : absolute,
            first: draft?.start ?? target.block?.absoluteStart,
            last: draft?.end ?? target.block?.absoluteEnd
        };
    }

    function updateGesture(x, y) {
        if (!intent || intent.kind === "click")
            return;
        viewportPoint = root.mapToItem(viewport, x, y);
        if (!selection && Math.hypot(viewportPoint.x - pressPoint.x, viewportPoint.y - pressPoint.y) < 5)
            return;
        const minute = Timeline.clamp(y / minuteHeight, 0, Timeline.dayMinutes - 0.001);
        const absolute = columnAt(x) * Timeline.dayMinutes + minute;
        selection = Timeline.drag(intent, intent.kind === "create" ? y / minuteHeight : absolute, step);
    }

    function finishGesture(x, y) {
        if (!intent)
            return;
        updateGesture(x, y);
        const command = intent;
        const range = selection;
        cancelGesture();
        if (command.kind === "create") {
            const start = Timeline.clamp(Timeline.snap(command.anchor, step), 0, Timeline.dayMinutes - step);
            const base = command.day * Timeline.dayMinutes;
            rangeSelected(command.day, range ? range.start - base : start,
                range ? range.end - base : Math.min(Timeline.dayMinutes, start + 60), false);
        } else if (command.kind.startsWith("draft")) {
            if (range) {
                const day = Math.floor(range.start / Timeline.dayMinutes);
                rangeSelected(day, range.start - day * Timeline.dayMinutes, range.end - day * Timeline.dayMinutes, true);
            }
        } else if (range && (range.start !== command.first || range.end !== command.last)) {
            timingSelected(command.event, range.start, range.end, command.kind);
        } else if (!range && (command.kind === "move" || command.kind === "click")) {
            eventActivated(command.event);
        }
    }

    function cancelGesture() {
        intent = null;
        selection = null;
        hovered = null;
    }

    onWidthChanged: if (busy) cancelGesture()
    onHourHeightChanged: if (busy) cancelGesture()

    Timer {
        interval: 16
        repeat: true
        running: root.selection !== null
        onTriggered: {
            const margin = 48;
            const y = root.viewportPoint.y;
            const speed = y < margin ? -Math.min(1, (margin - y) / margin) * 16
                : y > root.viewport.height - margin ? Math.min(1, (y - root.viewport.height + margin) / margin) * 16 : 0;
            if (!speed)
                return;
            const view = root.viewport;
            const next = Timeline.clamp(view.contentY + speed, -view.topMargin,
                Math.max(-view.topMargin, view.contentHeight + view.bottomMargin - view.height));
            if (next === view.contentY)
                return;
            view.contentY = next;
            const point = root.mapFromItem(view, root.viewportPoint.x, root.viewportPoint.y);
            root.updateGesture(point.x, point.y);
        }
    }

    Repeater {
        model: root.days.length
        delegate: Rectangle {
            required property int index
            x: root.gutter + index * root.columnWidth
            width: root.columnWidth
            height: root.height
            color: index === root.todayIndex ? root.todayTint
                : root.days[index]?.weekend ? root.weekendTint : "transparent"
            Rectangle {
                width: 1
                height: parent.height
                color: H.withOpacity(Appearance.colors.colOnSurfaceVariant, 0.13)
            }
        }
    }

    // Wind-down and the night after bedtime, from last evening's and this one's.
    readonly property bool nightShown: BedtimeService.enabled && (Config.options?.calendar?.timetable?.bedtimeBand?.enable ?? true)

    function nightBands(date): var {
        const out = [];
        const add = (from, to, asleep, starts) => {
            const start = Math.max(0, (from.getTime() - date.getTime()) / 60000);
            const end = Math.min(1440, (to.getTime() - date.getTime()) / 60000);
            if (end > start)
                out.push({ start: start, end: end, asleep: asleep, starts: starts && from >= date });
        };
        for (const offset of [-1, 0]) {
            const evening = H.addDays(date, offset);
            const key = BedtimeService.dayKey(evening);
            if (!BedtimeService.appliesTo(key))
                continue;
            const target = BedtimeService.targetFor(key);
            const morning = H.addDays(evening, 1);
            morning.setHours(BedtimeService.nightEndsHour, 0, 0, 0);
            add(new Date(target.getTime() - BedtimeService.windDownMinutes * 60000), target, false, false);
            add(target, morning, true, true);
        }
        return out;
    }

    Repeater {
        model: root.nightShown ? root.days.length : 0
        delegate: Item {
            id: night
            required property int index
            readonly property date day: root.days[index]?.date ?? new Date()
            x: root.gutter + index * root.columnWidth + 1
            width: root.columnWidth - 1
            height: root.height

            Repeater {
                model: root.nightBands(new Date(night.day.getFullYear(), night.day.getMonth(), night.day.getDate()))
                delegate: Rectangle {
                    required property var modelData
                    y: modelData.start * root.minuteHeight
                    width: night.width
                    height: (modelData.end - modelData.start) * root.minuteHeight
                    color: H.withOpacity(Appearance.colors.colTertiary, modelData.asleep ? 0.13 : 0.06)

                    Rectangle {
                        visible: parent.modelData.starts
                        width: parent.width
                        height: 2
                        color: H.withOpacity(Appearance.colors.colTertiary, 0.55)
                    }

                    MaterialSymbol {
                        visible: parent.modelData.starts && parent.height >= 20
                        anchors.right: parent.right
                        anchors.top: parent.top
                        anchors.margins: 4
                        text: "bedtime"
                        iconSize: Appearance.font.pixelSize.small
                        color: Appearance.colors.colTertiary
                    }
                }
            }
        }
    }

    Repeater {
        model: 49
        delegate: Rectangle {
            required property int index
            readonly property bool wholeHour: index % 2 === 0
            x: root.gutter - (wholeHour ? 5 : 0)
            y: index * root.hourHeight / 2
            width: root.width - x - (wholeHour ? 0 : root.cardInset)
            height: 1
            visible: wholeHour || root.hourHeight >= 96
            color: H.withOpacity(Appearance.colors.colOnSurfaceVariant, wholeHour ? 0.17 : 0.06)

            StyledText {
                visible: parent.wholeHour && parent.index < 48 && (root.todayIndex < 0
                    || Math.abs(root.nowMinute - parent.index * 30) * root.minuteHeight > 22)
                width: root.gutter - 18
                x: -width - 7
                y: -implicitHeight / 2
                horizontalAlignment: Text.AlignRight
                text: H.minutesToTimeStr(parent.index * 30, Config.options?.time?.format)
                color: Appearance.colors.colOnSurfaceVariant
                font.family: Appearance.font.family.numbers
                font.pixelSize: Appearance.font.pixelSize.smallie
            }
        }
    }

    Rectangle {
        visible: root.hovered?.kind === "create" && !root.busy && CalendarService.canCreate
        x: root.gutter + (root.hovered?.day ?? 0) * root.columnWidth + root.cardInset
        y: (root.hovered?.minute ?? 0) * root.minuteHeight
        width: Math.max(1, root.columnWidth - 2 * root.cardInset)
        height: root.step * root.minuteHeight
        radius: Appearance.rounding.verysmall
        color: H.withOpacity(Appearance.colors.colPrimary, 0.10)
    }

    Repeater {
        model: root.days.length
        delegate: Item {
            id: column
            required property int index
            readonly property var blocks: root.days[index]?.timed ?? []
            width: root.width
            height: root.height

            Repeater {
                model: column.blocks.length
                delegate: EventBlock {
                    required property int index
                    readonly property var block: column.blocks[index]
                    readonly property bool over: root.hovered?.day === column.index && root.hovered?.block?.key === block.key
                    x: root.slotX(column.index, block)
                    readonly property var range: root.cardRange(block.start, block.end)
                    y: range.y
                    width: root.slotWidth(block)
                    height: range.height
                    eventData: block.event
                    startMinute: block.start
                    endMinute: block.end
                    opacity: root.selection && root.intent?.key === block.key ? 0 : 1
                    highlighted: over && !root.busy
                    topGrip: highlighted && block.editable && block.startsHere
                    bottomGrip: highlighted && block.editable && block.endsHere
                    onActivated: root.eventActivated(block.event)
                    onDeleteRequested: if (block.editable) root.deleteRequested(block.event)
                }
            }
        }
    }

    Item {
        visible: root.todayIndex >= 0
        y: root.nowMinute * root.minuteHeight
        width: root.width
        z: 1

        Rectangle {
            x: root.gutter + root.todayIndex * root.columnWidth + root.cardInset
            y: -1
            width: Math.max(0, root.columnWidth - 2 * root.cardInset)
            radius: Appearance.rounding.full
            height: 2
            color: Appearance.colors.colPrimary

            Rectangle {
                x: -2
                anchors.verticalCenter: parent.verticalCenter
                width: 7
                height: width
                radius: Appearance.rounding.full
                color: parent.color
            }
        }

        Rectangle {
            anchors.verticalCenter: parent.verticalCenter
            width: Math.min(root.gutter - 12, nowText.implicitWidth + 16)
            height: 26
            x: root.gutter - width - 8
            radius: Appearance.rounding.full
            color: Appearance.colors.colPrimary

            StyledText {
                id: nowText
                anchors.centerIn: parent
                text: root.clockLabel
                font.family: Appearance.font.family.numbers
                font.pixelSize: Appearance.font.pixelSize.smallest
                font.weight: Font.Bold
                color: Appearance.colors.colOnPrimary
            }
        }
    }

    Repeater {
        model: root.previewSegments
        delegate: EventBlock {
            required property var modelData
            x: root.gutter + modelData.day * root.columnWidth + root.cardInset
            readonly property var range: root.cardRange(modelData.start, modelData.end)
            y: range.y
            width: Math.max(1, root.columnWidth - 2 * root.cardInset)
            height: range.height
            z: 2
            preview: true
            eventData: root.intent?.event ?? null
            startMinute: modelData.start
            endMinute: modelData.end
            draft: !eventData
            topGrip: modelData.startsHere
            bottomGrip: modelData.endsHere
            highlighted: true
        }
    }

    MouseArea {
        id: pointer
        anchors.fill: parent
        z: 3
        hoverEnabled: true
        preventStealing: true
        acceptedButtons: Qt.LeftButton | Qt.RightButton
        cursorShape: {
            const kind = root.intent?.kind ?? root.hovered?.kind ?? "";
            if (kind.toLowerCase().includes("resize"))
                return Qt.SizeVerCursor;
            if (kind.toLowerCase().includes("move"))
                return root.busy ? Qt.ClosedHandCursor : Qt.OpenHandCursor;
            if (kind === "create" && CalendarService.canCreate)
                return Qt.CrossCursor;
            return kind === "click" ? Qt.PointingHandCursor : Qt.ArrowCursor;
        }

        onPressed: mouse => {
            const target = root.targetAt(mouse.x, mouse.y);
            if (!target || (target.kind === "create" && !CalendarService.canCreate)) {
                mouse.accepted = false;
                return;
            }
            if (mouse.button === Qt.RightButton) {
                if (!target.block?.event) {
                    mouse.accepted = false;
                    return;
                }
                const point = pointer.mapToItem(eventMenu, mouse.x, mouse.y);
                const event = target.block.event;
                const actions = [{
                    icon: "event_note", label: Translation.tr("Event details"),
                    onClick: () => root.eventActivated(event)
                }];
                if (target.block.editable) {
                    actions.push({
                        icon: "edit", label: Translation.tr("Edit event"),
                        onClick: () => root.editRequested(event)
                    });
                }
                const groups = [actions];
                if (target.block.editable) {
                    groups.push([{
                        icon: "delete", label: Translation.tr("Delete event"), danger: true,
                        onClick: () => root.deleteRequested(event)
                    }]);
                }
                eventMenu.openAtPoint(point.x, point.y, groups);
                return;
            }
            root.startGesture(target, mouse.x, mouse.y);
        }
        onPositionChanged: mouse => {
            if (root.busy)
                root.updateGesture(mouse.x, mouse.y);
            else
                root.hovered = root.targetAt(mouse.x, mouse.y);
        }
        onReleased: mouse => {
            if (mouse.button === Qt.LeftButton)
                root.finishGesture(mouse.x, mouse.y);
        }
        onExited: if (!root.busy) root.hovered = null
        onCanceled: root.cancelGesture()
    }

    M3EGroupedMenu {
        id: eventMenu
        parent: root.viewport.parent
    }
}
