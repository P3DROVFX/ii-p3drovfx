pragma Singleton
import Quickshell

/**
 * The Material Symbols catalogue (assets/data/material_symbols.json, entries
 * { n: name, t: tags }) searched by name and tag, for the symbol pickers.
 */
Singleton {
    readonly property string catalogue: "/data/material_symbols.json"

    // Names that start with `query` first, then names that contain it, then
    // names with a tag that starts with it; at most `limit` of them.
    function rank(icons, query, limit) {
        const starts = [];
        const contains = [];
        const tagged = [];
        for (const icon of icons) {
            const n = icon.n;
            if (n.startsWith(query))
                starts.push(n);
            else if (n.indexOf(query) !== -1)
                contains.push(n);
            else if (Array.isArray(icon.t) && icon.t.some(t => t.toLowerCase().startsWith(query)))
                tagged.push(n);
            if (starts.length + contains.length + tagged.length >= limit)
                break;
        }
        return starts.concat(contains, tagged).slice(0, limit);
    }
}
