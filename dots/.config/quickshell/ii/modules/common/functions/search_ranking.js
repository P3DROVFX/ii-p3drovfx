.pragma library

var TIER_NONE = -1;
var TIER_FUZZY = 0;
var TIER_KEYWORD_PREFIX = 1;
var TIER_KEYWORD_EXACT = 2;
var TIER_NAME_WORD_PREFIX = 3;
var TIER_NAME_PREFIX = 4;
var TIER_EXACT = 5;

function normalizeText(text) {
    var s = String(text === undefined || text === null ? "" : text).trim().toLowerCase();
    if (s.length === 0)
        return "";
    if (typeof s.normalize === "function")
        s = s.normalize("NFKD").replace(/[\u0300-\u036f]/g, "");
    return s.replace(/\s+/g, " ");
}

/**
 * Splits a string into word tokens, preserving both separator-delimited words
 * and camelCase word starts (e.g. "EasyEffects" -> ["easy", "effects", "easyeffects"]).
 */
function wordTokens(rawText) {
    var raw = String(rawText === undefined || rawText === null ? "" : rawText).trim();
    if (raw.length === 0)
        return [];
    // Insert a space on camelCase transitions before lowercasing/normalizing.
    var spaced = raw.replace(/([a-z0-9])([A-Z])/g, "$1 $2");
    var normSpaced = normalizeText(spaced);
    var parts = normSpaced.split(/[\s_\-./:&+()\[\]]+/).filter(function (part) {
        return part.length > 0;
    });
    var normRaw = normalizeText(raw);
    if (normRaw.length > 0 && parts.indexOf(normRaw) === -1)
        parts.push(normRaw);
    return parts;
}

/**
 * Classifies how closely a single display name matches a query.
 *
 * Returns one of:
 *   TIER_EXACT (5)           - normalized name equals query
 *   TIER_NAME_PREFIX (4)     - normalized name starts with query
 *   TIER_NAME_WORD_PREFIX (3)- a word in name starts with query
 *   TIER_FUZZY (0)           - mid-word substring (for query.length >= 3) or weak match
 *   TIER_NONE (-1)           - no direct textual match
 */
function nameMatchTier(name, query) {
    var q = normalizeText(query);
    if (q.length === 0)
        return TIER_NONE;
    var n = normalizeText(name);
    if (n.length === 0)
        return TIER_NONE;
    if (n === q)
        return TIER_EXACT;
    if (n.startsWith(q))
        return TIER_NAME_PREFIX;

    var words = wordTokens(name);
    for (var i = 0; i < words.length; i++) {
        if (words[i].startsWith(q))
            return TIER_NAME_WORD_PREFIX;
    }

    if (q.length >= 3 && n.indexOf(q) !== -1)
        return TIER_FUZZY;

    return TIER_NONE;
}

/**
 * Classifies how closely a shell app or shell action matches a query.
 *
 * Rules:
 * - Single-character queries (q.length === 1):
 *   - Only shell apps (`isApp === true`) participate.
 *   - Only direct name/localized-name prefix matches qualify (e.g. "f" -> "File Manager").
 * - Multi-character queries (q.length >= 2):
 *   - Direct name & localized-name matches get exact / prefix / word-start tiers.
 *   - Secondary keywords only match on exact equality or word-start prefix,
 *     NEVER on arbitrary mid-word substrings (so "ed" does not match "schedule"
 *     or "media").
 */
function shellActionMatchTier(name, localizedName, keywords, query, isApp) {
    var q = normalizeText(query);
    if (q.length === 0)
        return TIER_NONE;

    var candidates = [];
    if (name)
        candidates.push(String(name));
    if (localizedName && String(localizedName) !== String(name))
        candidates.push(String(localizedName));

    var bestTier = TIER_NONE;
    for (var i = 0; i < candidates.length; i++) {
        var tier = nameMatchTier(candidates[i], q);
        if (tier > bestTier)
            bestTier = tier;
    }

    if (q.length === 1) {
        // On a 1-letter query, only shell apps with a direct name prefix qualify.
        if (!isApp)
            return TIER_NONE;
        return bestTier >= TIER_NAME_PREFIX ? bestTier : TIER_NONE;
    }

    // Multi-character query: also check keywords by exact or word-start prefix.
    var kwList = keywords || [];
    for (var k = 0; k < kwList.length; k++) {
        var kw = normalizeText(kwList[k]);
        if (kw.length === 0)
            continue;
        if (kw === q) {
            if (TIER_KEYWORD_EXACT > bestTier)
                bestTier = TIER_KEYWORD_EXACT;
            continue;
        }
        if (kw.startsWith(q)) {
            if (TIER_KEYWORD_PREFIX > bestTier)
                bestTier = TIER_KEYWORD_PREFIX;
            continue;
        }
        var kwWords = wordTokens(kwList[k]);
        for (var w = 0; w < kwWords.length; w++) {
            if (kwWords[w].startsWith(q)) {
                if (TIER_KEYWORD_PREFIX > bestTier)
                    bestTier = TIER_KEYWORD_PREFIX;
                break;
            }
        }
    }

    return bestTier;
}

