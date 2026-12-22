pragma ComponentBehavior: Bound

import QtQuick
import qs
import qs.services
import qs.modules.common
import qs.modules.ii.dynamicIsland.core
// Opened by address below: stock Quickshell finds what these folders use only if they are imported.
import qs.modules.ii.dynamicIsland.styles.notch.resting as RestingFiles

/**
 * The island at rest: the time, and the ongoing activities that sit beside it.
 *
 * Apple's collapsed island shares its width between a few things instead of giving it
 * to one: the clock holds the middle and the long-running, glanceable activities
 * (media, an agent at work, a screen recording, a running timer) sit at its ends,
 * balanced between the two. Anything passing through (a notification, a workspace
 * change) still takes the whole island for its moment and hands the resting face back.
 *
 * The clock is only numbers, in SF Pro Display: no shape, no container, the way the
 * time reads on Apple's hardware. Media is its cover alone, a circle a little larger
 * than the other glances - no rim, no progress - so it reads as the artwork. The others
 * are the auxiliary bubbles' own glances without their pill padding, so the two
 * presentations of an activity are the same object.
 *
 * Balance: media takes both edges - its cover at the left, a small audio visualizer at
 * the right - so the time sits centred between them. Every other arrival takes the end
 * with fewer widgets, inside media's pair. A widget keeps its end for as long as it is
 * present - nothing trades sides because a neighbour left.
 *
 * Spacing: one gap between every pair of neighbours, the clock included, and the
 * island hugs what it holds. Mirroring the wider end to keep the time mathematically
 * centred left a narrow widget (the cover) floating far from the clock while text
 * widgets ran into the other end. The ends follow what sits at them: a circle is inset
 * concentrically with the island's rounded end (the same space all round), text keeps
 * a wider inset so it clears the curve.
 *
 * The width is declared, not measured from the surface: the island animates toward
 * `targetWidth`.
 */
