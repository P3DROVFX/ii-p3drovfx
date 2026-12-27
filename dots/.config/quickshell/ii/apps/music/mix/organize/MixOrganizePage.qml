pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Layouts
import qs.modules.common.widgets
import qs.services
import qs.music
import "../../MusicMixLogic.js" as MixLogic

// Full-window set organizer page replacing MusicReorderPreview.
// Opened by MusicMix.openReorderPreview(...).
Item {
    id: root
    anchors.fill: parent
    focus: true

    readonly property var req: MusicMix.reorderPreviewRequest
    readonly property string playlistId: String(req?.playlistId || "")
    readonly property string playlistTitle: {
        const list = Array.isArray(MusicStore.playlists) ? MusicStore.playlists : [];
        for (const p of list) {
            if (String(p?.playlistId || p?.id || "") === root.playlistId)
                return String(p?.title || "");
        }
        return String(req?.title || MusicNav.currentArgs?.title || "");
    }
    readonly property var rawTracks: Array.isArray(req?.rawTracks) ? req.rawTracks : []
    readonly property var curTracks: Array.isArray(req?.curTracks) ? req.curTracks : []
    readonly property string anchorVideoId: String(req?.anchorVideoId || "")
    readonly property string anchorTitle: {
        if (!root.anchorVideoId) return "";
        for (const t of root.curTracks) {
            if (String(t?.videoId || "") === root.anchorVideoId)
                return String(t?.title || "");
        }
        return "";
    }

    readonly property bool isNarrow: root.width < 960

    property string goal: "smooth"
    property bool fromCurrent: anchorVideoId.length > 0
    property var plan: null
    property bool loading: false
    property string errorText: ""
    property int _reqToken: 0
    property int _staleRetries: 0
    property real enterProgress: 0

    readonly property bool fatal: root.tooFewTracks || root.tooFewAnalyzed || (root.errorText.length > 0 && !root.hasPlan)
    readonly property bool tooFewTracks: root.curTracks.length < 3
    readonly property bool tooFewAnalyzed: root.hasPlan && Number(root.plan?.analyzedCount ?? 0) < 2

    // Only transitions with mode "custom" (and not bypass/no_mix) are pinned.
    readonly property var customPairs: {
        const st = MusicMix.stateOf(root.playlistId);
        const list = Array.isArray(st?.transitions) ? st.transitions : [];
        const map = {};
        for (let i = 0; i < list.length; i++) {
            const tr = list[i];
            if (tr && String(tr.mode || "").toLowerCase() === "custom" && !MixLogic.isNoMix(tr)) {
                const fk = String(tr.from_track_id || tr.fromVideoId || "");
                const tk = String(tr.to_track_id || tr.toVideoId || "");
                if (fk && tk) map[fk + "->" + tk] = true;
            }
        }
        return map;
    }

    readonly property var stats: root.plan?.stats || ({})
    readonly property bool hasPlan: root.plan !== null && Array.isArray(root.plan.videoIds) && root.plan.videoIds.length > 0
    readonly property var orderedIds: {
        if (root.hasPlan)
            return root.plan.videoIds;
        return root.curTracks.map(t => String(t?.videoId || ""));
    }
    readonly property int pinnedCount: {
        // Old adjustments of songs that are no longer neighbours do not count.
        const ids = root.orderedIds;
        let n = 0;
        for (let i = 0; i + 1 < ids.length; i++)
            if (root.customPairs[ids[i] + "->" + ids[i + 1]]) n++;
        return n;
    }

    Component.onCompleted: {
        if (MusicStyle.animate) enterAnim.start();
        else root.enterProgress = 1;
        root.fetchOrder();
    }

    component FatalCard: Rectangle {
        visible: root.fatal
        radius: MusicStyle.radiusHuge
        color: MusicStyle.colLayer1

        Column {
            anchors.centerIn: parent
            spacing: 10
            width: Math.min(420, parent.width - 48)

            MusicIcon {
                anchors.horizontalCenter: parent.horizontalCenter
                symbol: root.errorText.length > 0 ? "error" : "queue_music"
                size: 36
                filled: MusicStyle.mixIconFilled
                color: root.errorText.length > 0 ? MusicStyle.colError : MusicStyle.colSubtext
            }
            MusicText {
                width: parent.width
                horizontalAlignment: Text.AlignHCenter
                text: root.tooFewTracks
                    ? Translation.tr("Not enough songs to organize")
                    : (root.tooFewAnalyzed ? Translation.tr("Not enough analyzed songs") : root.errorText)
                font.pixelSize: 18
                font.weight: 700
                color: MusicStyle.colOnSurface
                wrapMode: Text.WordWrap
            }
            MusicText {
                width: parent.width
                horizontalAlignment: Text.AlignHCenter
                text: root.tooFewTracks
                    ? Translation.tr("Add at least 3 songs to organize the set.")
                    : (root.tooFewAnalyzed ? Translation.tr("Wait for BPM analysis to finish, then try again.") : Translation.tr("Check the mixer engine and try again."))
                font.pixelSize: 14
                color: MusicStyle.colSubtext
                wrapMode: Text.WordWrap
            }
            MusicButton {
                visible: !root.tooFewTracks
                anchors.horizontalCenter: parent.horizontalCenter
                kind: "tonal"
                size: 40
                label: Translation.tr("Try again")
                onClicked: root.fetchOrder()
            }
        }
    }

    function fetchOrder(): void {
        if (root.tooFewTracks) {
            root.loading = false;
            root.errorText = "";
            return;
        }
        const token = ++root._reqToken;
        root.loading = true;
        root.errorText = "";
        MusicMix.requestOrder(root.playlistId, root.curTracks, root.goal, root.fromCurrent, res => {
            if (token !== root._reqToken) return; // Ignore superseded response
            root.loading = false;
            root._staleRetries = 0;
            root.errorText = "";
            root.plan = res;
        }, err => {
            if (token !== root._reqToken) return;
            if (err === "superseded") {
                root.loading = false;
                return;
            }
            if (err === "stale" && root._staleRetries < 2) {
                root._staleRetries++;
                root.fetchOrder();
                return;
            }
            root.loading = false;
            root.errorText = Translation.tr("Could not organize the set");
        });
    }

    function pickOption(newGoal: string, newFromCurrent: bool): void {
        if (root.goal === newGoal && root.fromCurrent === newFromCurrent) return;
        root.goal = newGoal;
        root.fromCurrent = newFromCurrent;
        root.fetchOrder();
    }

    function cancel(): void {
        if (exitAnim.running) return;
        if (MusicStyle.animate) {
            exitAnim.start();
        } else {
            MusicMix.closeReorderPreview();
        }
    }

    function apply(): void {
        if (!root.plan || !Array.isArray(root.plan.videoIds) || root.plan.videoIds.length < 2)
            return;
        if (exitAnim.running) return;
        MusicMix.commitSmartReorder(root.playlistId, root.rawTracks, root.plan);
        root.cancel();
    }

    NumberAnimation {
        id: enterAnim
        target: root
        property: "enterProgress"
        from: 0
        to: 1
        duration: MusicStyle.motionEnter.duration
        easing.type: MusicStyle.motionEnter.type
        easing.bezierCurve: MusicStyle.motionEnter.bezierCurve
    }

    NumberAnimation {
        id: exitAnim
        target: root
        property: "enterProgress"
        from: 1
        to: 0
        duration: MusicStyle.motionExit.duration
        easing.type: MusicStyle.motionExit.type
        easing.bezierCurve: MusicStyle.motionExit.bezierCurve
        onFinished: MusicMix.closeReorderPreview()
    }

    Keys.onEscapePressed: event => {
        event.accepted = true;
        root.cancel();
    }
    Keys.onReturnPressed: event => {
        event.accepted = true;
        root.apply();
    }
    Keys.onEnterPressed: event => {
        event.accepted = true;
        root.apply();
    }

    // Solid full-window backdrop covering the app
    Rectangle {
        anchors.fill: parent
        color: MusicStyle.colBackground
        opacity: root.enterProgress

        // Block clicks from falling through to the app behind
        MouseArea { anchors.fill: parent }
    }

    Item {
        id: frame
        anchors.fill: parent
        anchors.topMargin: root.isNarrow ? 12 : 20
        anchors.bottomMargin: 12
        anchors.leftMargin: root.isNarrow ? 16 : 24
        anchors.rightMargin: root.isNarrow ? 16 : 20
        opacity: root.enterProgress
        transform: Translate { y: (1 - root.enterProgress) * 18 }

        // Wide layout: left options column + right stats/graph/footer
        RowLayout {
            visible: !root.isNarrow
            anchors.fill: parent
            spacing: 20

            MixOrganizeOptions {
                Layout.preferredWidth: 316
                Layout.fillHeight: true
                narrow: false
                playlistTitle: root.playlistTitle
                goal: root.goal
                fromCurrent: root.fromCurrent
                anchorTitle: root.anchorTitle
                hasAnchor: root.anchorVideoId.length > 0
                onBackRequested: root.cancel()
                onOptionPicked: (g, fc) => root.pickOption(g, fc)
            }

            ColumnLayout {
                Layout.fillWidth: true
                Layout.fillHeight: true
                spacing: 10

                MixOrganizeStats {
                    visible: !root.fatal
                    Layout.fillWidth: true
                    narrow: false
                    hasPlan: root.hasPlan
                    loading: root.loading
                    targetReductionPct: Number(root.stats.costReductionPct || 0)
                    targetBpmBefore: Number(root.stats.beforeAvgBpmJump || 0)
                    targetBpmAfter: Number(root.stats.avgBpmJump || 0)
                    targetHarmonic: Number(root.stats.harmonicPairs || 0)
                    totalPairs: Number(root.stats.totalPairs || Math.max(0, root.curTracks.length - 1))
                }

                // Inline error banner when keeping last good plan
                Rectangle {
                    visible: root.errorText.length > 0 && root.hasPlan && !root.tooFewTracks && !root.tooFewAnalyzed
                    Layout.fillWidth: true
                    Layout.preferredHeight: 44
                    radius: MusicStyle.radiusLarge
                    color: MusicStyle.colErrorContainer

                    RowLayout {
                        anchors.fill: parent
                        anchors.leftMargin: 16
                        anchors.rightMargin: 8
                        spacing: 10
                        MusicIcon { symbol: "error"; size: 18; filled: MusicStyle.mixIconFilled; color: MusicStyle.colOnSurface }
                        MusicText { Layout.fillWidth: true; text: root.errorText; font.pixelSize: 14; font.weight: 600; color: MusicStyle.colOnSurface }
                        MusicButton {
                            kind: "text-neutral"
                            size: 32
                            label: Translation.tr("Try again")
                            onClicked: root.fetchOrder()
                        }
                    }
                }

                // Empty / insufficient songs / fatal error card
                FatalCard {
                    Layout.fillWidth: true
                    Layout.fillHeight: true
                }

                MixOrganizeGraph {
                    visible: !root.fatal
                    Layout.fillWidth: true
                    Layout.fillHeight: true
                    tracks: root.curTracks
                    orderedIds: root.orderedIds
                    customPairs: root.customPairs
                    anchorId: root.fromCurrent ? root.anchorVideoId : ""
                    loading: root.loading
                }

                // Footer
                RowLayout {
                    Layout.fillWidth: true
                    Layout.preferredHeight: 56
                    spacing: 8

                    Row {
                        visible: root.pinnedCount > 0 && !root.fatal
                        spacing: 8
                        MusicIcon {
                            anchors.verticalCenter: parent.verticalCenter
                            symbol: "push_pin"
                            size: 20
                            filled: MusicStyle.mixIconFilled
                            color: MusicStyle.colSubtext
                        }
                        MusicText {
                            anchors.verticalCenter: parent.verticalCenter
                            text: MusicStyle.plural(
                                root.pinnedCount,
                                Translation.tr("Your %1 tweaked transition stays together"),
                                Translation.tr("Your %1 tweaked transitions stay together")
                            )
                            font.pixelSize: 14
                            font.weight: 600
                            color: MusicStyle.colSubtext
                        }
                    }

                    Item { Layout.fillWidth: true }

                    RippleButton {
                        id: cancelBtn
                        Layout.preferredHeight: 56
                        implicitWidth: cancelLbl.implicitWidth + 44
                        buttonRadius: 28
                        colBackground: "transparent"
                        colBackgroundHover: MusicStyle.colSurfaceHighHover
                        colRipple: MusicStyle.colSurfaceHighActive
                        activeFocusOnTab: true
                        Accessible.name: Translation.tr("Cancel")
                        onClicked: root.cancel()

                        contentItem: MusicText {
                            horizontalAlignment: Text.AlignHCenter
                            verticalAlignment: Text.AlignVCenter
                            id: cancelLbl
                            text: Translation.tr("Cancel")
                            font.pixelSize: 16
                            font.weight: 650
                            lineHeightMode: Text.FixedHeight
                            lineHeight: 20
                            color: MusicStyle.colPrimary
                        }
                        MusicFocusRing { target: cancelBtn }
                    }

                    RippleButton {
                        id: applyBtn
                        Layout.preferredHeight: 56
                        implicitWidth: applyRow.implicitWidth + 52
                        buttonRadius: 28
                        enabled: root.hasPlan
                        opacity: enabled ? 1 : 0.42
                        colBackground: MusicStyle.colPrimary
                        colBackgroundHover: MusicStyle.colPrimaryHover
                        colRipple: MusicStyle.colPrimaryActive
                        activeFocusOnTab: true
                        Accessible.name: Translation.tr("Use this order")
                        onClicked: root.apply()

                        contentItem: Item {
                            Row {
                                id: applyRow
                                anchors.centerIn: parent
                                spacing: 8
                                MusicIcon {
                                    anchors.verticalCenter: parent.verticalCenter
                                    symbol: "check"
                                    size: 22
                                    filled: MusicStyle.mixIconFilled
                                    color: MusicStyle.colOnPrimary
                                }
                                MusicText {
                                    anchors.verticalCenter: parent.verticalCenter
                                    text: Translation.tr("Use this order")
                                    font.pixelSize: 16
                                    font.weight: 650
                                    lineHeightMode: Text.FixedHeight
                                    lineHeight: 20
                                    color: MusicStyle.colOnPrimary
                                }
                            }
                        }
                        MusicFocusRing { target: applyBtn }
                    }
                }
            }
        }

        // Narrow layout: options strip on top, stats + graph + footer below
        ColumnLayout {
            visible: root.isNarrow
            anchors.fill: parent
            spacing: 10

            MixOrganizeOptions {
                Layout.fillWidth: true
                narrow: true
                playlistTitle: root.playlistTitle
                goal: root.goal
                fromCurrent: root.fromCurrent
                anchorTitle: root.anchorTitle
                hasAnchor: root.anchorVideoId.length > 0
                onBackRequested: root.cancel()
                onOptionPicked: (g, fc) => root.pickOption(g, fc)
            }

            MixOrganizeStats {
                visible: !root.fatal
                Layout.fillWidth: true
                narrow: root.width < 880   // One row whenever it fits: the graph below needs the height.
                hasPlan: root.hasPlan
                loading: root.loading
                targetReductionPct: Number(root.stats.costReductionPct || 0)
                targetBpmBefore: Number(root.stats.beforeAvgBpmJump || 0)
                targetBpmAfter: Number(root.stats.avgBpmJump || 0)
                targetHarmonic: Number(root.stats.harmonicPairs || 0)
                totalPairs: Number(root.stats.totalPairs || Math.max(0, root.curTracks.length - 1))
            }

            FatalCard {
                Layout.fillWidth: true
                Layout.fillHeight: true
            }

            MixOrganizeGraph {
                visible: !root.fatal
                Layout.fillWidth: true
                Layout.fillHeight: true
                tracks: root.curTracks
                orderedIds: root.orderedIds
                customPairs: root.customPairs
                anchorId: root.fromCurrent ? root.anchorVideoId : ""
                loading: root.loading
            }

            RowLayout {
                Layout.fillWidth: true
                Layout.preferredHeight: 52
                spacing: 8

                Item { Layout.fillWidth: true }

                MusicButton {
                    kind: "text"
                    size: 48
                    label: Translation.tr("Cancel")
                    onClicked: root.cancel()
                }

                MusicButton {
                    kind: "filled"
                    size: 48
                    symbol: "check"
                    label: Translation.tr("Use this order")
                    isEnabled: root.plan !== null && Array.isArray(root.plan.videoIds) && root.plan.videoIds.length > 1
                    onClicked: root.apply()
                }
            }
        }
    }
}