/**
 * Combined score for frecency-enabled app ranking.
 *
 * Text proximity dominates across tiers (exact > prefix > word-start > fuzzy),
 * while fuzzysort quality and time-windowed usage frequency rank candidates
 * within the same tier.
 */
function frecencyScore(name, query, normalizedFuzzy, usageScore) {
    var tier = nameMatchTier(name, query);
    var tierBonus = 0.0;
    if (tier === TIER_EXACT)
        tierBonus = 3.0;
    else if (tier === TIER_NAME_PREFIX)
        tierBonus = 2.0;
    else if (tier === TIER_NAME_WORD_PREFIX)
        tierBonus = 1.0;

    var normalizedUsage = usageScore > 0
        ? Math.min(1.0, Math.log(usageScore + 1) / Math.log(100))
        : 0.0;
    var fuzzyPart = normalizedFuzzy > 0 ? normalizedFuzzy : 0.0;

    return tierBonus + fuzzyPart * 0.6 + normalizedUsage * 0.4;
}

/**
 * Combined score for ranking shell apps/actions among themselves.
 */
function shellActionScore(name, localizedName, tier, usageScore, useFrecency) {
    var normalizedUsage = (useFrecency && usageScore > 0)
        ? Math.min(1.0, Math.log(usageScore + 1) / Math.log(100))
        : 0.0;
    // Slight preference for shorter display names when tier and usage tie.
    var displayLen = String(localizedName || name || "").length;
    var lengthTiebreak = 1.0 / (displayLen + 10.0);
    return tier * 10.0 + normalizedUsage * 2.0 + lengthTiebreak;
}

/**
 * Resolves the match tier of a search result object for cross-section ordering.
 */
function itemMatchTier(item, query) {
    if (!item)
        return TIER_NONE;
    if (typeof item.matchTier === "number" && item.matchTier >= 0)
        return item.matchTier;
    var tier = nameMatchTier(item.name, query);
    // Items that came from fuzzy/typo search without a direct name prefix/word
    // match still represent a fuzzy match (tier 0), not a non-match.
    return tier === TIER_NONE ? TIER_FUZZY : tier;
}

/**
 * Adjusts `sectionOrder` for the current query so that between `shellApps` and
 * `apps`, a strictly closer textual match (higher top matchTier) leads — while
 * ties strictly obey the user's configured `sectionOrder`.
 *
 * Example 1 (query "f", sectionOrder = [shellApps, ..., apps]):
 *   shellApps top = "File Manager" (TIER_NAME_PREFIX = 4)
 *   apps top      = "Files" / "Figma" (TIER_NAME_PREFIX = 4)
 *   Tie -> shellApps stays above apps ("File Manager" is #1).
 *
 * Example 2 (query "st", sectionOrder = [shellApps, ..., apps]):
 *   shellApps top = "App Usage" via keyword "stats" (TIER_KEYWORD_PREFIX = 1)
 *   apps top      = "Steam" (TIER_NAME_PREFIX = 4)
 *   4 > 1 -> apps is promoted ahead of shellApps ("Steam" is #1).
 */
function effectiveSectionOrder(sectionOrder, buckets, query) {
    var order = Array.isArray(sectionOrder) ? sectionOrder.slice() : [];
    var q = normalizeText(query);
    if (q.length === 0)
        return order;

    var shellIdx = order.indexOf("shellApps");
    var appsIdx = order.indexOf("apps");
    if (shellIdx === -1 || appsIdx === -1)
        return order;

    var shellBucket = buckets["shellApps"];
    var appsBucket = buckets["apps"];
    if (!shellBucket || shellBucket.length === 0 || !appsBucket || appsBucket.length === 0)
        return order;

    var shellTier = itemMatchTier(shellBucket[0], q);
    var appsTier = itemMatchTier(appsBucket[0], q);

    if (shellIdx < appsIdx && appsTier > shellTier) {
        // Move `apps` right in front of `shellApps` so strong app matches
        // outrank weaker shell-app keyword matches without disturbing
        // sections above `shellApps` (like `aliases` or `best`).
        order.splice(appsIdx, 1);
        order.splice(shellIdx, 0, "apps");
    } else if (appsIdx < shellIdx && shellTier > appsTier) {
        order.splice(shellIdx, 1);
        order.splice(appsIdx, 0, "shellApps");
    }

    return order;
}
