pragma ComponentBehavior: Bound

import QtQuick
import qs
import qs.modules.common

/**
 * What an auxiliary bubble shows: a glance at an activity, never the activity itself.
 *
 * Each glance says how wide it wants to be (`preferredWidth`): a circle is the bubble's
 * own diameter, a pill asks for more. The bubble animates to that width and the shape
 * grows away from the island, so a glance only has to lay itself out at the width it
 * is given - it is clipped while the pill is still catching up.
 *
 *   media       the bar's vertical ring (cover in a scalloped rim sweeping with the
 *               track); on a track change it opens into a pill with part of the title,
 *               and while paused into a pill with a play button
 *   workspaces  the active-workspace indicator
 *   ai          the working agent's icon
 *   dictation   the microphone, breathing while it listens
 *   recording   a pill: a still error-coloured dot and the elapsed time, its digits
 *               rolling like the bar's record indicator
 *   timer       a pill: the expressive timer marker and the time left (pomodoro,
 *               countdown, or the stopwatch); paused, it folds to the marker alone
 *   update      the update glyph, with how many commits behind in the corner
 *   privacy     one glyph per sensor held, in the phones' colours
 *   discordVoice  whoever is talking (else yourself) in a ring that lights while
 *               anyone talks and turns red while you are muted, with the headcount
 *   phoneLink   the phone's camera and/or microphone glyph while they stream here
 *   systemTray  the tray's own chevron, the count of programs in a badge
 *   easyEffects the loaded preset's glyph, dimmed while bypassed; a scroll switches preset
 *   earbuds     the connected headset's glyph inside a ring that is its battery,
 *               error-coloured at 15 % and below
 *   btPhone     the same for a phone connected over Bluetooth
 *
 * Resting on the bubble opens it into its own expanded card; the only thing a glance
 * does itself is media's play button while paused.
 */
Item {
    id: root

    /** The activity on show; "" while the bubble is empty. */
    required property string activityId
    /** The bubble's settled height; circles are this wide. */
    required property real diameter
    /** Buttons on a glance (media's play) answer only while it is the glance on show. */
    property bool interactive: true
    /**
     * How much of the glance the pill currently uncovers, from its inner end. Parts
     * beyond it are masked away by the bubble; this lets them also fade in as they
     * are reached rather than pop in at the edge.
     */
    property real revealedWidth: root.width
    /**
     * Hosted inside the island itself (its resting face): no pill growth for media -
     * no title, no play button - and no pill padding at the ends of the others.
     */
    property bool glanceOnly: false
    /** How far this glance is being handed to its card, 0 to 1 (the bubble's expansion). */
    property real handOff: 0

    /** How wide this glance wants the bubble to be. */
    readonly property real preferredWidth: glance.item ? glance.item.preferredWidth : root.diameter
    /**
     * What this glance weighs when the island shares its bubbles between its two sides:
     * the width it asks for, unless it says otherwise (`balanceWidth`). A glance whose
     * width comes and goes says otherwise, so that the row is not re-dealt each time.
     */
    readonly property real balanceWidth: glance.item
        ? (glance.item.balanceWidth ?? glance.item.preferredWidth) : root.diameter
    /**
     * The elements this glance hands to its expanded card's own `heroItems`, paired by
     * index (the icon, the avatar, the recording's dot and time); empty where it has none.
     */
    readonly property var heroItems: glance.item && glance.item.heroItems ? glance.item.heroItems : []

    height: root.diameter

    /** Padding at a pill's ends: enough to clear the rounded caps. */
    // Inside the island a glance sits between its neighbours, which give it air.
    readonly property real endPadding: root.glanceOnly ? 0 : Math.round(root.diameter * 0.32)
    readonly property color colText: Appearance.colors.colOnLayer0

    /**
     * A lone glyph's size, as a share of the bubble and always even. An odd glyph has no
     * centre in an even circle: it sat half a pixel across, and on a fractional scale a
     * pixel and a half high.
     */
    function glyphSize(share: real): int {
        return 2 * Math.round(root.diameter * share / 2);
    }

    /**
     * A count in the bubble's lower right.
     *
     * The glance is a square and the bubble a circle cut out of it, so a badge anchored
     * to the square's corner sat in the part the circle removes and lost half its
     * number. This one is placed on the circle instead: its outer end cap rests just
     * inside the rim on the diagonal, and a wider count grows inwards from there.
     */
    readonly property var glanceFiles: ({
        media: "MediaGlance.qml", workspaces: "WorkspaceGlance.qml", ai: "AiGlance.qml",
        dictation: "DictationGlance.qml", recording: "RecordingGlance.qml", timer: "TimerGlance.qml",
        mode: "ModeGlance.qml", update: "UpdateGlance.qml", privacy: "PrivacyGlance.qml",
        discordVoice: "DiscordGlance.qml", phoneMirror: "PhoneMirrorGlance.qml", phoneLink: "PhoneLinkGlance.qml",
        shelf: "ShelfGlance.qml", systemTray: "SystemTrayGlance.qml", easyEffects: "EasyEffectsGlance.qml",
        earbuds: "EarbudsGlance.qml", btPhone: "PhoneGlance.qml"
    })

    function loadGlance() {
        const file = root.glanceFiles[root.activityId];
        if (file)
            glance.setSource(Qt.resolvedUrl("glances/" + file), { host: root });
        else
            glance.source = "";
    }
    onActivityIdChanged: root.loadGlance()
    Component.onCompleted: root.loadGlance()

    Loader {
        id: glance
        anchors.fill: parent
        active: root.activityId !== ""
    }
}
