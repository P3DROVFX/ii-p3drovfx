pragma ComponentBehavior: Bound

import QtQuick
import qs.services
import qs.modules.common
import qs.modules.common.widgets
import qs.modules.ii.dynamicIsland.activities.parts

/**
 * A Discord voice call: where it is, everybody in it by their face - whoever talks is lit
 * and moving - and your own microphone and sound.
 */
Item {
    id: root
    anchors.fill: parent

    /** Example data from the Settings preview (IslandPreviewStage); null on the island. */
    property var sample: null
    readonly property var liveChannel: root.sample ? root.sample.channel : DiscordVoice.channel
    readonly property var people: root.sample ? root.sample.participants : (DiscordVoice.participants ?? [])
    readonly property int count: root.people.length

    // ── Held through the fold, when the call is already over ─────────────────
    property string channelName: ""
    property double since: 0
    onLiveChannelChanged: root.settle()
    property bool opened: false
    Component.onCompleted: {
        root.settle();
        root.shownCount = Math.max(1, root.count);
        Qt.callLater(() => root.opened = true);
    }
    function settle() {
        if (!root.liveChannel)
            return;
        root.channelName = root.liveChannel.name ?? Translation.tr("Voice channel");
        root.since = root.sample ? 0 : DiscordVoice.channelSince;
    }
    property int shownCount: 1
    onCountChanged: if (root.count > 0) root.shownCount = root.count

    readonly property string elapsed: {
        DateTime.time;
        const minutes = root.since > 0 ? Math.floor((Date.now() - root.since) / 60000) : 0;
        return minutes < 1 ? "" : minutes < 60 ? Translation.tr("%1 min").arg(minutes)
            : Translation.tr("%1 h %2 min").arg(Math.floor(minutes / 60)).arg(minutes % 60);
    }

    // ── Geometry: a few faces large, more of them smaller, ten at the most ───
    readonly property real margin: 22
    readonly property real gap: 16
    readonly property real preferredExpandedWidth: 400
    readonly property real preferredExpandedRadius: Math.round(1.4 * Appearance.rounding.large)
    readonly property real inner: root.preferredExpandedWidth - 2 * root.margin
    readonly property int seats: Math.min(10, root.shownCount)
    /** The last seat says how many did not fit. */
    readonly property int unseated: root.shownCount > 10 ? root.shownCount - 9 : 0
    readonly property int perRow: root.seats <= 5 ? root.seats : Math.ceil(root.seats / 2)
    readonly property int rows: Math.ceil(root.seats / root.perRow)
    readonly property real faceSize: root.seats <= 3 ? 84 : root.seats === 4 ? 72 : 58
    readonly property real seatWidth: root.inner / root.perRow
    readonly property real seatHeight: root.faceSize + 26
    readonly property real facesY: root.margin + header.height + root.gap
    readonly property real preferredExpandedHeight: root.facesY + root.rows * root.seatHeight + (root.rows - 1) * 8 + root.gap + 52 + root.margin
    implicitHeight: root.preferredExpandedHeight

    /** The bubble shows whoever talks: that face comes out of it. */
    readonly property var heroItems: {
        const selfId = String(DiscordVoice.currentUser?.id ?? "");
        let at = root.people.findIndex(person => person?.speaking === true);
        if (at < 0)
            at = Math.max(0, root.people.findIndex(person => String(person?.id ?? "") === selfId));
        return at < Math.min(faces.count, root.seats - (root.unseated > 0 ? 1 : 0)) ? [faces.itemAt(at)?.portrait ?? null] : [];
    }

    Column {
        id: header
        x: root.margin + 2
        y: root.margin
        width: root.inner - 4
        CardTitle {
            width: parent.width
            text: (root.shownCount === 1 ? Translation.tr("1 in call") : Translation.tr("%1 in call").arg(root.shownCount))
                + (root.elapsed !== "" ? " · " + root.elapsed : "")
        }
        StyledText {
            width: parent.width
            text: root.channelName
            textFormat: Text.PlainText
            maximumLineCount: 1
            elide: Text.ElideRight
            fontSizeMode: Text.HorizontalFit
            minimumPixelSize: 20
            font.family: Appearance.font.family.title
            font.pixelSize: 28
            font.variableAxes: ({ "wght": 740, "wdth": 104, "ROND": 100 })
            color: Appearance.colors.colOnLayer0
        }
    }

    // ── Who is here ──────────────────────────────────────────────────────────
    FontMetrics {
        id: names
        font.family: Appearance.font.family.main
        font.pixelSize: Appearance.font.pixelSize.small
        font.weight: Font.DemiBold
    }
    Repeater {
        id: faces
        // The service keeps a row per person, so a face lives for as long as its owner stays
        // and its shape can move from one state to the next.
        model: root.sample ? root.sample.participants : DiscordVoice.participantModel
        delegate: Item {
            id: seat
            required property int index
            required property var model
            readonly property alias portrait: face
            readonly property var person: seat.model.participant ?? seat.model.modelData ?? null
            readonly property bool seated: seat.index < root.seats - (root.unseated > 0 ? 1 : 0)
            readonly property bool speaking: seat.person?.speaking === true
            readonly property bool deaf: seat.person?.deaf === true
            readonly property bool silent: seat.deaf || seat.person?.mute === true
            visible: seat.seated
            x: root.margin + (seat.index % root.perRow) * root.seatWidth
            y: root.facesY + Math.floor(seat.index / root.perRow) * (root.seatHeight + 8)
            width: root.seatWidth
            height: root.seatHeight
            // Somebody new comes up in their seat; the others make room.
            property bool settled: false
            Component.onCompleted: {
                if (root.opened && !Appearance.reducedMotion)
                    arrival.start();
                Qt.callLater(() => seat.settled = true);
            }
            ParallelAnimation {
                id: arrival
                NumberAnimation { target: seat; property: "opacity"; from: 0; to: 1; duration: Appearance.animation.elementMoveFast.duration }
                NumberAnimation { target: face; property: "scale"; from: 0.5; to: 1; duration: Appearance.animation.elementMoveEnter.duration; easing.type: Easing.OutBack; easing.overshoot: 2 }
            }
            Behavior on x {
                enabled: seat.settled && !Appearance.reducedMotion
                animation: Appearance.animation.elementMove.numberAnimation.createObject(seat)
            }

            HoverHandler {
                id: pointer
            }
            StyledToolTip {
                text: nameLabel.nick
                extraVisibleCondition: pointer.hovered && (nameLabel.text !== nameLabel.nick || nameLabel.truncated)
            }
            PhotoPortrait {
                id: face
                anchors.horizontalCenter: parent.horizontalCenter
                size: root.faceSize
                name: String(seat.person?.nick ?? "?")
                picture: seat.seated ? DiscordVoice.avatarUrl(seat.person, 128) : ""
                pictureScale: 0.78
                calling: seat.speaking
                fill: seat.speaking ? Appearance.colors.colPrimary : Appearance.colors.colSurfaceContainerHighest
                ink: seat.speaking ? Appearance.colors.colOnPrimary : Appearance.colors.colOnSurface
            }
            MaterialShapeWrappedMaterialSymbol {
                visible: seat.silent
                anchors.right: face.right
                anchors.bottom: face.bottom
                shape: MaterialShape.Shape.Circle
                implicitSize: root.faceSize >= 72 ? 28 : 24
                iconSize: root.faceSize >= 72 ? 18 : 15
                padding: 2
                fill: 1
                text: seat.deaf ? "headset_off" : "mic_off"
                color: Appearance.colors.colErrorContainer
                colSymbol: Appearance.colors.colOnErrorContainer
            }
            StyledText {
                id: nameLabel
                anchors.top: face.bottom
                anchors.topMargin: 6
                anchors.horizontalCenter: parent.horizontalCenter
                width: Math.min(implicitWidth, parent.width - 6)
                readonly property string nick: String(seat.person?.nick ?? "").trim()
                readonly property bool fits: names.advanceWidth(nick) * 1.06 <= parent.width - 6
                // A first name whole says more than two cut short.
                text: fits ? nick : nick.split(/\s+/)[0]
                textFormat: Text.PlainText
                maximumLineCount: 1
                elide: Text.ElideRight
                font.pixelSize: Appearance.font.pixelSize.small
                font.variableAxes: Object.assign({}, Appearance.font.variableAxes.main, { wght: seat.speaking ? 720 : 560 })
                color: seat.speaking ? Appearance.colors.colOnLayer0 : Appearance.colors.colSubtext
            }
        }
    }
    Item {
        visible: root.unseated > 0
        x: root.margin + (root.perRow - 1) * root.seatWidth
        y: root.facesY + root.seatHeight + 8
        width: root.seatWidth
        height: root.seatHeight
        MaterialShape {
            anchors.horizontalCenter: parent.horizontalCenter
            implicitSize: root.faceSize
            shape: MaterialShape.Shape.Cookie9Sided
            color: Appearance.colors.colSurfaceContainerHighest
            StyledText {
                anchors.centerIn: parent
                text: "+" + root.unseated
                font.family: Appearance.font.family.title
                font.pixelSize: Appearance.font.pixelSize.larger
                font.variableAxes: ({ "wght": 740, "wdth": 104, "ROND": 100 })
                color: Appearance.colors.colOnSurface
            }
        }
    }

    // ── Your microphone and your sound ───────────────────────────────────────
    NeuralGroup {
        x: root.margin
        y: root.preferredExpandedHeight - root.margin - 52
        width: root.inner
        height: 52
        IconAction {
            materialIcon: DiscordVoice.deafened ? "headset_off" : "headphones"
            hint: DiscordVoice.deafened ? Translation.tr("Undeafen") : Translation.tr("Deafen")
            tone: DiscordVoice.deafened ? NeuralButton.Tone.Danger : NeuralButton.Tone.Tonal
            colText: DiscordVoice.deafened ? Appearance.colors.colOnErrorContainer : Appearance.colors.colOnSecondaryContainer
            colBackground: DiscordVoice.deafened ? Appearance.colors.colErrorContainer : Appearance.colors.colSecondaryContainer
            colBackgroundHover: DiscordVoice.deafened ? Appearance.colors.colErrorContainerHover : Appearance.colors.colSecondaryContainerHover
            colBackgroundActive: DiscordVoice.deafened ? Appearance.colors.colErrorContainerActive : Appearance.colors.colSecondaryContainerActive
            buttonRadius: DiscordVoice.deafened ? Appearance.rounding.normal : height / 2
            onClicked: if (!root.sample) DiscordVoice.setDeafened(!DiscordVoice.deafened)
        }
        NeuralButton {
            x: 60
            width: parent.width - x
            height: 52
            minimumWidth: 0
            lightIndex: 2
            // Silent, the way back is the brightest thing on the card.
            tone: DiscordVoice.muted ? NeuralButton.Tone.Primary : NeuralButton.Tone.Tonal
            materialIcon: DiscordVoice.muted ? "mic" : "mic_off"
            iconSize: 24
            mainText: DiscordVoice.muted ? Translation.tr("Turn mic on") : Translation.tr("Mute microphone")
            textWidth: 112
            textSize: Appearance.font.pixelSize.large
            onClicked: if (!root.sample) DiscordVoice.setMuted(!DiscordVoice.muted)
        }
    }
}
