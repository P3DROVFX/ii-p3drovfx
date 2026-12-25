pragma ComponentBehavior: Bound

import QtQuick
import qs
import qs.modules.common
import qs.modules.common.widgets
// Opened by address below: stock Quickshell finds what these folders use only if they are imported.
import qs.modules.ii.dynamicIsland.bubble.glances as GlanceFiles
import qs.modules.ii.dynamicIsland.bubble.stacked.pills as PillFiles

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
 *   phoneLink   a pill: the phone as webcam or microphone, muted or not
 *   phoneMirror a pill: the phone on this screen; in red, its recording's time
 *   event       a pill: the next event's title, the minutes left on its marker and round
 *               the rim
 *   sports      a pill: a live game's crests and score, and the minute
 *   clipboard   a pill: what was just copied, by its kind; a colour is its own swatch
 *   charging    a pill: a bolt and the battery in figures
 *   systemTray  the tray's own chevron, the count of programs in a badge
 *   easyEffects the loaded preset's glyph, dimmed while bypassed; a scroll switches preset
 *   earbuds     the connected headset's glyph inside a ring that is its battery,
 *               error-coloured at 15 % and below
 *   btPhone     the same for a phone connected over Bluetooth
 *   progress    a pill: the running job's glyph in a ring that is its progress, and the
 *               percentage (video render, downloads, file transfers)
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
    /** Drawn by the stacked bubbles: what counts something shows as a pill with a progress rim. */
    property bool stacked: false
    /** Tucked behind the focused bubble: a circle, whatever the glance would rather be. */
    property bool compact: false
    /** The pill's growth while a hold waits, already applied to the glance by its host. */
    property real swell: 1
    /** Which end is the inner one, the island's. */
    property bool toRight: true

    /** Something to say beside the glyph (see BubbleNews), or null. */
    property var news: null
    readonly property bool speaking: (root.news?.text ?? "") !== ""
    /** Kept while it fades out. */
    property string spokenText: ""
    onNewsChanged: {
        // Not `speaking`: this runs before that binding has caught up.
        if ((root.news?.text ?? "") !== "")
            root.spokenText = root.news.text;
    }

    /** How wide this glance wants the bubble to be. */
    readonly property real preferredWidth: root.speaking ? Math.ceil(root.diameter + spoken.width + root.endPadding)
        : glance.item && !root.compact ? glance.item.preferredWidth : root.diameter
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
    /**
     * Full paths from this file, never names joined at runtime: the Quickshell scanner
     * only picks up a `.qml` string it can resolve from here. Joined as "glances/" + name,
     * no glance was scanned, so the types they share from their folder (BatteryRing,
     * CountBadge) were never registered: "BatteryRing is not a type" on stock Quickshell,
     * and the earbuds bubble stayed an empty circle.
     */
    readonly property var glanceFiles: ({
        media: "glances/MediaGlance.qml", workspaces: "glances/WorkspaceGlance.qml", ai: "glances/AiGlance.qml",
        dictation: "glances/DictationGlance.qml", recording: "glances/RecordingGlance.qml", timer: "glances/TimerGlance.qml",
        mode: "glances/ModeGlance.qml", update: "glances/UpdateGlance.qml", privacy: "glances/PrivacyGlance.qml",
        discordVoice: "glances/DiscordGlance.qml", phoneMirror: "glances/PhoneMirrorGlance.qml", phoneLink: "glances/PhoneLinkGlance.qml",
        shelf: "glances/ShelfGlance.qml", systemTray: "glances/SystemTrayGlance.qml", easyEffects: "glances/EasyEffectsGlance.qml",
        earbuds: "glances/EarbudsGlance.qml", btPhone: "glances/PhoneGlance.qml", progress: "glances/ProgressGlance.qml"
    })

    /** Full paths here too, for the same reason. */
    readonly property var pillFiles: ({
        media: "stacked/pills/MediaPill.qml", recording: "stacked/pills/RecordingPill.qml",
        timer: "stacked/pills/TimerPill.qml", progress: "stacked/pills/ProgressPill.qml",
        earbuds: "stacked/pills/DevicePill.qml", btPhone: "stacked/pills/DevicePill.qml",
        ai: "stacked/pills/AgentPill.qml", event: "stacked/pills/EventPill.qml",
        sports: "stacked/pills/SportsPill.qml", clipboard: "stacked/pills/ClipboardPill.qml",
        charging: "stacked/pills/ChargingPill.qml", phoneLink: "stacked/pills/PhoneLinkPill.qml",
        phoneMirror: "stacked/pills/PhoneMirrorPill.qml", privacy: "stacked/pills/PrivacyPill.qml",
        mode: "stacked/pills/ModePill.qml", update: "stacked/pills/UpdatePill.qml",
        phoneCall: "stacked/pills/PhoneCallPill.qml", phoneLive: "stacked/pills/PhoneLivePill.qml"
    })

    function loadGlance() {
        const file = (root.stacked || (!root.glanceOnly && !root.glanceFiles[root.activityId]) ? root.pillFiles[root.activityId] : undefined)
            ?? root.glanceFiles[root.activityId];
        if (file)
            glance.setSource(Qt.resolvedUrl(file), { host: root });
        else
            glance.source = "";
    }
    onActivityIdChanged: root.loadGlance()
    onStackedChanged: root.loadGlance()
    Component.onCompleted: root.loadGlance()

    Loader {
        id: glance
        // A lone glyph stays at the inner end while its bubble speaks; a pill's own rim
        // goes round the words too.
        readonly property bool aside: root.speaking && root.pillFiles[root.activityId] === undefined
        x: glance.aside && !root.toRight ? root.width - root.diameter : 0
        width: glance.aside ? root.diameter : root.width
        height: root.height
        active: root.activityId !== ""
    }

    StyledText {
        id: spoken
        // Held from the inner end, where the glyph is: the width under it is springing.
        x: root.toRight ? root.diameter : root.width - root.diameter - spoken.width
        anchors.verticalCenter: parent.verticalCenter
        width: Math.min(spoken.implicitWidth, Math.round(root.diameter * 6))
        text: root.spokenText
        elide: Text.ElideRight
        maximumLineCount: 1
        font.pixelSize: Appearance.font.pixelSize.small
        font.weight: Font.DemiBold
        color: glance.item?.newsColor ?? (root.news?.failed ? Appearance.m3colors.m3error : root.colText)
        opacity: root.speaking ? 1 : 0
        visible: opacity > 0
        Behavior on opacity {
            animation: Appearance.animation.elementMoveFast.numberAnimation.createObject(spoken)
        }
    }
}