Item {
    id: face

    /** The side widgets present, as activity ids. */
    property var sideIds: []
    /** The followed game in play, for the sports glance; from the island's sports source. */
    property var sportsGame: null
    /** The newest phone live notification, for its glance; from the island's phoneLive source. */
    property var phoneLive: null


    /**
     * The island's resting height, from the island. Sizes come from it rather than from
     * the live height: the width is derived from them, and a width chasing the animated
     * height would chase its own morph.
     */
    property real restHeight: IslandMotion.pillHeight
    readonly property real glanceSize: Math.round(face.restHeight * 0.68)
    // A little larger than the other glances, well clear of the island's edges.
    readonly property real coverSize: Math.round(face.restHeight * 0.72)
    /** A circle at an end: concentric with the island's rounded end. */
    readonly property real endPadding: Math.round((face.restHeight - face.coverSize) / 2)
    /** Text at an end: clear of the curve. */
    readonly property real textEndPadding: Math.round(face.restHeight * 0.36)
    /** Between any two neighbours, the clock included. */
    readonly property real itemGap: 14

    // ── Balance ──────────────────────────────────────────────────────────────
    /** Who is seated first when several arrive together. */
    readonly property var sideOrder: ["media", "phoneCall", "privacy", "discordVoice", "phoneMirror", "phoneLink", "sports", "phoneLive", "ai", "recording", "timer", "mode", "update", "earbuds", "weather",
        "batteryGlance", "date", "reminderSoon", "easyEffects"]  // media brings "mediaViz"
    /** Each end's widgets, from the island's edge inwards. */
    property var leftIds: []
    property var rightIds: []

    function isPresent(id) {
        // The visualizer is media's other half, present with it.
        return face.sideIds.indexOf(id === "mediaViz" ? "media" : id) !== -1;
    }

    /**
     * Seat arrivals on the end with fewer widgets. Widgets that left stay in their row
     * until the next arrival, so they fold away in place instead of their neighbours
     * jumping over them; an arrival clears them out first, since by then they are gone.
     */
    function reassign() {
        const arrivals = face.sideOrder.filter(id => face.isPresent(id)
            && face.leftIds.indexOf(id) === -1 && face.rightIds.indexOf(id) === -1);
        if (arrivals.length === 0)
            return;
        const left = face.leftIds.filter(id => face.isPresent(id));
        const right = face.rightIds.filter(id => face.isPresent(id));
        for (let i = 0; i < arrivals.length; i++) {
            // Media takes both ends at once - the cover at the left edge and its
            // visualizer at the right - which keeps the time between them centred.
            if (arrivals[i] === "media") {
                left.unshift("media");
                right.unshift("mediaViz");
                continue;
            }
            (face.countOthers(left) <= face.countOthers(right) ? left : right).push(arrivals[i]);
        }
        face.leftIds = left;
        face.rightIds = right;
    }
    onSideIdsChanged: { face.reassign(); Qt.callLater(face.syncSlots); }
    Component.onCompleted: { face.reassign(); Qt.callLater(face.syncSlots); }

    /** Widgets on an end, not counting media's pair (which sits on both). */
    function countOthers(ids) {
        return ids.filter(id => id !== "media" && id !== "mediaViz").length;
    }

    /** What a widget asks for, from its target size (never the animating one). */
    function contentWidthOf(id) {
        const slot = face.slotOf(id);
        return slot ? slot.contentWidth : 0;
    }
    function rowTarget(ids) {
        let total = 0;
        for (let i = 0; i < ids.length; i++) {
            if (face.isPresent(ids[i]))
                total += face.contentWidthOf(ids[i]) + face.itemGap;
        }
        return total;
    }
    readonly property real leftWidth: face.rowTarget(face.leftIds)
    readonly property real rightWidth: face.rowTarget(face.rightIds)

    /** The inset at an end, from what sits outermost there. */
    function edgeFor(ids) {
        for (let i = 0; i < ids.length; i++) {
            if (face.isPresent(ids[i]))
                return (ids[i] === "media" || ids[i] === "mediaViz" || ids[i] === "ai" || ids[i] === "mode" || ids[i] === "update"
                    || ids[i] === "discordVoice" || ids[i] === "phoneMirror" || ids[i] === "easyEffects")
                    ? face.endPadding : face.textEndPadding;
        }
        // Nothing at this end: the clock is outermost here, and it is text.
        return face.textEndPadding;
    }
    readonly property real leftEdge: face.edgeFor(face.leftIds)
    readonly property real rightEdge: face.edgeFor(face.rightIds)
    readonly property bool hasSides: face.leftWidth > 0 || face.rightWidth > 0

    // The live row widths, from the slots as they open and fold.
    function rowLive(ids) {
        let total = 0;
        for (let i = 0; i < ids.length; i++)
            total += (face.slotOf(ids[i])?.width ?? 0);
        return total;
    }
    property real leftEdgeLive: face.leftEdge
    property real rightEdgeLive: face.rightEdge
    Behavior on leftEdgeLive {
        animation: Appearance.animation.elementResize.numberAnimation.createObject(face)
    }
    Behavior on rightEdgeLive {
        animation: Appearance.animation.elementResize.numberAnimation.createObject(face)
    }

    // Placement, from the slots' *live* widths: a widget opening or folding slides its
    // neighbours along with it.
    function slotOf(id) {
        for (let i = 0; i < slots.count; ++i) {
            const loader = slots.itemAt(i);
            if (loader && loader.slotKey === id)
                return loader.item;
        }
        return null;
    }
    function slotX(id) {
        let offset = 0;
        let index = face.leftIds.indexOf(id);
        if (index !== -1) {
            for (let i = 0; i < index; i++)
                offset += (face.slotOf(face.leftIds[i])?.width ?? 0);
            return face.leftEdgeLive + offset;
        }
        index = face.rightIds.indexOf(id);
        if (index !== -1) {
            for (let i = 0; i <= index; i++)
                offset += (face.slotOf(face.rightIds[i])?.width ?? 0);
            return face.width - face.rightEdgeLive - offset;
        }
        return 0;
    }

    readonly property real targetWidth: face.hasSides
        ? face.leftEdge + face.leftWidth + clockMetrics.advanceWidth + face.rightWidth + face.rightEdge
        : Math.max(110, clockMetrics.advanceWidth + 56)

    FontLoader {
        id: clockFont
        source: "file://" + Directories.assetsPath + "/fonts/sf-pro-display/SFPRODISPLAYBOLD.OTF"
    }
    readonly property string clockFamily: clockFont.status === FontLoader.Ready && clockFont.name
        ? clockFont.name : Appearance.font.family.main
    readonly property real clockSize: 16

    TextMetrics {
        id: clockMetrics
        text: DateTime.time
        font.family: face.clockFamily
        font.pixelSize: face.clockSize
        font.weight: Font.Bold
        // Measure the tabular figures the clock draws. Proportional ones change the
        // width with the digits, and the whole island would morph on every minute.
        font.features: ({ "tnum": 1 })
    }

    Text {
        id: clock
        // Between the two rows, centred in whatever the island has between them - which
        // is the whole island when nothing sits beside it.
        readonly property real before: face.leftEdgeLive + face.rowLive(face.leftIds)
        readonly property real after: face.rightEdgeLive + face.rowLive(face.rightIds)
        x: clock.before + (face.width - clock.before - clock.after - clock.width) / 2
        anchors.verticalCenter: parent.verticalCenter
        text: DateTime.time
        color: Appearance.colors.colOnLayer0
        font.family: face.clockFamily
        font.pixelSize: face.clockSize
        font.weight: Font.Bold
        // Figures that do not shift the time as a digit changes.
        font.features: ({ "tnum": 1 })
    }

    property ListModel slotModel: ListModel {}

    /**
     * Full paths from this file, never names joined at runtime: the Quickshell scanner
     * only picks up a `.qml` string it can resolve from here. Joined as "resting/Resting"
     * + name + "Slot.qml", no slot file was scanned, so the sibling base type
     * `RestingSideSlot` was never registered on stock Quickshell (`qs:` VFS) and every
     * resting side widget failed to load with "RestingSideSlot is not a type".
     */
    readonly property var slotFiles: ({
        media: "resting/RestingMediaSlot.qml",
        mediaViz: "resting/RestingMediaVizSlot.qml",
        phoneCall: "resting/RestingPhoneCallSlot.qml",
        privacy: "resting/RestingPrivacySlot.qml",
        discordVoice: "resting/RestingDiscordVoiceSlot.qml",
        phoneMirror: "resting/RestingPhoneMirrorSlot.qml",
        phoneLink: "resting/RestingPhoneLinkSlot.qml",
        sports: "resting/RestingSportsSlot.qml",
        phoneLive: "resting/RestingPhoneLiveSlot.qml",
        ai: "resting/RestingAiSlot.qml",
        recording: "resting/RestingRecordingSlot.qml",
        timer: "resting/RestingTimerSlot.qml",
        mode: "resting/RestingModeSlot.qml",
        update: "resting/RestingUpdateSlot.qml",
        earbuds: "resting/RestingEarbudsSlot.qml",
        weather: "resting/RestingWeatherSlot.qml",
        batteryGlance: "resting/RestingBatteryGlanceSlot.qml",
        date: "resting/RestingDateSlot.qml",
        reminderSoon: "resting/RestingReminderSoonSlot.qml",
        easyEffects: "resting/RestingEasyEffectsSlot.qml"
    })

    function syncSlots() {
        for (let i = slotModel.count - 1; i >= 0; --i) {
            const key = slotModel.get(i).slotKey;
            const loader = slots.itemAt(i);
            if (!face.isPresent(key) && (!loader || !loader.item || loader.item.width <= 0.5))
                slotModel.remove(i);
        }
        const wanted = face.leftIds.concat(face.rightIds);
        for (let i = 0; i < wanted.length; ++i) {
            const key = wanted[i];
            if (!face.isPresent(key))
                continue;
            let found = false;
            for (let j = 0; j < slotModel.count; ++j)
                found = found || slotModel.get(j).slotKey === key;
            if (!found)
                slotModel.append({slotKey: key});
        }
    }

    Repeater {
        id: slots
        model: face.slotModel
        Loader {
            id: slotLoader
            required property string slotKey
            Component.onCompleted: {
                const file = face.slotFiles[slotKey];
                if (file)
                    setSource(Qt.resolvedUrl(file), {face: face});
            }
            Connections {
                target: slotLoader.item
                function onWidthChanged() {
                    if (!face.isPresent(slotLoader.slotKey) && slotLoader.item.width <= 0.5)
                        Qt.callLater(face.syncSlots);
                }
            }
        }
    }
}
