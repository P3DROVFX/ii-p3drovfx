.pragma library

/**
 * Responsive toolbar width tiers (§8.2 Spec · Toolbar).
 *
 *   Wide:    >= 1280  everything visible
 *   Medium:  1000..1279  Code, Bullet, Checklist -> More; segmented icons-only
 *   Narrow:  700..999    all formatting + Settings -> More; path pill hides folder & heading; Save icon-only
 *   Compact: < 700       two rows; Split removed (if mode === "split", coerce to "write")
 *
 * `toolbarLabels === "iconsOnly"` forces segmented icons-only even on Wide.
 */

var PRIMARY_FORMAT_IDS = ["heading", "bold", "italic", "link"];
var SECONDARY_FORMAT_IDS = ["code", "bullet", "checklist"];
var ALWAYS_MORE_IDS = ["strikethrough", "quote", "table", "image", "divider", "math"];

function computeTier(toolbarWidth, toolbarLabels) {
    var w = Number(toolbarWidth) || 0;
    var forceIconsOnly = toolbarLabels === "iconsOnly";

    var tier = "wide";
    if (w < 700)
        tier = "compact";
    else if (w < 1000)
        tier = "narrow";
    else if (w < 1280)
        tier = "medium";

    var showPrimaryFormat = tier === "wide" || tier === "medium";
    var showSecondaryFormat = tier === "wide";
    var showSettingsInBar = tier === "wide" || tier === "medium";
    var segmentedIconsOnly = forceIconsOnly || tier !== "wide";
    var saveIconsOnly = tier === "narrow" || tier === "compact";
    var showFolderInPill = tier === "wide" || tier === "medium";
    var showHeadingInPill = tier === "wide" || tier === "medium";
    var allowSplit = tier !== "compact";
    var twoRows = tier === "compact";

    var overflowFormatIds = [];
    if (!showPrimaryFormat) {
        for (var i = 0; i < PRIMARY_FORMAT_IDS.length; i++)
            overflowFormatIds.push(PRIMARY_FORMAT_IDS[i]);
    }
    if (!showSecondaryFormat) {
        for (var j = 0; j < SECONDARY_FORMAT_IDS.length; j++)
            overflowFormatIds.push(SECONDARY_FORMAT_IDS[j]);
    }

    var moreIds = overflowFormatIds.concat(ALWAYS_MORE_IDS);

    return {
        tier: tier,
        twoRows: twoRows,
        allowSplit: allowSplit,
        showPrimaryFormat: showPrimaryFormat,
        showSecondaryFormat: showSecondaryFormat,
        showSettingsInBar: showSettingsInBar,
        showSettingsInMore: !showSettingsInBar,
        segmentedIconsOnly: segmentedIconsOnly,
        saveIconsOnly: saveIconsOnly,
        showFolderInPill: showFolderInPill,
        showHeadingInPill: showHeadingInPill,
        overflowFormatIds: overflowFormatIds,
        moreIds: moreIds
    };
}

function effectiveModeForTier(mode, tierInfo) {
    var m = mode === "write" || mode === "split" || mode === "read" ? mode : "write";
    if (tierInfo && !tierInfo.allowSplit && m === "split")
        return "write";
    return m;
}
