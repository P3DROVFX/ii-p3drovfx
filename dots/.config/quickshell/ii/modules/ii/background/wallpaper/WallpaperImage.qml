import QtQuick
import QtQuick.Effects
import QtQuick.Shapes
import Quickshell
import Quickshell.Wayland
import Quickshell.Hyprland
import qs
import qs.services
import qs.modules.common
import qs.modules.common.widgets
import qs.modules.common.functions as CF
import qs.modules.ii.background.blur
import qs.modules.ii.background.overview
import qs.modules.common.widgets.widgetCanvas
import qs.modules.ii.background.widgets

Item {
    id: wallpaperImageRoot
    anchors.fill: parent

    // Required inputs
    required property var screen
    required property var overviewController
    required property string wallpaperPath
    property string lockscreenWallpaperPath: ""
    property bool useSeparateLockscreenWallpaper: false
    required property bool wallpaperIsVideo
    required property bool wallpaperSafetyTriggered
    required property real preferredWallpaperScale
    required property real effectiveWallpaperScale
    required property real baseWallpaperScale
    required property int wallpaperWidth
    required property int wallpaperHeight
    required property bool wallpaperSizeKnown
    required property real wallpaperToScreenRatio
    required property real movableXSpace
    required property real movableYSpace
    required property real minSafeScale
    required property bool wallpaperSizeFresh
    property bool allowInitialDecode: false
    readonly property bool startupPictureReady: wallpaper.visible && wallpaper.status === Image.Ready
        || (shellVideoLoader.visible && (shellVideoLoader.item?.hasVideo ?? false))
        || (lockscreenWallpaper.visible && lockscreenWallpaper.status === Image.Ready)
        || (lockscreenVideo.visible && (lockscreenVideo.item?.hasVideo ?? false))
    property int probedRevision: 0
    // `wallpaperIsVideo` means a video painted by another process (mpvpaper);
    // a video the shell plays itself arrives here instead, with the poster
    // frame as `wallpaperPath`, and keeps every image effect.
    property string shellVideoPath: ""
    readonly property bool videoEffectsDisabled: wallpaperIsVideo || Config.options.background.useWallpaperEngine

    // ── This screen's framing (services/WallpaperLayout.qml) ─────────────────
    // The picture is drawn into `framedContent`, an Item laid out inside the
    // plane by WallpaperFraming.layout(): zoomed, moved and turned the way the
    // screen asked, and always covering the plane - so every effect below that
    // samples the plane (blurs, the lock's treatments, Edit Mode's card) gets
    // the framed picture, and the plane's own guarantees (parallax room, the
    // lock's zoom-out) hold unchanged. Untouched, the layout is exactly the
    // plane and nothing moves.
    //
    // `wallpaperWidth`/`wallpaperHeight` are the PLANE's proportions as the
    // surface decided them (the picture's own, or the screen's once framed);
    // `fileWidth`/`fileHeight` are the picture's real pixel size.
    property int fileWidth: wallpaperWidth
    property int fileHeight: wallpaperHeight
    // The file the framings are keyed by (the video itself for a video, not
    // its poster frame).
    property string framingKey: ""
    readonly property string screenName: screen ? screen.name : ""
    // The lock's look on THIS screen: the real lock everywhere, Edit Mode's
    // preview only on the screen being edited (GlobalStates.lockLookFor).
    readonly property bool lockLook: GlobalStates.lockLookFor(wallpaperImageRoot.screenName)
    // The numeral lock styles keep the wallpaper as it is (Recorte paints over it, Relógio has its
    // own veil). Relógio borrows the blur alone, while a password is typed or was just refused.
    readonly property bool lockBlurLook: !Config.numeralLockLayout ? wallpaperImageRoot.lockLook
        : GlobalStates.screenLocked && (GlobalStates.screenLockContainsCharacters || GlobalStates.lockFailureShown)
            && !GlobalStates.oledSaverMonitors.includes(wallpaperImageRoot.screenName)
    // Follows the picture actually on the plane, not the config: a new
    // wallpaper's framing lands with the new picture instead of re-cropping
    // the old one for the moment before the crossfade starts.
    property string committedFramingKey: ""
    readonly property var framing: WallpaperLayout.framingFor(wallpaperImageRoot.screenName, wallpaperImageRoot.committedFramingKey)
    readonly property real framingAngle: WallpaperLayout.angleFor(wallpaperImageRoot.screenName, wallpaperImageRoot.committedFramingKey)
    // 0 covers the plane, 1 shows the picture at its own size (continuous while
    // the switch animates).
    readonly property real framingCentering: WallpaperLayout.centeringFor(wallpaperImageRoot.screenName, wallpaperImageRoot.committedFramingKey)
    // The picture's size in logical pixels: what the centred fit draws it at
    // when it fits the plane. Covering only reads its proportions.
    readonly property real logicalFileWidth: wallpaperImageRoot.fileWidth / wallpaperImageRoot.devicePixelRatio
    readonly property real logicalFileHeight: wallpaperImageRoot.fileHeight / wallpaperImageRoot.devicePixelRatio
    // The backdrop of whatever the centred picture leaves uncovered.
    readonly property color centeredBackdrop: Config.options.background.centeredBackground ?? "#000000"
    // Read by the surface: a framed plane takes the screen's proportions.
    readonly property bool framed: !CF.WallpaperFraming.isIdentity(wallpaperImageRoot.framing)
        || Math.abs(wallpaperImageRoot.framingAngle % 360) > 0.001
        || wallpaperImageRoot.framingCentering > 0.001
    readonly property var savedFraming: WallpaperLayout.savedFramingFor(wallpaperImageRoot.screenName, wallpaperImageRoot.framingKey)

    // The poster on the plane is still another video's (BackgroundRoot.videoPosterPending).
    property bool shellVideoPosterPending: false
    // The video comes in over its own poster, once the change of wallpaper has played to it:
    // shown as soon as it had a frame, its fade covered whatever transition was chosen.
    readonly property bool shellVideoRevealed: wallpaperPath === ""
        || (!shellVideoPosterPending && committedWallpaperSource === stableWallpaperSource && !wallpaper.transitioning)

    // A fullscreen window hides the plane: freeze the frame there instead of
    // decoding video nobody sees. Not a maximized one (fullscreen 1): the wallpaper
    // shows through it and around it.
    readonly property bool shellVideoCovered: {
        const name = screen?.name ?? "";
        if (HyprlandData.monitorHasFullscreenWindow(name))
            return true;
        const workspaceId = HyprlandData.monitors.find(m => m?.name === name)?.activeWorkspace?.id;
        return HyprlandData.windowList.some(w => w?.workspace?.id === workspaceId && (w.fullscreen ?? 0) >= 2);
    }
    // The overview designs and the lock blur sit on layers (shadow, mask, color
    // adjustment, blur) that a still wallpaper renders once and caches. A playing
    // video invalidates them every frame, so the full-screen effect passes ran
    // 30 times a second right through the overview zoom: freeze the frame while
    // those effects are on. Under zoom, dim and blur it reads the same. Edit
    // Mode's shrink is the same case (per monitor: `editProgress` is 0 on every
    // screen the mode is not on, and ramps through the enter/exit animation).
    readonly property bool shellVideoEffectsBusy: overviewAnimationVisible
        || editProgress > 0.001
    // The playing surface while the plane shows the video as it is. Null as soon as
    // an effect treats the plane, since the treatment has to be captured with it.
    readonly property Item plainShellVideo: shellVideoLoader.opacity === 1
        && shellVideoLoader.item?.backendName === "plugin"
        && !shellVideoEffectsBusy && !lockLook && !lockAnimationActive
        && !windowBlur.desiredBlurActive && !materialShapeDirectMask
        && !overviewController.useColorAdjustments
        ? shellVideoLoader.item.surface : null
    // The lock's blur or the unlock ripple is still leaving: the plane does not look like
    // the bare picture yet, for whoever paints that picture over it (DepthCutoutLayer).
    property bool unlockRippleActive: false
    readonly property bool lockTreatmentLeaving: !lockLook
        && (unlockRippleActive || lockBlur.blurProgress > 0 || backingLockBlur.blurProgress > 0)
    // Changes whenever the plane moves over the screen.
    readonly property var planeMotion: [parallaxTranslate.x, parallaxTranslate.y, wallpaperContent.contentScale,
        wallpaperContent.width, wallpaperContent.height]
    // On the lock screen the user decides (background.videoPauseOnLock). Playing
    // under the lock blur redraws the blur every frame; the setting says so.
    readonly property bool shellVideoPlaying: visible && !mediaModeOpen
        && !shellVideoEffectsBusy
        && !(GlobalStates.oledSaverMonitors ?? []).includes(screen?.name ?? "")
        && (wallpaperImageRoot.lockLook
            ? !lockscreenWallpaper.isActive && !(Config.options.background.videoPauseOnLock ?? true)
            : !shellVideoCovered && !((Config.options.background.videoPauseWhenWindowsOpen ?? false) && hasWindowsInActiveWorkspace))

    // Latched once the wallpaper has been shown at least once. Switching to a
    // preset whose wallpaper has different pixel dimensions changes the decode
    // `sourceSize`, which makes the displayed Image re-decode and briefly report
    // status Loading. Without this latch the opacity gate below would blank the
    // whole wallpaper for that instant — the flicker seen when switching between
    // presets with differently sized wallpapers. TransitionImage already keeps
    // the previous frame on screen while the new one decodes, so once anything
    // has been shown we never need to hide again except under work-safety.
    property bool wallpaperEverReady: false

    // When the wallpaper changes, its new pixel dimensions change the centred
    // parallax offset, and the 450ms parallax Behavior animates that shift as a
    // slide — the wallpaper visibly drifts (e.g. top → bottom → centre) before
    // settling on a preset switch. Snap the re-centring while a switch settles;
    // ordinary parallax (workspace / cursor) keeps its animation.
    property bool wallpaperSettling: false
    // The file rewritten in place (Edit Mode's quarter turns are written into
    // it): the same path, a new picture - handled as a change of wallpaper.
    readonly property int wallpaperRevision: WallpaperLayout.revisionOf(wallpaperPath)
    onWallpaperRevisionChanged: _beginWallpaperChange()
    onWallpaperPathChanged: _beginWallpaperChange()
    // Pin the outgoing picture BEFORE any preset config keys (parallax,
    // wallpaperFraming, wallpaperPath) land so changing parallax/framing ahead
    // of wallpaperPath never zooms or shifts the outgoing wallpaper before the
    // transition starts. Also keep wallpaperSettling active across the entire
    // preset hold instead of letting the 700ms timer expire mid-hold.
    Connections {
        target: GlobalStates
        function onPresetHoldMotionChanged() {
            if (GlobalStates.presetHoldMotion) {
                wallpaper.pinOutgoing();
                wallpaperImageRoot.wallpaperSettling = true;
                wallpaperSettleTimer.stop();
            } else {
                wallpaperSettleTimer.restart();
                if (wallpaperImageRoot.committedWallpaperSource === wallpaperImageRoot.stableWallpaperSource
                        && !wallpaper.transitioning) {
                    wallpaper.releasePins();
                }
            }
        }
    }

    function _beginWallpaperChange() {
        // The plane is about to take the new file's proportions (as soon as its
        // size probe answers), well before the new picture decodes: hold the
        // picture on screen where it is until the transition replaces it.
        wallpaper.pinOutgoing();
        wallpaperImageRoot.wallpaperSettling = true;
        wallpaperImageRoot.backingBlurFrozen = false;
        if (GlobalStates.presetHoldMotion)
            wallpaperSettleTimer.stop();
        else
            wallpaperSettleTimer.restart();
    }
    Timer {
        id: wallpaperSettleTimer
        interval: 700
        repeat: false
        onTriggered: {
            if (GlobalStates.presetHoldMotion || wallpaper.transitioning) {
                restart();
                return;
            }
            wallpaperImageRoot.wallpaperSettling = false;
        }
    }

    // A config reload (as a preset merges) momentarily resets nested config
    // objects, which can flip wallpaperSafetyTriggered / wallpaperIsVideo true
    // for a single frame and drive the wallpaper source to "" — the blank flash
    // seen the instant a preset is clicked, before the new wallpaper even loads.
    // Debounce the empty state: a non-empty source applies immediately (normal
    // crossfade), but "" only lands if it persists, so a one-frame transient
    // never reaches the crossfade. A genuine work-safety clear still blanks
    // after the short delay.
    // `?r=N` once the file has been rewritten: a new decode, not the cached one.
    readonly property string rawWallpaperSource: wallpaperSafetyTriggered ? "" : WallpaperLayout.revisionSource(wallpaperPath)
    // Never a live binding to rawWallpaperSource: only _syncWallpaperSource writes
    // it, so a transient "" cannot slip through before the handler debounces it.
    property string stableWallpaperSource: ""
    function _syncWallpaperSource() {
        if (rawWallpaperSource !== "") {
            wallpaperClearTimer.stop();
            wallpaperImageRoot.stableWallpaperSource = rawWallpaperSource;
        } else {
            wallpaperClearTimer.restart();
        }
    }
    onRawWallpaperSourceChanged: _syncWallpaperSource()
    Timer {
        id: wallpaperClearTimer
        interval: 250
        repeat: false
        onTriggered: if (wallpaperImageRoot.rawWallpaperSource === "")
            wallpaperImageRoot.stableWallpaperSource = "";
    }

    // decodeSizeFor() depends on the plane size, which settles through several
    // values in the same frame when a preset switch changes the wallpaper, its
    // pixel dimensions and its zoom at once — and one of those intermediates is
    // momentarily 0x0. Bound straight to sourceSize, each value re-decodes the
    // Image and the 0x0 decodes to a blank texture, so the wallpaper goes black
    // for the length of the decode: the flicker on preset switch. Hold the
    // decode size and commit it once the burst settles (never an empty size), so
    // the shown wallpaper decodes once and never blanks.
    //
    // The cap is unconditional: a file larger than the plane costs RAM twice
    // (decoded RGBA plus GPU texture, +33% more with mipmaps) for pixels the
    // plane can never show. decodeSizeFor never upscales (a file at or below
    // the plane decodes native), so this only fires on oversized files. The
    // `scaleLargeWallpapers` toggle stays the opt-in for the reduced render
    // targets below; the decode cap is not part of that trade anymore.
    //
    // The size the picture is decoded for is the size it is DRAWN at, which a
    // framing changes: the stored framing (not the live preview, which would
    // re-decode on every frame of a drag) laid out in the plane it gets once
    // framed. Untouched, that plane and that layout are `wallpaperContent`
    // itself, so the decode is the one it always was.
    readonly property bool savedFramed: !CF.WallpaperFraming.isIdentity(wallpaperImageRoot.savedFraming)
    readonly property var decodeFrame: {
        const sw = screen ? screen.width : 0;
        const sh = screen ? screen.height : 0;
        const fw = wallpaperImageRoot.fileWidth;
        const fh = wallpaperImageRoot.fileHeight;
        const lw = wallpaperImageRoot.logicalFileWidth;
        const lh = wallpaperImageRoot.logicalFileHeight;
        if (!(sw > 0) || !(sh > 0) || !(fw > 0) || !(fh > 0))
            return { "width": wallpaperContent.width, "height": wallpaperContent.height };
        const base = baseWallpaperScale > 0 ? baseWallpaperScale : 1;
        if (!wallpaperImageRoot.savedFramed) {
            const ratio = Math.min(fw / sw, fh / sh);
            return { "width": fw / ratio * base, "height": fh / ratio * base };
        }
        return CF.WallpaperFraming.layout(sw * base, sh * base, lw, lh, wallpaperImageRoot.savedFraming);
    }
    readonly property size rawDecodeSize: (wallpaperSizeFresh || !allowInitialDecode)
        ? decodeSizeFor(decodeFrame.width, decodeFrame.height)
        : Qt.size(Math.ceil((screen?.width ?? 1920) * devicePixelRatio), Math.ceil((screen?.height ?? 1080) * devicePixelRatio))
    property size stableDecodeSize: Qt.size(-1, -1)
    // A stored zoom or turn changed the size the picture on the plane wants;
    // the next settled decode size re-decodes it (TransitionImage.refreshDecode).
    property bool framingRedecodePending: false
    readonly property string savedFramingScaleKey: wallpaperImageRoot.savedFraming.zoom.toFixed(3)
        + "/" + String(wallpaperImageRoot.savedFraming.rotation)
        + "/" + String(wallpaperImageRoot.savedFraming.centered)
    onSavedFramingScaleKeyChanged: wallpaperImageRoot.framingRedecodePending = true
    // Settles with the debounce below. TransitionImage freezes the decode at
    // source-set and never re-decodes, so the source is only committed to the
    // plane once this flag is true — otherwise the frozen size would be the
    // PREVIOUS wallpaper's (native on boot, wrong after a preset switch).
    property bool decodeSizeSettled: false
    function _commitDecodeSize() {
        const s = wallpaperImageRoot.rawDecodeSize;
        if (s.width !== 0 && s.height !== 0)
            wallpaperImageRoot.stableDecodeSize = s;
        wallpaperImageRoot.decodeSizeSettled = true;
        // Only for the picture already on the plane: a new one is decoded at
        // this size anyway when it is committed.
        if (wallpaperImageRoot.framingRedecodePending
                && wallpaperImageRoot.committedWallpaperSource !== ""
                && wallpaperImageRoot.committedWallpaperSource === wallpaperImageRoot.stableWallpaperSource
                && wallpaperImageRoot.wallpaperSizeFresh) {
            _refreshVisibleDecode();
        }
    }
    function _refreshVisibleDecode() {
        if (!framingRedecodePending || !decodeGeometryFresh || wallpaper.status !== Image.Ready)
            return;
        framingRedecodePending = false;
        wallpaper.refreshDecode();
    }

    onAllowInitialDecodeChanged: {
        if (allowInitialDecode) {
            _commitDecodeSize();
            _commitCommittedSource();
        }
    }
    onRawDecodeSizeChanged: {
        decodeSizeSettled = false;
        decodeSizeDebounce.restart();
    }
    Timer {
        id: decodeSizeDebounce
        interval: 140
        repeat: false
        onTriggered: wallpaperImageRoot._commitDecodeSize()
    }

    // Whether the decode geometry describes the wallpaper that is about to be
    // shown: the size probe answered for the current path (or its fallback
    // fired) AND the committed decode size reflects those dimensions.
    readonly property bool decodeGeometryFresh: wallpaperSizeFresh && decodeSizeSettled
    // Written imperatively, never a binding: while the geometry is stale the
    // source holds at the CURRENT value, so the wallpaper already on screen
    // stays there until the new file's probe has answered — the same wait the
    // crossfade already does for the decode, without a black gap.
    property string committedWallpaperSource: ""
    function _commitCommittedSource() {
        const firstPicture = allowInitialDecode && committedWallpaperSource === "" && !wallpaperEverReady;
        if (!decodeGeometryFresh && !(firstPicture && decodeSizeSettled))
            return;
        // A file rewritten in place: its new dimensions are not known until
        // the probe has answered for this revision. Read through the function,
        // not wallpaperRevision - in the cascade of a revision bump this can run
        // before that binding has been re-evaluated.
        if (WallpaperLayout.revisionOf(wallpaperPath) !== probedRevision)
            return;
        // The framing goes with the picture: set first, so the new picture's
        // first frame is already laid out its own way.
        committedFramingKey = framingKey;
        if (committedWallpaperSource === stableWallpaperSource)
            return;
        framingRedecodePending = firstPicture;
        // The same file rewritten (a quarter turn written into it) looks
        // exactly like the turned picture on screen: swap without a transition.
        wallpaper.quietChange = committedWallpaperSource !== ""
            && _bareSource(committedWallpaperSource) === _bareSource(stableWallpaperSource);
        committedWallpaperSource = stableWallpaperSource;
    }
    onStableWallpaperSourceChanged: _commitCommittedSource()
    onDecodeGeometryFreshChanged: _commitCommittedSource()
    onProbedRevisionChanged: _commitCommittedSource()
    function _bareSource(source) {
        const s = WallpaperLayout.cleanPath(source);
        const q = s.indexOf("?r=");
        return q >= 0 ? s.substring(0, q) : s;
    }
    // Deferred: the key and the path change on the same config write, in an
    // order nobody promises, and the path's change is what marks the geometry
    // stale. A beat later the gate above knows whether a new picture is coming.
    onFramingKeyChanged: Qt.callLater(wallpaperImageRoot._commitCommittedSource)

    Component.onCompleted: {
        _syncWallpaperSource();
        _commitDecodeSize();
        _commitCommittedSource();
    }

    // The committed decode no longer matches the file's native pixel count, so
    // mipmaps lose their purpose (they only pay off when the texture is heavily
    // minified) and would keep costing +33% of the texture. Evaluate the flag
    // from the committed size; TransitionImage freezes it per image at
    // source-set, so the value is always settled before a decode begins.
    readonly property bool decodeCapped: stableDecodeSize.width > 0

    required property real parallaxX
    required property real parallaxY
    property real effectiveValueX: 0.5
    property real effectiveValueY: 0.5
    required property real scaleValue
    required property real scaleOriginX
    required property real scaleOriginY
    required property real scaleProgress
    property bool legacyGnomeZoomedOut: false
    // Edit Mode's shrink of the whole plane; the identity outside the mode.
    property matrix4x4 editMatrix: Qt.matrix4x4(1, 0, 0, 0, 0, 1, 0, 0, 0, 0, 1, 0, 0, 0, 0, 1)
    // Edit Mode's per-monitor progress, handed in by the surface that owns this
    // plane. Zero on every screen the mode is not on, so a second monitor's
    // wallpaper never follows a shrink it does not have.
    property real editProgress: 0

    // Smoothly center parallax during overview opening to ensure zoom-out presets
    // never expose black screen edges at extreme workspace positions, and during
    // Edit Mode's shrink so the wallpaper and the widgets arrive as one desktop.
    //
    // The mode term is a ramp on `editProgress`, not a gate on the `editMode`
    // boolean, for two reasons. The boolean is global while only one screen
    // shrinks, so keying on it would centre every monitor's wallpaper and slide
    // each of them on its own 450ms Behavior clock; the widgets already ramp on
    // the per-monitor scalar (BackgroundWidgetsWindow.widgetsParallaxOffset) and
    // the two layers must not disagree inside one card. And the boolean flips
    // instantly on the way out, which is the other half of the race.
    //
    // The blend order is not cosmetic: the overview term already multiplies by
    // `progress`, so applying the mode's factor afterwards is what keeps the two
    // independent - during the overview the mode is closed (factor 1, expression
    // unchanged byte for byte), during the mode no overview is open.
    readonly property real editParallaxFactor: 1.0 - editProgress
    readonly property real effectiveParallaxX: {
        if (videoEffectsDisabled || !overviewController.useWallpaperParallax)
            return wallpaperPlanes.centeredX;
        const raw = (overviewController && overviewController.progress > 0.001)
            ? parallaxX + (wallpaperPlanes.centeredX - parallaxX) * overviewController.progress
            : parallaxX;
        const shown = raw + (wallpaperPlanes.centeredX - raw) * scrollingOverviewProgress;
        return wallpaperPlanes.centeredX + (shown - wallpaperPlanes.centeredX) * editParallaxFactor;
    }
    readonly property real effectiveParallaxY: {
        if (videoEffectsDisabled || !overviewController.useWallpaperParallax)
            return wallpaperPlanes.centeredY;
        const raw = (overviewController && overviewController.progress > 0.001)
            ? parallaxY + (wallpaperPlanes.centeredY - parallaxY) * overviewController.progress
            : parallaxY;
        const shown = raw + (wallpaperPlanes.centeredY - raw) * scrollingOverviewProgress;
        return wallpaperPlanes.centeredY + (shown - wallpaperPlanes.centeredY) * editParallaxFactor;
    }

    required property bool anyWidgetIsDragging
    required property bool mediaModeOpen
    property bool lockAnimationActive: false
    required property bool hasWindowsInActiveWorkspace

    // The quality switch is also the opt-in for the reduced wallpaper render
    // targets.  With it off, keep the original full-resolution composition so
    // the wallpaper never goes through the cached low-resolution path.
    readonly property bool reduceVramUsage: Config.options.background.scaleLargeWallpapers === true

    // Output aliases
    property alias wallpaperItem: wallpaper
    property alias clipRectItem: centralWallpaperClipRect
    // The plane as it looks at rest, for Edit Mode's backdrop: sampled in its own coordinates,
    // so the sample stays full-screen while the plane itself is transformed into the card.
    readonly property alias wallpaperPlanesItem: wallpaperPlanes
    // The depth cutout (background/depth/DepthCutoutLayer.qml) draws the
    // subject in the widgets window and has to land on these exact pixels: it
    // reads the plane's live geometry - the animated parallax included - from
    // these items instead of recomputing it. Numbers only; nothing is
    // reparented across the two windows.
    readonly property alias depthContentItem: wallpaperContent
    // The menu scales the entire widgets window, including the cutout and
    // parallax copy. A folder only moves the wallpaper and its depth layers.
    readonly property var widgetMenuZoom: zoomWidgets ? menuZoom : null
    readonly property var depthMenuZoom: zoomWidgets ? null : menuZoom
    readonly property alias depthParallaxTranslate: parallaxTranslate
    readonly property alias depthFramedItem: framedContent

    // ── Decode cap ────────────────────────────────────────────────────────────
    // A wallpaper larger than the plane it is drawn on costs RAM twice (decoded QImage plus GPU
    // texture) for detail no pixel can show. Cap the decode at the plane's device-pixel size with
    // headroom for every transform that can magnify it: the overview zoom presets (1.15 worst
    // case), the Gnome-like opening ratio (1.04) and the lock animation, which drives the plane
    // back to scale 1.0 and so only magnifies if the base scale is below 1.
    //
    // The cap is expressed as pre-scaled *file* dimensions rather than the plane box: sourceSize
    // fits the image inside the box preserving aspect, so with fillMode PreserveAspectCrop a box
    // of a different aspect ratio would decode too small and be upscaled to cover.
    // The window's DPR is the scale its buffer is actually rendered at. ShellScreen.devicePixelRatio
    // reports the integer-rounded wl_output scale (2 on a 1.5x monitor), which over-decodes by 33%
    // on every fractionally scaled setup. Only fall back to the screen before the window exists.
    readonly property real devicePixelRatio: {
        const w = (QsWindow.window as QsWindow)?.devicePixelRatio ?? 0;
        if (w > 0)
            return Math.max(1, w);
        return Math.max(1, screen && screen.devicePixelRatio ? screen.devicePixelRatio : 1);
    }

    // Every transform that can scale the plane *up*, at its end value - the animated values
    // themselves must stay out of this, or the image would be re-decoded mid-animation.
    //   - the legacy zoom-out presets (fixed 1.15 for style 2, otherwise bounded by the coverage
    //     scale the overview needs),
    //   - the modern overview preset's end scale (camera-push is the largest at 1.09),
    //   - the Gnome-like opening ratio on this item,
    //   - the lock animation, which drives the plane to scale 1.0 and so only magnifies when the
    //     base scale is under 1.
    readonly property real magnificationHeadroom: {
        let headroom = Math.max(1, minSafeScale);
        if (Config.options.background.zoomOutStyle === 2)
            headroom = Math.max(headroom, 1.15);
        if (overviewController && overviewController.safeTargetScale)
            headroom = Math.max(headroom, overviewController.safeTargetScale);
        if (isGnomeLikeOverview)
            headroom *= Math.max(defaultRatio, zoomedRatio);
        if (baseWallpaperScale > 0)
            headroom *= Math.max(1, 1 / baseWallpaperScale);
        return headroom;
    }

    function decodeSizeFor(planeWidth, planeHeight) {
        // Native decode until the probe reports real file dimensions.
        // The picture's own pixels, not the plane's proportions: a framed
        // plane is screen-shaped while the file keeps its own shape.
        const fileW = wallpaperImageRoot.fileWidth;
        const fileH = wallpaperImageRoot.fileHeight;
        if (fileW <= 0 || fileH <= 0 || planeWidth <= 0 || planeHeight <= 0)
            return Qt.size(-1, -1);
        const targetW = planeWidth * devicePixelRatio * magnificationHeadroom;
        const targetH = planeHeight * devicePixelRatio * magnificationHeadroom;
        const coverScale = Math.max(targetW / fileW, targetH / fileH);
        if (coverScale >= 1)
            return Qt.size(-1, -1);
        return Qt.size(Math.ceil(fileW * coverScale), Math.ceil(fileH * coverScale));
    }

    // Calculations
    readonly property bool overviewOpen: GlobalStates.classicOverviewOpen
    readonly property bool overviewBackgroundActive: overviewController && overviewController.active
    readonly property bool overviewAnimationVisible: overviewController && (overviewController.active || overviewController.progress > 0.001)
    readonly property bool materialShapeActive: overviewController.isMaterialShape && overviewAnimationVisible
    readonly property bool materialShapeShadowActive: materialShapeActive && (Config.options.background.materialShapeShadow === true)
    readonly property bool materialShapeDirectMask: overviewController.isMaterialShape && Config.options.background.materialShapeShadow !== true
    readonly property real overviewCoverScale: overviewController.overviewCoverScale
    readonly property bool isGnomeLikeOverview: overviewController.isGnomeLike

    // The blur effects below capture this subtree into a texture once, when their Loader
    // activates, and keep that texture until the Loader is torn down again. Capturing before the
    // plane has its final size and the image has decoded is what leaves the wallpaper split into a
    // blurred and a sharp band until a workspace switch or an unlock rebuilds the effect.
    readonly property bool wallpaperSourceReady: wallpaperSizeKnown && wallpaper.status === Image.Ready

    // Keep the legacy opening scale available for Gnome-like while the modern
    // presets remain driven exclusively by OverviewBackgroundController.
    readonly property bool isScrollingLayout: GlobalStates.scrollingLayoutActive
    readonly property bool zoomInStyle: !videoEffectsDisabled && Config.options.overview.scrollingStyle.zoomStyle === "in"
    readonly property bool showOpeningAnimation: Config.options.overview.showOpeningAnimation && Config.options.overview.animationStyle !== "none"
    readonly property var zoomLevels: ({
        "in": { default: 1.04, zoomed: 1 },
        "out": { default: 1, zoomed: 1.01 }
    })
    readonly property real defaultRatio: zoomInStyle ? zoomLevels.in.default : zoomLevels.out.default
    readonly property real zoomedRatio: zoomInStyle ? zoomLevels.in.zoomed : zoomLevels.out.zoomed

    // On the scrolling layouts the scrolloverview plugin draws the overview over
    // this layer as-is, and the overview controller stays idle. Opening it eases
    // the wallpaper back to 100% (the plane at screen size, centred), the same
    // zoom out the lock does. The old legacy ratio here zoomed in by 1% instead.
    readonly property bool scrollingOverviewZoomOut: !videoEffectsDisabled && showOpeningAnimation
        && overviewOpen && isScrollingLayout && !GlobalStates.screenLocked
    property real scrollingOverviewProgress: scrollingOverviewZoomOut ? 1 : 0
    Behavior on scrollingOverviewProgress {
        animation: Appearance.animation.elementMove.numberAnimation.createObject(wallpaperImageRoot)
    }

    // The bar and dock reuse this menu. Only the desktop that opened it retreats.
    property bool desktopGroupOpen: false
    readonly property bool desktopMenuShown: GlobalStates.desktopMenuOpen && !GlobalStates.desktopMenuClosing
        && GlobalStates.desktopMenuOrigin === "desktop" && GlobalStates.desktopMenuScreenName === screenName
    readonly property bool desktopZoomActive: (desktopMenuShown || desktopGroupOpen)
        && !Appearance.reducedMotion && !videoEffectsDisabled && !lockLook && !mediaModeOpen
        && !overviewAnimationVisible && !scrollingOverviewZoomOut && editProgress <= 0
    // Keep the owner through the return animation, after the menu is gone.
    property bool zoomWidgets: false
    onDesktopZoomActiveChanged: if (desktopZoomActive) zoomWidgets = desktopMenuShown
    property real desktopZoomProgress: desktopZoomActive ? 1 : 0
    Behavior on desktopZoomProgress {
        enabled: !Appearance.reducedMotion
        NumberAnimation {
            // Let the wallpaper settle independently of the shorter menu motion.
            duration: Math.round((wallpaperImageRoot.desktopZoomActive ? 620 : 560) * Appearance.animMultiplier)
            easing.type: Easing.BezierSpline
            easing.bezierCurve: [0.24, 0, 0.20, 1, 1, 1]
        }
    }

    // The overview controller owns the only background scale animation. Keeping
    // this item at unit scale prevents a legacy scale from multiplying it.
    scale: isGnomeLikeOverview && !isScrollingLayout ? defaultRatio : 1.0
    opacity: mediaModeOpen ? 0 : 1

    Behavior on opacity {
        animation: Appearance.animation.elementMoveFast.numberAnimation.createObject(wallpaperImageRoot)
    }

    readonly property bool isOverviewAlwaysActive: Config.options.background.useBackgroundOverviewAlways ?? false

    // Freeze the backing blur into a static GPU texture once settled
    readonly property bool shouldFreezeBackingBlur: (wallpaperImageRoot.overviewController.isGnomeLike || wallpaperImageRoot.isOverviewAlwaysActive)
        && !wallpaperImageRoot.videoEffectsDisabled
    property bool backingBlurFrozen: false
    Timer {
        id: backingBlurFreezeTimer
        interval: 350
        repeat: false
        onTriggered: {
            if (!wallpaperImageRoot.shouldFreezeBackingBlur || wallpaperImageRoot.wallpaperSettling)
                return;
            if (overviewBackingImage.status !== Image.Ready || overviewBackingImage.transitioning)
                return;
            wallpaperImageRoot.backingBlurFrozen = true;
            // A non-live source only grabs when asked: flipping `live` while it is hidden (overview
            // closed) keeps the previous wallpaper's texture. The grab lands on the next shown frame.
            frozenBackingBlurSource.scheduleUpdate();
        }
    }
    function _requestBackingBlurFreeze() {
        wallpaperImageRoot.backingBlurFrozen = false;
        if (wallpaperImageRoot.shouldFreezeBackingBlur) {
            backingBlurFreezeTimer.restart();
        }
    }
    onWallpaperSettlingChanged: {
        if (!wallpaperSettling)
            _requestBackingBlurFreeze();
    }
    Connections {
        target: overviewBackingImage
        function onStatusChanged() {
            if (overviewBackingImage.status === Image.Ready)
                wallpaperImageRoot._requestBackingBlurFreeze();
        }
        function onTransitioningChanged() {
            if (!overviewBackingImage.transitioning)
                wallpaperImageRoot._requestBackingBlurFreeze();
        }
    }
    Connections {
        target: wallpaperImageRoot.overviewController
        function onEffectiveStyleChanged() { wallpaperImageRoot._requestBackingBlurFreeze(); }
    }
    Connections {
        target: Config.options.background
        function onUseBackgroundOverviewAlwaysChanged() { wallpaperImageRoot._requestBackingBlurFreeze(); }
    }

    // --- Overview backing (only styles that need exposed area fill) ---
    TransitionImage {
        id: overviewBackingImage
        anchors.fill: parent
        // Keep the small backing decoded for the selected preset. Clearing it
        // on close made Card Lift decode/crossfade again during the next search.
        imageSource: wallpaperImageRoot.overviewController.useBackingImage && !wallpaperSafetyTriggered ? wallpaperPath : ""
        animated: Config.options.background.animateWallpaperChanges
        fillMode: Image.PreserveAspectCrop
        // Only once the plane has shown its picture: this backing is decoded at 1/8 of the
        // screen and decodes first, so at login it was the whole wallpaper, pixelated,
        // until the full-size decode landed on top of it.
        visible: (wallpaperImageRoot.overviewController.isGnomeLike
            ? !wallpaperSafetyTriggered
            : wallpaperImageRoot.overviewController.useBackingImage && wallpaperImageRoot.overviewAnimationVisible && !wallpaperSafetyTriggered)
            && !wallpaperIsVideo && !Config.options.background.useWallpaperEngine
            && wallpaperImageRoot.wallpaperEverReady
        opacity: 1.0
        mipmap: false
        antialiasing: false
        // A blurred backing never needs the native wallpaper detail. Keep this
        // input compact even when the quality toggle is off: the visible
        // wallpaper below still follows the native-resolution path, while the
        // fullscreen blur avoids a huge source texture that can be uploaded in
        // mismatched tiles and appear as moving quadrants during overview.
        sourceSize: wallpaperImageRoot.overviewController.useBackingBlur
            ? Qt.size(screen.width > 0 ? Math.max(1, Math.round(screen.width / 8)) : 240,
                     screen.height > 0 ? Math.max(1, Math.round(screen.height / 8)) : 135)
            : (wallpaperImageRoot.reduceVramUsage
                ? Qt.size(screen.width > 0 ? Math.round(screen.width * preferredWallpaperScale) : 1920,
                          screen.height > 0 ? Math.round(screen.height * preferredWallpaperScale) : 1080)
                : Qt.size(-1, -1))
        lockAnimationActive: wallpaperImageRoot.lockAnimationActive
        // The blur input above is always compact, so its crop stays in a small
        // texture instead of a fullscreen proxy. The extra render-target cache
        // remains disabled when native wallpaper quality is selected.
        layer.enabled: wallpaperImageRoot.reduceVramUsage && overviewBackingBlurLoader.active
        layer.textureSize: wallpaperImageRoot.reduceVramUsage
            ? Qt.size(Math.max(1, Math.ceil(width / 4)), Math.max(1, Math.ceil(height / 4)))
            : Qt.size(0, 0)
        layer.smooth: true
    }

    Loader {
        id: overviewBackingBlurLoader
        anchors.fill: overviewBackingImage
        // Cache the final blur as well as its input. Gnome's blur is static;
        // Card Lift changes it per frame, but now renders only 1/16 the pixels.
        layer.enabled: (wallpaperImageRoot.reduceVramUsage || wallpaperImageRoot.shouldFreezeBackingBlur) && active
        layer.textureSize: (wallpaperImageRoot.reduceVramUsage || wallpaperImageRoot.shouldFreezeBackingBlur)
            ? Qt.size(Math.max(1, Math.ceil(width / 4)), Math.max(1, Math.ceil(height / 4)))
            : Qt.size(0, 0)
        layer.smooth: true
        // The backing must survive until the closing zoom covers it again.
        // Gating Gnome on active alone destroyed its blur on the first close frame.
        //
        // Built once for the selected preset and only hidden between overviews.
        // Gating `active` on the animation created the MultiEffect (and its blur
        // passes) in the first frame of every open, and after a while idle that
        // landed on a cold texture cache as well - the stall on the first search
        // after a pause. Hidden, it renders nothing; the frozen copy below keeps
        // the last result without re-running the blur.
        active: wallpaperImageRoot.overviewController.useBackingBlur
            && !wallpaperImageRoot.videoEffectsDisabled
        visible: wallpaperImageRoot.overviewAnimationVisible
        sourceComponent: MultiEffect {
            anchors.fill: parent
            source: overviewBackingImage
            // This plane fills the monitor; blur padding outside it is wasted.
            autoPaddingEnabled: false
            blurEnabled: true
            blurMax: 75
            blur: wallpaperImageRoot.overviewController.isGnomeLike ? 0.7 : wallpaperImageRoot.overviewController.blurAmount

            Rectangle {
                anchors.fill: parent
                color: wallpaperImageRoot.overviewController.isGnomeLike ? "#000000" : Appearance.colors.colLayer0
                opacity: wallpaperImageRoot.overviewController.isGnomeLike
                    ? 0.24
                    : wallpaperImageRoot.overviewController.dimAmount
            }
        }
    }

    ShaderEffectSource {
        id: frozenBackingBlurSource
        anchors.fill: overviewBackingBlurLoader
        sourceItem: overviewBackingBlurLoader
        hideSource: wallpaperImageRoot.backingBlurFrozen ?? false
        visible: (wallpaperImageRoot.backingBlurFrozen ?? false) && wallpaperImageRoot.overviewAnimationVisible
        live: !(wallpaperImageRoot.backingBlurFrozen ?? false)
        smooth: true
    }

    Rectangle {
        id: overviewBackingDim
        anchors.fill: overviewBackingImage
        color: Appearance.colors.colLayer0
        visible: wallpaperImageRoot.overviewController.useBackingImage
            && !wallpaperImageRoot.overviewController.useBackingBlur
            && wallpaperImageRoot.overviewAnimationVisible
        opacity: wallpaperImageRoot.overviewController.dimAmount
    }

    // The overview-style lock animation (Gnome Like / Material Shape) puts the
    // lock's look on the backing wallpaper; the zooming plane stays clean.
    LockBlur {
        lockLook: wallpaperImageRoot.lockLook
        id: backingLockBlur
        anchors.fill: overviewBackingImage
        suppressed: !wallpaperImageRoot.overviewController.lockDriven
        sourceItem: overviewBackingImage
        sourceReady: wallpaperImageRoot.wallpaperSourceReady && overviewBackingImage.status === Image.Ready
        baseScale: wallpaperImageRoot.baseWallpaperScale
        lockAnimationActive: wallpaperImageRoot.lockAnimationActive
        wallpaperIsVideo: wallpaperImageRoot.wallpaperIsVideo || Config.options.background.useWallpaperEngine
        sourceDynamic: overviewBackingImage.transitioning || wallpaperImageRoot.wallpaperSettling
        sourceRevision: String(overviewBackingImage.imageSource)
            + "|" + overviewBackingImage.status
            + "|" + (wallpaperImageRoot.wallpaperSafetyTriggered ? "1" : "0")
            + "|" + (Appearance.m3colors.darkmode ? "1" : "0")
    }
    LockDesaturate {
        lockLook: wallpaperImageRoot.lockLook
        anchors.fill: overviewBackingImage
        suppressed: !wallpaperImageRoot.overviewController.lockDriven
        waveActive: backingLockBlur.waveActive
        sourceItem: Config.options.lock.blur.enable ? backingLockBlur : overviewBackingImage
        sourceReady: wallpaperImageRoot.wallpaperSourceReady && overviewBackingImage.status === Image.Ready
        baseScale: wallpaperImageRoot.baseWallpaperScale
        lockAnimationActive: wallpaperImageRoot.lockAnimationActive
    }
    LockColorWash {
        lockLook: wallpaperImageRoot.lockLook
        anchors.fill: overviewBackingImage
        suppressed: !wallpaperImageRoot.overviewController.lockDriven
        sourceItem: overviewBackingImage
        baseScale: wallpaperImageRoot.baseWallpaperScale
        lockAnimationActive: wallpaperImageRoot.lockAnimationActive
    }
    LockVignette {
        lockLook: wallpaperImageRoot.lockLook
        anchors.fill: overviewBackingImage
        suppressed: !wallpaperImageRoot.overviewController.lockDriven
        sourceItem: overviewBackingImage
        baseScale: wallpaperImageRoot.baseWallpaperScale
        lockAnimationActive: wallpaperImageRoot.lockAnimationActive
    }

    // Real Gnome: GNOME Shell's radial shade over the blurred backing - the
    // centre stays readable, the edges sink away from the workspace.
    Shape {
        id: realGnomeVignette
        anchors.fill: overviewBackingImage
        visible: wallpaperImageRoot.overviewController.isRealGnome && wallpaperImageRoot.overviewAnimationVisible
        opacity: wallpaperImageRoot.overviewController.vignetteAmount
        preferredRendererType: Shape.CurveRenderer
        ShapePath {
            strokeWidth: -1
            fillGradient: RadialGradient {
                centerX: realGnomeVignette.width / 2
                centerY: realGnomeVignette.height / 2
                centerRadius: Math.hypot(realGnomeVignette.width, realGnomeVignette.height) / 2
                focalX: centerX
                focalY: centerY
                GradientStop { position: 0.0; color: "#00000000" }
                GradientStop { position: 0.45; color: "#14000000" }
                GradientStop { position: 1.0; color: "#8c000000" }
            }
            PathRectangle {
                width: realGnomeVignette.width
                height: realGnomeVignette.height
            }
        }
    }

    Rectangle {
        id: materialShapeSolidBackdrop
        anchors.fill: parent
        color: Appearance.colors.colPrimaryContainer
        visible: wallpaperImageRoot.overviewController.isMaterialShape && wallpaperImageRoot.overviewAnimationVisible
        opacity: wallpaperImageRoot.overviewController.progress
    }

    // cornerRadius is already derived from the controller's animated progress.
    // A second Behavior here continuously retargets behind that clock, so the
    // mask stays nearly square until progress stops at the end of the overview.
    readonly property real wallpaperClipRadius: overviewController ? overviewController.cornerRadius : 0

    // Edit Mode container: shrinks the whole plane so it lands inside the card.
    Item {
        id: wallpaperPlanesContainer
        anchors.fill: parent

        transform: [
            Matrix4x4 {
                matrix: wallpaperImageRoot.editMatrix
            }
        ]

        // Wallpaper planes: scale zoom-out.
        Item {
            id: wallpaperPlanes
            anchors.fill: parent

            readonly property real wallpaperW: wallpaperWidth / wallpaperToScreenRatio * baseWallpaperScale
            readonly property real wallpaperH: wallpaperHeight / wallpaperToScreenRatio * baseWallpaperScale
            readonly property real centeredX: -movableXSpace
            readonly property real centeredY: -movableYSpace

            transform: [
                Scale {
                    origin.x: scaleOriginX
                    origin.y: scaleOriginY
                    xScale: scaleValue
                    yScale: scaleValue
                }
            ]

        Loader {
            id: materialShapeMaskContainer
            x: 0
            y: 0
            width: screen.width
            height: screen.height
            visible: wallpaperImageRoot.materialShapeShadowActive
            active: wallpaperImageRoot.materialShapeShadowActive

            sourceComponent: Item {
                MaterialShape {
                    id: materialShapeMask
                    anchors.centerIn: parent
                    width: wallpaperImageRoot.overviewController.maskTargetDiameter
                    height: wallpaperImageRoot.overviewController.maskTargetDiameter
                    shapeString: wallpaperImageRoot.overviewController.currentMaterialShape
                    // Alpha data for the optional shadow mask.
                    color: "white"
                    // A newly selected mask must be static while its transform moves.
                    animation: NumberAnimation { duration: 0 }

                    transform: [
                        Scale {
                            origin.x: materialShapeMask.width / 2
                            origin.y: materialShapeMask.height / 2
                            xScale: wallpaperImageRoot.overviewController.maskScale
                            yScale: wallpaperImageRoot.overviewController.maskScale
                        },
                        Rotation {
                            origin.x: materialShapeMask.width / 2
                            origin.y: materialShapeMask.height / 2
                            angle: wallpaperImageRoot.overviewController.maskRotation
                        }
                    ]
                }
            }
        }

        ShaderEffectSource {
            id: materialShapeMaskSource
            // Only the optional shadow needs a transformed screen-sized mask.
            // The common path transforms the static silhouette in its shader.
            sourceItem: wallpaperImageRoot.materialShapeShadowActive ? materialShapeMaskContainer : null
            hideSource: true
            live: wallpaperImageRoot.materialShapeShadowActive && !wallpaperImageRoot.isOverviewAlwaysActive
            visible: false
        }

        // Real Gnome: the plane steps aside while the transition layer's cards
        // (painting this exact wallpaper, published below) slide the workspaces.
        readonly property bool realGnomePlaneHidden: Boolean(GlobalStates.realGnomePlaneHiddenScreens[wallpaperImageRoot.screenName])
        function publishRealGnomeWallpaper() {
            if (!wallpaperImageRoot.overviewController || !wallpaperImageRoot.overviewController.isRealGnome
                    || wallpaperImageRoot.screenName === "" || wallpaper.imageSource === "")
                return;
            const r = wallpaperContent.mapToItem(centralWallpaperClipRect, 0, 0, wallpaperContent.width, wallpaperContent.height);
            GlobalStates.setRealGnomePlaneWallpaper(wallpaperImageRoot.screenName, {
                source: String(wallpaper.imageSource),
                x: r.x, y: r.y, width: r.width, height: r.height,
                decodeWidth: wallpaperImageRoot.stableDecodeSize.width,
                decodeHeight: wallpaperImageRoot.stableDecodeSize.height,
                mipmap: !wallpaperImageRoot.decodeCapped
            });
        }
        Timer {
            id: realGnomeWallpaperTimer
            interval: 60
            onTriggered: wallpaperPlanes.publishRealGnomeWallpaper()
        }
        Connections {
            target: wallpaperImageRoot
            function onOverviewAnimationVisibleChanged() { realGnomeWallpaperTimer.restart(); }
            // Parallax moves all day; only an open Real Gnome overview reads the box.
            function onEffectiveParallaxXChanged() { if (wallpaperImageRoot.overviewAnimationVisible && wallpaperImageRoot.overviewController.isRealGnome) realGnomeWallpaperTimer.restart(); }
            function onEffectiveParallaxYChanged() { if (wallpaperImageRoot.overviewAnimationVisible && wallpaperImageRoot.overviewController.isRealGnome) realGnomeWallpaperTimer.restart(); }
            function onStableDecodeSizeChanged() { realGnomeWallpaperTimer.restart(); }
        }
        Connections {
            target: wallpaper
            function onImageSourceChanged() { realGnomeWallpaperTimer.restart(); }
        }

        StyledRectangularShadow {
            id: centralWallpaperShadow
            target: centralWallpaperClipRect
            // Radius, blur and offset all animate. A cached shadow would redraw
            // and resize an extra fullscreen texture on each of those frames.
            cached: wallpaperImageRoot.isOverviewAlwaysActive
            blur: 32 * scaleProgress
            offset: Qt.vector2d(0, 4 * scaleProgress)
            visible: wallpaperImageRoot.isGnomeLikeOverview
                ? wallpaperImageRoot.scaleProgress > 0.01
                : wallpaperImageRoot.overviewController.shadowAmount > 0.01
            opacity: wallpaperPlanes.realGnomePlaneHidden ? 0 : scaleProgress
        }

        Rectangle {
            id: centralWallpaperClipRect
            x: 0
            y: 0
            width: screen.width
            height: screen.height
            color: "transparent"
            opacity: wallpaperPlanes.realGnomePlaneHidden ? 0 : 1
            radius: wallpaperImageRoot.isGnomeLikeOverview
                ? wallpaperImageRoot.wallpaperClipRadius
                : wallpaperImageRoot.overviewController.cornerRadius
            clip: wallpaperImageRoot.isGnomeLikeOverview
                ? true
                : radius > 0
            border.color: wallpaperImageRoot.overviewController.isGnomeLike
                ? CF.ColorUtils.transparentize(Appearance.colors.colPrimary, 0.35)
                : "transparent"
            border.width: wallpaperImageRoot.overviewController.isGnomeLike
                    && !wallpaperImageRoot.overviewController.isRealGnome
                ? 1.5 * wallpaperImageRoot.scaleProgress
                : 0

            // Material Shape masks the stable content texture below directly;
            // capturing its animated transform here would dirty a full monitor.
            layer.enabled: (radius > 0) || wallpaperImageRoot.materialShapeShadowActive
            layer.effect: wallpaperImageRoot.overviewController.isMaterialShape
                ? materialShadowEffect
                : roundedMaskEffect

            Component {
                id: roundedMaskEffect
                OverviewRoundedMask {
                    cornerRadius: centralWallpaperClipRect.radius
                }
            }

            Component {
                id: materialShadowEffect
                MultiEffect {
                    maskEnabled: true
                    maskSource: materialShapeMaskSource
                    maskThresholdMin: 0.5
                    maskSpreadAtMin: 1.0

                    shadowEnabled: wallpaperImageRoot.materialShapeShadowActive
                    shadowColor: "#000000"
                    shadowBlur: 0.35
                    shadowOpacity: 0.28
                    shadowVerticalOffset: 3
                    shadowHorizontalOffset: 0
                }
            }

            Behavior on x {
                animation: Appearance.animation.elementMove.numberAnimation.createObject(wallpaperImageRoot)
            }
            Behavior on y {
                animation: Appearance.animation.elementMove.numberAnimation.createObject(wallpaperImageRoot)
            }
            Behavior on width {
                enabled: !wallpaperImageRoot.lockAnimationActive
                NumberAnimation {
                    duration: 600
                    easing.type: Easing.OutCubic
                }
            }
            Behavior on height {
                enabled: !wallpaperImageRoot.lockAnimationActive
                NumberAnimation {
                    duration: 600
                    easing.type: Easing.OutCubic
                }
            }

            Item {
                id: wallpaperContent
                // Material Shape retains this layer between openings. Scale and
                // parallax are outer transforms: the wallpaper texture stays clean
                // while the shader moves its screen-space cutout over that texture.
                layer.enabled: wallpaperImageRoot.lockAnimationActive || wallpaperImageRoot.lockLook
                    || lockBlur.waveActive || wallpaperImageRoot.materialShapeDirectMask
                // The lock zoom resamples the finished blur at fractional scales.
                layer.smooth: wallpaperImageRoot.lockAnimationActive || wallpaperImageRoot.lockLook || lockBlur.waveActive
                layer.effect: wallpaperImageRoot.materialShapeDirectMask ? materialWallpaperMaskEffect : null
                width: wallpaperPlanes.wallpaperW
                height: wallpaperPlanes.wallpaperH
                readonly property real contentScale: (baseWallpaperScale > 0
                        ? (effectiveWallpaperScale + (1.0 - effectiveWallpaperScale) * wallpaperImageRoot.scrollingOverviewProgress) / baseWallpaperScale
                        : 1.0)
                    * (wallpaperImageRoot.overviewController ? wallpaperImageRoot.overviewController.wallpaperContentScale : 1.0)

                Component {
                    id: materialWallpaperMaskEffect
                    OverviewMaterialMask {
                        controller: wallpaperImageRoot.overviewController
                        maskScreenExtent: Qt.vector2d(centralWallpaperClipRect.width, centralWallpaperClipRect.height)
                        sourceScale: wallpaperContent.contentScale
                        sourceOffset: Qt.vector2d(
                            parallaxTranslate.x + wallpaperContent.width * (1 - sourceScale) / 2,
                            parallaxTranslate.y + wallpaperContent.height * (1 - sourceScale) / 2)
                    }
                }

                transform: [
                    Scale {
                        id: contentScaleTransform
                        origin.x: wallpaperContent.width / 2
                        origin.y: wallpaperContent.height / 2
                        xScale: wallpaperContent.contentScale
                        yScale: wallpaperContent.contentScale
                    },
                    Translate {
                        id: parallaxTranslate
                        // effectiveParallaxX/Y already fall back to the centred offset when
                        // parallax is disabled; the centring must never be dropped or the
                        // overscanned wallpaper sits top-left and the lock zoom-out exposes it.
                        x: wallpaperImageRoot.effectiveParallaxX
                        y: wallpaperImageRoot.effectiveParallaxY
                        // One clock for the centring in both directions, exactly
                        // as the widget canvas gates its own position Behaviors
                        // on the mode's scalar. The centring above is already
                        // derived from `editProgress`, so this chase would only
                        // lag it - and it used to be enabled through the whole
                        // mode, which is the 450ms-vs-500ms race between the
                        // wallpaper and the widgets inside one shrinking card.
                        // Also off while the sidebar parallax runs: the offset is then already
                        // animated, and a 450ms chase on top would lag it.
                        Behavior on x {
                            enabled: !wallpaperImageRoot.overviewAnimationVisible
                                && !wallpaperImageRoot.scrollingOverviewZoomOut
                                && wallpaperImageRoot.scrollingOverviewProgress <= 0.001
                                && wallpaperImageRoot.editProgress <= 0.001
                                && !wallpaperImageRoot.wallpaperSettling
                                && !GlobalStates.presetHoldMotion
                                && !wallpaper.transitioning
                                && !GlobalStates.sidebarParallaxAnimating
                            NumberAnimation {
                                duration: Math.round(450 * Appearance.animMultiplier)
                                easing.type: Easing.OutCubic
                            }
                        }
                        Behavior on y {
                            enabled: !wallpaperImageRoot.overviewAnimationVisible
                                && !wallpaperImageRoot.scrollingOverviewZoomOut
                                && wallpaperImageRoot.scrollingOverviewProgress <= 0.001
                                && wallpaperImageRoot.editProgress <= 0.001
                                && !wallpaperImageRoot.wallpaperSettling
                                && !GlobalStates.presetHoldMotion
                                && !wallpaper.transitioning
                            NumberAnimation {
                                duration: Math.round(450 * Appearance.animMultiplier)
                                easing.type: Easing.OutCubic
                            }
                        }
                    },
                    DesktopMenuZoom {
                        id: menuZoom
                        progress: wallpaperImageRoot.desktopZoomProgress
                        viewportWidth: wallpaperImageRoot.screen.width
                        viewportHeight: wallpaperImageRoot.screen.height
                        planeWidth: wallpaperContent.width * wallpaperContent.contentScale
                        planeHeight: wallpaperContent.height * wallpaperContent.contentScale
                        left: parallaxTranslate.x + (wallpaperContent.width - planeWidth) / 2
                        top: parallaxTranslate.y + (wallpaperContent.height - planeHeight) / 2
                    }
                ]

                Item {
                    id: wallpaperVisualContainer
                    anchors.fill: parent
                    layer.enabled: wallpaperImageRoot.overviewController.useColorAdjustments
                    layer.effect: MultiEffect {
                        saturation: wallpaperImageRoot.overviewController.saturation - 1.0
                        brightness: wallpaperImageRoot.overviewController.brightness - 1.0
                    }

                    // The desktop's own picture, framed (see `framing` above). The
                    // lock screen's separate picture below stays outside it: the
                    // framing belongs to the desktop wallpaper.
                    // What the centred picture leaves uncovered. Inside the container
                    // with the picture, so the blurs, the lock's treatments and Edit
                    // Mode's card sample the letterboxed picture, not a hole.
                    Rectangle {
                        anchors.fill: parent
                        color: wallpaperImageRoot.centeredBackdrop
                        opacity: wallpaperImageRoot.framingCentering
                        visible: opacity > 0
                    }

                    Item {
                        id: framedContent
                        readonly property var frame: CF.WallpaperFraming.layout(
                            wallpaperVisualContainer.width, wallpaperVisualContainer.height,
                            wallpaperImageRoot.logicalFileWidth, wallpaperImageRoot.logicalFileHeight,
                            wallpaperImageRoot.framing, wallpaperImageRoot.framingAngle,
                            wallpaperImageRoot.framingCentering)
                        // Untouched, exactly the plane - not a layout that comes to the
                        // same numbers give or take a rounding.
                        width: wallpaperImageRoot.framed ? framedContent.frame.width : wallpaperVisualContainer.width
                        height: wallpaperImageRoot.framed ? framedContent.frame.height : wallpaperVisualContainer.height
                        x: wallpaperImageRoot.framed
                            ? (wallpaperVisualContainer.width - framedContent.width) / 2 + framedContent.frame.x : 0
                        y: wallpaperImageRoot.framed
                            ? (wallpaperVisualContainer.height - framedContent.height) / 2 + framedContent.frame.y : 0
                        // The turn is the Item's own rotation, applied before the
                        // mirror below, so "flip horizontally" mirrors along the
                        // screen's axis whatever the orientation.
                        rotation: wallpaperImageRoot.framed ? framedContent.frame.angle : 0
                        transform: Scale {
                            id: framedScaleTransform
                            origin.x: framedContent.width / 2
                            origin.y: framedContent.height / 2
                            xScale: wallpaperImageRoot.framed ? framedContent.frame.scaleX : 1
                            yScale: wallpaperImageRoot.framed ? framedContent.frame.scaleY : 1
                        }

                        TransitionImage {
                            id: wallpaper
                            anchors.fill: parent

                            visible: opacity > 0
                            // Stay visible through a re-decode once shown (see wallpaperEverReady),
                            // but still hide before the first load and whenever work-safety blanks it.
                            onStatusChanged: {
                                if (wallpaper.status === Image.Ready) {
                                    wallpaperImageRoot.wallpaperEverReady = true;
                                    Qt.callLater(wallpaperImageRoot._refreshVisibleDecode);
                                }
                            }
                            opacity: (((wallpaper.status === Image.Ready) || (wallpaperImageRoot.wallpaperEverReady && !wallpaperSafetyTriggered)) && !Config.options.background.useWallpaperEngine && (!wallpaperIsVideo || (windowBlur && windowBlur.shouldBlur))) ? 1 : 0
                            // GPU: the decode is capped at the plane's device size with zoom
                            // headroom (decodeSizeFor) whenever the file is larger than the plane,
                            // and never upscales. The committed source only arrives after the size
                            // probe has answered, so the frozen decode is taken at the capped size
                            // instead of the previous wallpaper's.
                            sourceSize: wallpaperImageRoot.stableDecodeSize

                            imageSource: wallpaperImageRoot.committedWallpaperSource
                            pinReference: wallpaperPlanes
                            // Every value between the planes and this image that moves it.
                            pinDependencies: [
                                wallpaperContent.x, wallpaperContent.y,
                                wallpaperContent.width, wallpaperContent.height,
                                contentScaleTransform.origin.x, contentScaleTransform.origin.y,
                                contentScaleTransform.xScale, contentScaleTransform.yScale,
                                parallaxTranslate.x, parallaxTranslate.y,
                                wallpaperVisualContainer.width, wallpaperVisualContainer.height,
                                framedContent.x, framedContent.y,
                                framedContent.width, framedContent.height, framedContent.rotation,
                                framedScaleTransform.origin.x, framedScaleTransform.origin.y,
                                framedScaleTransform.xScale, framedScaleTransform.yScale
                            ]
                            animated: Config.options.background.animateWallpaperChanges
                            transitionShader: Config.options.background.wallpaperAnimation
                            shadersPath: Qt.resolvedUrl("../shaders")
                            fillMode: Image.PreserveAspectCrop
                            // A capped decode is already plane-sized: minification stays near 1:1,
                            // so the mip chain would only cost +33% of the texture. Native decodes
                            // keep mipmaps (real minification happens there).
                            mipmap: !wallpaperImageRoot.decodeCapped
                            // Share the decode between monitors: with the same path and the same
                            // committed decode size, the global pixmap cache serves every
                            // WallpaperImage from one decoded copy instead of one per monitor.
                            cache: true
                            antialiasing: true
                            smooth: true
                            lockAnimationActive: wallpaperImageRoot.lockAnimationActive
                        }

                        // Desktop video played by the shell (background.videoBackend
                        // "shell"). Inside wallpaperVisualContainer, so the blur layers
                        // below sample it and the plane's transforms move it; it fades
                        // in over the poster frame once it has a picture.
                        Loader {
                            id: shellVideoLoader
                            anchors.fill: parent
                            active: wallpaperImageRoot.shellVideoPath !== "" && !wallpaperSafetyTriggered
                            visible: active && opacity > 0
                            opacity: active && (item?.hasVideo ?? false) && wallpaperImageRoot.shellVideoRevealed ? 1 : 0
                            Behavior on opacity {
                                NumberAnimation {
                                    duration: Math.round(400 * Appearance.animMultiplier)
                                    easing.type: Easing.OutCubic
                                }
                            }
                            source: Qt.resolvedUrl("VideoWallpaper.qml")
                            onLoaded: {
                                item.source = Qt.binding(() => wallpaperImageRoot.shellVideoPath);
                                item.playbackPath = Qt.binding(() => Config.options.background.videoPlaybackSource === wallpaperImageRoot.shellVideoPath
                                    ? (Config.options.background.videoPlaybackPath ?? "") : "");
                                // Held on its first frame until it is revealed, so it starts from the poster.
                                item.playing = Qt.binding(() => wallpaperImageRoot.shellVideoPlaying
                                    && (wallpaperImageRoot.shellVideoRevealed || !item.hasVideo));
                            }
                        }
                    }

    // ── Video lockscreen wallpaper ───────────────────────────────────────
                    // A video picked for the lockscreen used to be handed to
                    // mpvpaper, which owns the *desktop* background layer — so it
                    // replaced the live wallpaper instead of the lock screen.
                    // switchwall.sh now leaves that layer alone for variant
                    // targets (see is_desktop_target) and the shell plays the
                    // file itself, here, only while locked.
                    Loader {
                        id: lockscreenVideo
                        anchors.fill: parent
                        z: 1

                        readonly property bool isVideoLockscreen: lockscreenWallpaper.isActive
                            && Wallpapers.isVideoFile(String(wallpaperImageRoot.lockscreenWallpaperPath).toLowerCase())
                        // Built on lock and torn down on unlock: a decoder has no
                        // business staying alive behind an unlocked desktop.
                        active: isVideoLockscreen && wallpaperImageRoot.lockLook
                        visible: active && opacity > 0
                        opacity: active ? 1 : 0
                        Behavior on opacity {
                            NumberAnimation {
                                duration: Math.round(750 * Appearance.animMultiplier)
                                easing.type: Easing.InOutCubic
                            }
                        }

                        source: Qt.resolvedUrl("QtVideoSurface.qml")
                        onLoaded: item.videoSource = Qt.binding(() => CF.FileUtils.trimFileProtocol(wallpaperImageRoot.lockscreenWallpaperPath));
                    }

                    TransitionImage {
                        id: lockscreenWallpaper
                        anchors.fill: parent

                        readonly property bool isActive: wallpaperImageRoot.useSeparateLockscreenWallpaper && wallpaperImageRoot.lockscreenWallpaperPath !== "" && wallpaperImageRoot.lockscreenWallpaperPath !== wallpaperImageRoot.wallpaperPath
                        visible: isActive && opacity > 0
                        opacity: (isActive && wallpaperImageRoot.lockLook) ? 1.0 : 0.0

                        Behavior on opacity {
                            NumberAnimation {
                                duration: Math.round(750 * Appearance.animMultiplier)
                                easing.type: Easing.InOutCubic
                            }
                        }

                        // GPU: same dynamic sourceSize cap as main wallpaper
                        sourceSize: Config.options.background.scaleLargeWallpapers ? Qt.size(screen.width > 0 ? Math.round(screen.width * preferredWallpaperScale) : 1920, screen.height > 0 ? Math.round(screen.height * preferredWallpaperScale) : 1080) : Qt.size(-1, -1)
                        // An Image cannot decode a video container; handing it one
                        // just produced an error and a blank layer. The poster frame
                        // ffmpeg extracts stands in until the decoder has a picture.
                        imageSource: (isActive && !wallpaperSafetyTriggered && !lockscreenVideo.isVideoLockscreen)
                            ? wallpaperImageRoot.lockscreenWallpaperPath
                            : ""
                        animated: Config.options.background.animateWallpaperChanges
                        transitionShader: Config.options.background.wallpaperAnimation
                        shadersPath: Qt.resolvedUrl("../shaders")
                        fillMode: Image.PreserveAspectCrop
                        mipmap: false
                        antialiasing: false
                        lockAnimationActive: wallpaperImageRoot.lockAnimationActive
                    }
                }

                // Sits directly above the wallpaper and below every dim layer, so the overview's
                // dim and the widget-drag dim still compose on top of the blurred wallpaper
                // instead of being hidden underneath it.
                WindowBlur {
                    id: windowBlur
                    anchors.fill: parent
                    sourceItem: wallpaperVisualContainer
                    sourceReady: wallpaperImageRoot.wallpaperSourceReady
                    hasWindowsInActiveWorkspace: wallpaperImageRoot.hasWindowsInActiveWorkspace
                }

                Rectangle {
                    id: overviewDimLayer
                    anchors.fill: parent
                    color: Appearance.colors.colLayer0
                    // Soft Focus owns the scene-wide dim through
                    // BlurOverlayWindow; applying it here as well made that
                    // preset darker and visually converge with the others.
                    opacity: wallpaperImageRoot.overviewController.isGnomeLike || wallpaperImageRoot.overviewController.useCompositorBlur
                        ? 0.0
                        : wallpaperImageRoot.overviewController.dimAmount
                    visible: opacity > 0.001
                }

                Rectangle {
                    id: wallpaperDimLayer
                    anchors.fill: parent
                    color: Appearance.colors.colLayer0
                    opacity: anyWidgetIsDragging ? 0.2 : 0.0
                    visible: opacity > 0

                    Behavior on opacity {
                        NumberAnimation {
                            duration: 350
                            easing.type: Easing.OutCubic
                        }
                    }
                }

                LockBlur {
                    lockLook: wallpaperImageRoot.lockBlurLook
                    onDemand: Config.numeralLockLayout
                    id: lockBlur
                    waveViewport: wallpaperImageRoot
                    anchors.fill: parent
                    suppressed: wallpaperImageRoot.overviewController.lockDriven || Config.options.lock.layout === "cutout"
                    sourceItem: wallpaperVisualContainer
                    sourceReady: wallpaperImageRoot.wallpaperSourceReady
                    baseScale: wallpaperImageRoot.baseWallpaperScale
                    lockAnimationActive: wallpaperImageRoot.lockAnimationActive
                    wallpaperIsVideo: wallpaperImageRoot.wallpaperIsVideo || Config.options.background.useWallpaperEngine
                    sourceDynamic: wallpaper.transitioning
                        || wallpaperImageRoot.wallpaperSettling
                        || shellVideoLoader.active
                        || lockscreenVideo.active
                        || lockscreenWallpaper.transitioning
                        || (lockscreenWallpaper.isActive && lockscreenWallpaper.opacity > 0.001 && lockscreenWallpaper.opacity < 0.999)
                        || wallpaperImageRoot.overviewController.useColorAdjustments
                    sourceRevision: String(wallpaperImageRoot.committedWallpaperSource)
                        + "|" + String(wallpaperImageRoot.committedFramingKey)
                        + "|" + (wallpaperImageRoot.framed
                            ? (framedContent.x + "," + framedContent.y + "," + framedContent.width + "," + framedContent.height
                                + "," + framedContent.rotation + "," + framedScaleTransform.xScale + "," + framedScaleTransform.yScale
                                + "," + wallpaperImageRoot.framingCentering)
                            : "0")
                        + "|" + String(wallpaperImageRoot.centeredBackdrop)
                        + "|" + (wallpaperImageRoot.overviewController.useColorAdjustments
                            ? ("1:" + wallpaperImageRoot.overviewController.saturation + ":" + wallpaperImageRoot.overviewController.brightness)
                            : "0")
                        + "|" + (Appearance.m3colors.darkmode ? "1" : "0")
                        + "|" + (wallpaperImageRoot.wallpaperSafetyTriggered ? "1" : "0")
                        + "|" + wallpaper.status
                        + "|" + (lockscreenWallpaper.isActive
                            ? (String(lockscreenWallpaper.imageSource) + "|" + lockscreenWallpaper.status
                                + "|" + (lockscreenWallpaper.opacity >= 0.999 ? "1" : "0"))
                            : "")
                }

                LockDesaturate {
                    lockLook: wallpaperImageRoot.lockLook
                    anchors.fill: parent
                    suppressed: wallpaperImageRoot.overviewController.lockDriven || Config.numeralLockLayout
                    waveActive: lockBlur.waveActive
                    sourceItem: Config.options.lock.blur.enable ? lockBlur : wallpaperVisualContainer
                    sourceReady: wallpaperImageRoot.wallpaperSourceReady
                    baseScale: wallpaperImageRoot.baseWallpaperScale
                    lockAnimationActive: wallpaperImageRoot.lockAnimationActive
                }

                LockColorWash {
                    lockLook: wallpaperImageRoot.lockLook
                    anchors.fill: parent
                    suppressed: wallpaperImageRoot.overviewController.lockDriven || Config.numeralLockLayout
                    sourceItem: wallpaperVisualContainer
                    baseScale: wallpaperImageRoot.baseWallpaperScale
                    lockAnimationActive: wallpaperImageRoot.lockAnimationActive
                }

                LockVignette {
                    lockLook: wallpaperImageRoot.lockLook
                    anchors.fill: parent
                    suppressed: wallpaperImageRoot.overviewController.lockDriven || Config.numeralLockLayout
                    sourceItem: wallpaperVisualContainer
                    baseScale: wallpaperImageRoot.baseWallpaperScale
                    lockAnimationActive: wallpaperImageRoot.lockAnimationActive
                }
            }
        }

        }
    }
}
