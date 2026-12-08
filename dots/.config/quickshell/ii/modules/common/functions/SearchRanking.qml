pragma Singleton
import Quickshell
import "search_ranking.js" as JS

Singleton {
    readonly property int tierNone: JS.TIER_NONE
    readonly property int tierFuzzy: JS.TIER_FUZZY
    readonly property int tierKeywordPrefix: JS.TIER_KEYWORD_PREFIX
    readonly property int tierKeywordExact: JS.TIER_KEYWORD_EXACT
    readonly property int tierNameWordPrefix: JS.TIER_NAME_WORD_PREFIX
    readonly property int tierNamePrefix: JS.TIER_NAME_PREFIX
    readonly property int tierExact: JS.TIER_EXACT

    function normalizeText(text) {
        return JS.normalizeText(text);
    }

    function nameMatchTier(name, query) {
        return JS.nameMatchTier(name, query);
    }

    function shellActionMatchTier(name, localizedName, keywords, query, isApp) {
        return JS.shellActionMatchTier(name, localizedName, keywords, query, isApp);
    }

    function frecencyScore(name, query, normalizedFuzzy, usageScore) {
        return JS.frecencyScore(name, query, normalizedFuzzy, usageScore);
    }

    function shellActionScore(name, localizedName, tier, usageScore, useFrecency) {
        return JS.shellActionScore(name, localizedName, tier, usageScore, useFrecency);
    }

    function itemMatchTier(item, query) {
        return JS.itemMatchTier(item, query);
    }

    function effectiveSectionOrder(sectionOrder, buckets, query) {
        return JS.effectiveSectionOrder(sectionOrder, buckets, query);
    }
}
