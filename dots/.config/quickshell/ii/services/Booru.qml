pragma Singleton
pragma ComponentBehavior: Bound

import qs.modules.common
import qs.services
import Quickshell;
import QtQuick;

/**
 * A service for interacting with various booru APIs.
 */
Singleton {
    id: root
    property Component booruResponseDataComponent: BooruResponseData {}

    signal tagSuggestion(string query, var suggestions)
    signal responseFinished()

    property string failMessage: Translation.tr("Request failed. Tips:\n- Check your tags and NSFW settings\n- Check your network connection or API key")
    property string emptyMessage: Translation.tr("No results found for this query or page.")
    property var responses: []
    property int runningRequests: 0
    property var defaultUserAgent: Config.options?.networking?.userAgent || "Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/123.0.0.0 Safari/537.36"
    // Danbooru's API docs require a unique non-browser User-Agent; browser-spoofed UAs trigger Cloudflare 403 challenges.
    property string apiClientUserAgent: "ii-quickshell/1.0"
    property var zerochanColors: ["red", "blue", "green", "yellow", "pink", "purple", "orange", "brown", "black", "white", "gray", "grey"]

    property var providerList: Object.keys(providers).filter(provider => provider !== "system" && providers[provider].api)
    property var providers: {
        "system": { "name": Translation.tr("System") },
        "danbooru": {
            "name": "Danbooru",
            "url": "https://danbooru.donmai.us",
            "api": "https://danbooru.donmai.us/posts.json",
            "nsfwSupported": true,
            "authMode": "optional",
            "authUrl": "https://danbooru.donmai.us/profile",
            "description": Translation.tr("Huge anime library | Optional API key unlocks >2 tags"),
            "mapFunc": (response) => {
                if (!Array.isArray(response)) return [];
                return response.filter(item => {
                    const hasUrl = Boolean(item.preview_file_url || item.large_file_url || item.file_url);
                    return hasUrl && item.image_width > 0 && item.image_height > 0;
                }).map(item => {
                    const fileUrl = item.file_url ?? item.large_file_url ?? item.preview_file_url;
                    const sampleUrl = item.large_file_url ?? item.file_url ?? item.preview_file_url;
                    const previewUrl = item.preview_file_url ?? sampleUrl;
                    return {
                        "id": item.id,
                        "width": item.image_width,
                        "height": item.image_height,
                        "aspect_ratio": item.image_width / item.image_height,
                        "tags": item.tag_string ?? "",
                        "rating": item.rating,
                        "is_nsfw": (item.rating !== 'g' && item.rating !== 's'),
                        "md5": item.md5 ?? "",
                        "preview_url": previewUrl,
                        "sample_url": sampleUrl,
                        "file_url": fileUrl,
                        "file_ext": item.file_ext ?? "",
                        "post_url": item.id ? `https://danbooru.donmai.us/posts/${item.id}` : fileUrl,
                        "source": getWorkingImageSource(item.source) ?? fileUrl,
                    }
                })
            },
            "tagSearchTemplate": "https://danbooru.donmai.us/tags.json?limit=10&search[order]=count&search[hide_empty]=yes&search[name_matches]={{query}}*",
            "tagMapFunc": (response) => {
                if (!Array.isArray(response)) return [];
                return response.map(item => {
                    return {
                        "name": item.name,
                        "count": item.post_count
                    }
                })
            }
        },
        "yandere": {
            "name": "yande.re",
            "url": "https://yande.re",
            "api": "https://yande.re/post.json",
            "nsfwSupported": true,
            "authMode": "none",
            "description": Translation.tr("All-rounder | High resolution scans and illustrations"),
            "mapFunc": (response) => {
                if (!Array.isArray(response)) return [];
                return response.filter(item => item.preview_url && item.width > 0 && item.height > 0).map(item => {
                    const fileUrl = item.file_url ?? item.sample_url ?? item.preview_url;
                    return {
                        "id": item.id,
                        "width": item.width,
                        "height": item.height,
                        "aspect_ratio": item.width / item.height,
                        "tags": item.tags ?? "",
                        "rating": item.rating,
                        "is_nsfw": (item.rating != 's'),
                        "md5": item.md5 ?? "",
                        "preview_url": item.preview_url,
                        "sample_url": item.sample_url ?? fileUrl,
                        "file_url": fileUrl,
                        "file_ext": item.file_ext ?? "",
                        "post_url": item.id ? `https://yande.re/post/show/${item.id}` : fileUrl,
                        "source": getWorkingImageSource(item.source) ?? fileUrl,
                    }
                })
            },
            "tagSearchTemplate": "https://yande.re/tag.json?order=count&limit=10&name={{query}}*",
            "tagMapFunc": (response) => {
                if (!Array.isArray(response)) return [];
                return response.map(item => {
                    return {
                        "name": item.name,
                        "count": item.count
                    }
                })
            }
        },
        "konachan": {
            "name": "Konachan",
            "url": "https://konachan.net",
            "api": "https://konachan.net/post.json",
            "nsfwApi": "https://konachan.com/post.json",
            "nsfwSupported": true,
            "authMode": "none",
            "description": Translation.tr("Desktop wallpapers | High quality anime art"),
            "mapFunc": (response) => {
                if (!Array.isArray(response)) return [];
                return response.filter(item => item.preview_url && item.width > 0 && item.height > 0).map(item => {
                    const fileUrl = item.file_url ?? item.sample_url ?? item.preview_url;
                    return {
                        "id": item.id,
                        "width": item.width,
                        "height": item.height,
                        "aspect_ratio": item.width / item.height,
                        "tags": item.tags ?? "",
                        "rating": item.rating,
                        "is_nsfw": (item.rating != 's'),
                        "md5": item.md5 ?? "",
                        "preview_url": item.preview_url,
                        "sample_url": item.sample_url ?? fileUrl,
                        "file_url": fileUrl,
                        "file_ext": item.file_ext ?? "",
                        "post_url": item.id ? `https://${item.rating != 's' ? 'konachan.com' : 'konachan.net'}/post/show/${item.id}` : fileUrl,
                        "source": getWorkingImageSource(item.source) ?? fileUrl,
                    }
                })
            },
            "tagSearchTemplate": "https://konachan.net/tag.json?order=count&limit=10&name={{query}}*",
            "tagMapFunc": (response) => {
                if (!Array.isArray(response)) return [];
                return response.map(item => {
                    return {
                        "name": item.name,
                        "count": item.count
                    }
                })
            }
        },
        "safebooru": {
            "name": "Safebooru",
            "url": "https://safebooru.org",
            "api": "https://safebooru.org/index.php?page=dapi&s=post&q=index&json=1",
            "nsfwSupported": false,
            "authMode": "none",
            "description": Translation.tr("Clean anime booru | Huge library, SFW only, no key needed"),
            "mapFunc": (response) => {
                if (!Array.isArray(response)) return [];
                return response.filter(item => (item.preview_url || item.sample_url || item.file_url) && item.width > 0 && item.height > 0).map(item => {
                    const fileUrl = item.file_url ?? item.sample_url ?? item.preview_url;
                    const sampleUrl = item.sample_url ?? fileUrl;
                    const previewUrl = item.preview_url ?? sampleUrl;
                    return {
                        "id": item.id,
                        "width": Number(item.width),
                        "height": Number(item.height),
                        "aspect_ratio": Number(item.width) / Number(item.height),
                        "tags": item.tags ?? "",
                        "rating": "s",
                        "is_nsfw": false,
                        "md5": item.hash ?? item.md5 ?? "",
                        "preview_url": previewUrl,
                        "sample_url": sampleUrl,
                        "file_url": fileUrl,
                        "file_ext": fileUrl ? fileUrl.split('.').pop().split('?')[0] : "jpg",
                        "post_url": item.id ? `https://safebooru.org/index.php?page=post&s=view&id=${item.id}` : fileUrl,
                        "source": getWorkingImageSource(item.source) ?? fileUrl,
                    }
                })
            },
            "tagSearchTemplate": "https://safebooru.org/autocomplete.php?q={{query}}",
            "tagMapFunc": (response) => {
                if (!Array.isArray(response)) return [];
                return response.slice(0, 10).map(item => {
                    const match = (item.label ?? "").match(/\((\d+)\)\s*$/);
                    return {
                        "name": item.value ?? item.label,
                        "count": match ? Number(match[1]) : undefined
                    }
                })
            }
        },
        "gelbooru": {
            "name": "Gelbooru",
            "url": "https://gelbooru.com",
            "api": "https://gelbooru.com/index.php?page=dapi&s=post&q=index&json=1",
            "nsfwSupported": true,
            "authMode": "required",
            "authUrl": "https://gelbooru.com/index.php?page=account&s=options",
            "description": Translation.tr("Massive library (SFW & NSFW) | Requires free Gelbooru API key"),
            "mapFunc": (response) => {
                const posts = response?.post;
                if (!Array.isArray(posts)) return [];
                return posts.filter(item => (item.preview_url || item.sample_url || item.file_url) && item.width > 0 && item.height > 0).map(item => {
                    const rawRating = (item.rating ?? "").toLowerCase();
                    const fileUrl = item.file_url ?? item.sample_url ?? item.preview_url;
                    const sampleUrl = item.sample_url ?? fileUrl;
                    const previewUrl = item.preview_url ?? sampleUrl;
                    return {
                        "id": item.id,
                        "width": Number(item.width),
                        "height": Number(item.height),
                        "aspect_ratio": Number(item.width) / Number(item.height),
                        "tags": item.tags ?? "",
                        "rating": rawRating === "general" ? "g" : rawRating.charAt(0),
                        "is_nsfw": (rawRating !== "general" && rawRating !== "sensitive" && rawRating !== "safe" && rawRating !== "s" && rawRating !== "g"),
                        "md5": item.md5 ?? "",
                        "preview_url": previewUrl,
                        "sample_url": sampleUrl,
                        "file_url": fileUrl,
                        "file_ext": fileUrl ? fileUrl.split('.').pop().split('?')[0] : "jpg",
                        "post_url": item.id ? `https://gelbooru.com/index.php?page=post&s=view&id=${item.id}` : fileUrl,
                        "source": getWorkingImageSource(item.source) ?? fileUrl,
                    }
                })
            },
            "tagSearchTemplate": "https://gelbooru.com/index.php?page=dapi&s=tag&q=index&json=1&orderby=count&limit=10&name_pattern={{query}}%",
            "tagMapFunc": (response) => {
                const tags = response?.tag;
                if (!Array.isArray(tags)) return [];
                return tags.map(item => {
                    return {
                        "name": item.name,
                        "count": item.count
                    }
                })
            }
        },
        "zerochan": {
            "name": "Zerochan",
            "url": "https://www.zerochan.net",
            "api": "https://www.zerochan.net/?json",
            "nsfwSupported": false,
            "authMode": "username",
            "authUrl": "https://www.zerochan.net/api",
            "description": Translation.tr("Clean illustrations | Search by character, series or color, no NSFW"),
            "manualParseFunc": (responseText) => {
                const parsed = extractZerochanJson(responseText);
                const items = parsed?.items;
                if (!Array.isArray(items)) return [];
                return items.filter(item => item.thumbnail).map(item => {
                    const w = Number(item.width) || 1000;
                    const h = Number(item.height) || 1000;
                    const thumb = item.thumbnail;
                    const fullUrl = item.full ?? thumb;
                    const pageUrl = item.id ? `https://www.zerochan.net/${item.id}` : fullUrl;
                    return {
                        "id": item.id,
                        "width": w,
                        "height": h,
                        "aspect_ratio": w / h,
                        "tags": Array.isArray(item.tags) ? item.tags.join(" ") : (item.tag ?? ""),
                        "rating": "g",
                        "is_nsfw": false,
                        "md5": item.md5 ?? "",
                        "preview_url": thumb,
                        "sample_url": fullUrl,
                        "file_url": fullUrl,
                        "file_ext": fullUrl.split('.').pop().split('?')[0] || "avif",
                        "post_url": pageUrl,
                        "source": getWorkingImageSource(item.source) ?? pageUrl,
                        "character": item.tag ?? ""
                    }
                })
            }
        },
        "nekos.best": {
            "name": "nekos.best",
            "url": "https://nekos.best",
            "api": "https://nekos.best/api/v2/",
            "nsfwSupported": false,
            "authMode": "none",
            "randomOnly": true,
            "description": Translation.tr("Curated anime art | Fast, high quality, SFW only"),
            "fixedTags": [
                { "name": "waifu", "count": "Waifu" },
                { "name": "neko", "count": "Neko" },
                { "name": "kitsune", "count": "Kitsune" },
                { "name": "husbando", "count": "Husbando" },
            ],
            "mapFunc": (response) => {
                const results = response?.results;
                if (!Array.isArray(results)) return [];
                return results.filter(item => item.url).map(item => {
                    const w = Number(item.dimensions?.width) || 1000;
                    const h = Number(item.dimensions?.height) || 1400;
                    return {
                        "id": Qt.md5(item.url),
                        "width": w,
                        "height": h,
                        "aspect_ratio": w / h,
                        "tags": item.artist_name ? `artist:${item.artist_name}` : "",
                        "rating": "g",
                        "is_nsfw": false,
                        "md5": Qt.md5(item.url),
                        "preview_url": item.url,
                        "sample_url": item.url,
                        "file_url": item.url,
                        "file_ext": item.url.split('.').pop().split('?')[0] || "png",
                        "post_url": getWorkingImageSource(item.source_url) ?? item.artist_href ?? item.url,
                        "source": getWorkingImageSource(item.source_url) ?? item.artist_href ?? item.url,
                    }
                })
            }
        },
        "t.alcy.cc": {
            "name": "Alcy",
            "url": "https://t.alcy.cc",
            "api": "https://t.alcy.cc/",
            "nsfwSupported": false,
            "authMode": "none",
            "randomOnly": true,
            "description": Translation.tr("Large wallpapers | High resolution random anime art, no NSFW"),
            "fixedTags": [
                { "name": "ycy", "count": "General" },
                { "name": "moez", "count": "Moe" },
                { "name": "ysz", "count": "Genshin Impact" },
                { "name": "fj", "count": "Landscape" },
                { "name": "bd", "count": "White BG" },
                { "name": "xhl", "count": "Shiggy" },
            ],
            "manualParseFunc": (responseText) => {
                const lines = responseText.trim().split('\n')
                    .map(line => line.trim())
                    .filter(line => line.startsWith("http://") || line.startsWith("https://"));
                return lines.map(line => {
                    return {
                        "id": Qt.md5(line),
                        "width": 1000,
                        "height": 1000,
                        "aspect_ratio": 1,
                        "tags": "[no tags]",
                        "rating": "g",
                        "is_nsfw": false,
                        "md5": Qt.md5(line),
                        "preview_url": line,
                        "sample_url": line,
                        "file_url": line,
                        "file_ext": line.split('.').pop().split('?')[0] || "webp",
                        "source": "",
                    }
                });
            },
        }
    }

    property string currentProvider: {
        const saved = Persistent.states?.booru?.provider ?? "";
        return (saved && root.providers[saved] && root.providers[saved].api) ? saved : "danbooru";
    }

    // Track keyring updates reactively for UI badges
    readonly property var keyringBooru: KeyringStorage.keyringData?.booru ?? ({})

    function getCredentials(providerId) {
        const kb = root.keyringBooru ?? {};
        if (providerId === "danbooru") {
            return {
                username: (kb.danbooru?.username ?? "").trim(),
                apiKey: (kb.danbooru?.apiKey ?? "").trim(),
            };
        }
        if (providerId === "gelbooru") {
            return {
                userId: (kb.gelbooru?.userId ?? "").trim(),
                apiKey: (kb.gelbooru?.apiKey ?? "").trim(),
            };
        }
        if (providerId === "zerochan") {
            const raw = (Config.options?.sidebar?.booru?.zerochan?.username ?? "").trim();
            return {
                username: (raw && raw !== "[unset]") ? raw : "",
            };
        }
        return {};
    }

    function hasCredentials(providerId) {
        const c = getCredentials(providerId);
        if (providerId === "danbooru") return c.username.length > 0 && c.apiKey.length > 0;
        if (providerId === "gelbooru") return c.userId.length > 0 && c.apiKey.length > 0;
        if (providerId === "zerochan") return c.username.length > 0;
        return false;
    }

    function setCredentials(providerId, creds) {
        if (providerId === "danbooru") {
            KeyringStorage.setNestedFields([
                { path: ["booru", "danbooru", "username"], value: (creds.username ?? "").trim() },
                { path: ["booru", "danbooru", "apiKey"], value: (creds.apiKey ?? "").trim() },
            ]);
        } else if (providerId === "gelbooru") {
            KeyringStorage.setNestedFields([
                { path: ["booru", "gelbooru", "userId"], value: (creds.userId ?? "").trim() },
                { path: ["booru", "gelbooru", "apiKey"], value: (creds.apiKey ?? "").trim() },
            ]);
        } else if (providerId === "zerochan") {
            if (Config.options?.sidebar?.booru?.zerochan) {
                Config.options.sidebar.booru.zerochan.username = (creds.username ?? "").trim() || "[unset]";
            }
        }
    }

    function providerSupportsNsfw(providerId) {
        return Boolean(root.providers[providerId]?.nsfwSupported);
    }

    function extractZerochanJson(text) {
        if (!text) return null;
        try {
            return JSON.parse(text);
        } catch (e) {}

        // Zerochan's PHP endpoint currently prepends an extra "{" and appends HTML after the JSON object.
        const itemsIdx = text.indexOf('"items"');
        if (itemsIdx === -1) return null;
        const startIdx = text.lastIndexOf('{', itemsIdx);
        if (startIdx === -1) return null;

        let depth = 0;
        let inString = false;
        let escaped = false;
        for (let i = startIdx; i < text.length; ++i) {
            const ch = text.charAt(i);
            if (inString) {
                if (escaped) {
                    escaped = false;
                } else if (ch === '\\') {
                    escaped = true;
                } else if (ch === '"') {
                    inString = false;
                }
            } else {
                if (ch === '"') {
                    inString = true;
                } else if (ch === '{') {
                    depth++;
                } else if (ch === '}') {
                    depth--;
                    if (depth === 0) {
                        return JSON.parse(text.slice(startIdx, i + 1));
                    }
                }
            }
        }
        return null;
    }

    function getWorkingImageSource(url) {
        if (!url || typeof url !== "string") return null;
        if (url.includes('pximg.net')) {
            return `https://www.pixiv.net/en/artworks/${url.substring(url.lastIndexOf('/') + 1).replace(/_p\d+\.(png|jpg|jpeg|gif)$/, '')}`;
        }
        return url;
    }
    
    function setProvider(provider, silent=false) {
        provider = (provider ?? "").toLowerCase().trim();
        if (providerList.indexOf(provider) !== -1) {
            Persistent.states.booru.provider = provider
            if (!silent) {
                let extra = "";
                if (provider === "gelbooru" && !hasCredentials("gelbooru")) {
                    extra = "\n" + Translation.tr("Gelbooru requires a User ID and API Key. Open the API Keys panel to configure it.");
                } else if (provider === "zerochan" && !hasCredentials("zerochan")) {
                    extra = "\n" + Translation.tr("Tip: set your Zerochan username in API Keys to avoid rate limits.");
                }
                root.addSystemMessage(Translation.tr("Provider set to %1").arg(providers[provider].name) + extra);
            }
        } else {
            root.addSystemMessage(Translation.tr("Invalid API provider. Supported:\n- ") + providerList.join("\n- "))
        }
    }

    function clearResponses() {
        responses = []
    }

    function addSystemMessage(message) {
        responses = [...responses, root.booruResponseDataComponent.createObject(null, {
            "provider": "system",
            "tags": [],
            "page": -1,
            "images": [],
            "message": `${message}`,
            "isError": false,
            "needsAuth": false
        })]
    }

    function constructRequestUrl(tags, nsfw=true, limit=20, page=1, providerOverride="") {
        const providerId = providerOverride || currentProvider;
        const provider = providers[providerId];
        let baseUrl = (providerId === "konachan" && nsfw && provider.nsfwApi) ? provider.nsfwApi : provider.api;
        let url = baseUrl;
        let tagString = tags.join(" ").trim();

        if (!nsfw && provider.nsfwSupported) {
            const ratingTag = (providerId === "gelbooru" || providerId === "danbooru")
                ? "rating:general"
                : "rating:safe";
            tagString = tagString.length > 0 ? `${tagString} ${ratingTag}` : ratingTag;
        }

        const params = [];
        if (providerId === "zerochan") {
            const lower = tagString.toLowerCase();
            if (tagString.length === 0) {
                url = "https://www.zerochan.net/?json";
                params.push("l=" + limit);
                params.push("s=fav");
                params.push("t=1");
                params.push("p=" + page);
            } else if (zerochanColors.includes(lower)) {
                url = "https://www.zerochan.net/?json";
                params.push("c=" + encodeURIComponent(lower));
                params.push("l=" + limit);
                params.push("s=fav");
                params.push("t=1");
                params.push("p=" + page);
            } else {
                url = `https://www.zerochan.net/${encodeURIComponent(tagString)}?json`;
                params.push("l=" + limit);
                params.push("s=fav");
                params.push("p=" + page);
            }
            return url + "&" + params.join("&");
        }
        else if (providerId === "nekos.best") {
            const validCategories = ["waifu", "neko", "kitsune", "husbando"];
            const category = validCategories.includes(tagString.toLowerCase()) ? tagString.toLowerCase() : "waifu";
            url = provider.api + category;
            params.push("amount=" + Math.min(Math.max(1, limit), 20));
        }
        else if (providerId === "t.alcy.cc") {
            const validCategories = ["ycy", "moez", "ysz", "fj", "bd", "xhl"];
            const category = validCategories.includes(tagString.toLowerCase()) ? tagString.toLowerCase() : "ycy";
            url = provider.api + category;
            params.push("json");
            params.push("quantity=" + Math.min(Math.max(1, limit), 20));
        }
        else {
            if (tagString.length > 0) {
                params.push("tags=" + encodeURIComponent(tagString));
            }
            params.push("limit=" + limit);
            if (providerId === "gelbooru" || providerId === "safebooru") {
                params.push("pid=" + Math.max(0, page - 1));
            } else {
                params.push("page=" + page);
            }

            if (providerId === "danbooru") {
                const creds = getCredentials("danbooru");
                if (creds.username && creds.apiKey) {
                    params.push("login=" + encodeURIComponent(creds.username));
                    params.push("api_key=" + encodeURIComponent(creds.apiKey));
                }
            } else if (providerId === "gelbooru") {
                const creds = getCredentials("gelbooru");
                if (creds.userId && creds.apiKey) {
                    params.push("user_id=" + encodeURIComponent(creds.userId));
                    params.push("api_key=" + encodeURIComponent(creds.apiKey));
                }
            }
        }

        if (url.indexOf("?") === -1) {
            url += "?" + params.join("&");
        } else {
            url += "&" + params.join("&");
        }
        return url;
    }

    function applyUserAgent(xhr, providerId) {
        if (providerId === "danbooru") {
            const creds = getCredentials("danbooru");
            const ua = creds.username ? `${apiClientUserAgent} (by ${creds.username})` : apiClientUserAgent;
            xhr.setRequestHeader("User-Agent", ua);
        } else if (providerId === "zerochan") {
            const creds = getCredentials("zerochan");
            const ua = creds.username ? `${apiClientUserAgent} - ${creds.username}` : apiClientUserAgent;
            xhr.setRequestHeader("User-Agent", ua);
        } else {
            xhr.setRequestHeader("User-Agent", apiClientUserAgent);
        }
    }

    function makeRequest(tags, nsfw=false, limit=20, page=1) {
        const requestProvider = currentProvider;
        const provider = providers[requestProvider];

        // Fail fast with a clear prompt when a provider requires API credentials
        if (provider.authMode === "required" && !hasCredentials(requestProvider)) {
            const authResponse = root.booruResponseDataComponent.createObject(null, {
                "provider": requestProvider,
                "tags": tags,
                "page": page,
                "images": [],
                "message": Translation.tr("%1 requires a User ID and API Key to use its API.").arg(provider.name),
                "isError": true,
                "needsAuth": true
            });
            root.responses = [...root.responses, authResponse];
            root.responseFinished();
            return;
        }

        var url = constructRequestUrl(tags, nsfw, limit, page, requestProvider);
        console.log("[Booru] Making request to " + requestProvider + " (page " + page + ")");

        const newResponse = root.booruResponseDataComponent.createObject(null, {
            "provider": requestProvider,
            "tags": tags,
            "page": page,
            "images": [],
            "message": "",
            "isError": false,
            "needsAuth": false
        });

        var xhr = new XMLHttpRequest();
        xhr.open("GET", url);
        xhr.onreadystatechange = function() {
            const zerochanHasPayload = requestProvider === "zerochan"
                && xhr.status === 500
                && (xhr.responseText ?? "").includes('"items"');
            if (xhr.readyState === XMLHttpRequest.DONE && (xhr.status === 200 || zerochanHasPayload)) {
                try {
                    let response;
                    const body = (xhr.responseText ?? "").trim();
                    if (body.length === 0) {
                        response = [];
                    } else if (provider.manualParseFunc) {
                        response = provider.manualParseFunc(xhr.responseText);
                    } else {
                        response = JSON.parse(xhr.responseText);
                        response = provider.mapFunc(response);
                    }
                    newResponse.images = response;
                    newResponse.message = response.length > 0 ? "" : root.emptyMessage;
                    newResponse.isError = false;
                } catch (e) {
                    console.log("[Booru] Failed to parse response (" + requestProvider + "): " + e);
                    newResponse.message = root.failMessage;
                    newResponse.isError = true;
                } finally {
                    root.runningRequests = Math.max(0, root.runningRequests - 1);
                    root.responses = [...root.responses, newResponse];
                }
            }
            else if (xhr.readyState === XMLHttpRequest.DONE) {
                console.log("[Booru] Request failed (" + requestProvider + ") with status: " + xhr.status);
                let apiError = "";
                try {
                    const errJson = JSON.parse(xhr.responseText);
                    if (errJson && errJson.message) apiError = errJson.message;
                } catch (e) {}

                const isAuthRelated = xhr.status === 401
                    || (requestProvider === "danbooru" && xhr.status === 422 && !hasCredentials("danbooru"));
                newResponse.isError = true;
                newResponse.needsAuth = isAuthRelated;

                if (xhr.status === 401) {
                    newResponse.message = Translation.tr("Authentication failed (HTTP 401). Please check your API credentials for %1.").arg(provider.name);
                } else if (apiError) {
                    newResponse.message = apiError;
                } else if (xhr.status === 0) {
                    newResponse.message = Translation.tr("Could not reach %1. Check your internet connection.").arg(provider.name);
                } else {
                    newResponse.message = Translation.tr("HTTP %1 from %2.").arg(xhr.status).arg(provider.name) + "\n" + root.failMessage;
                }
                root.runningRequests = Math.max(0, root.runningRequests - 1);
                root.responses = [...root.responses, newResponse];
            }
            if (xhr.readyState === XMLHttpRequest.DONE) {
                root.responseFinished();
            }
        }

        try {
            applyUserAgent(xhr, requestProvider);
            root.runningRequests++;
            xhr.send();
        } catch (error) {
            console.log("[Booru] Could not send request:", error);
            root.runningRequests = Math.max(0, root.runningRequests - 1);
        }
    }

    property var currentTagRequest: null
    function triggerTagSearch(query) {
        if (currentTagRequest) {
            currentTagRequest.abort();
            currentTagRequest = null;
        }

        const requestProvider = currentProvider;
        const provider = providers[requestProvider];
        if (provider.fixedTags) {
            const q = (query ?? "").toLowerCase();
            const filtered = q.length > 0
                ? provider.fixedTags.filter(t => t.name.toLowerCase().includes(q) || String(t.count).toLowerCase().includes(q))
                : provider.fixedTags;
            root.tagSuggestion(query, filtered.length > 0 ? filtered : provider.fixedTags);
            return provider.fixedTags;
        } else if (!provider.tagSearchTemplate) {
            root.tagSuggestion(query, []);
            return;
        }
        if (provider.authMode === "required" && !hasCredentials(requestProvider)) {
            root.tagSuggestion(query, []);
            return;
        }

        let url = provider.tagSearchTemplate.replace("{{query}}", encodeURIComponent(query));
        if (requestProvider === "danbooru") {
            const creds = getCredentials("danbooru");
            if (creds.username && creds.apiKey) {
                url += `&login=${encodeURIComponent(creds.username)}&api_key=${encodeURIComponent(creds.apiKey)}`;
            }
        } else if (requestProvider === "gelbooru") {
            const creds = getCredentials("gelbooru");
            if (creds.userId && creds.apiKey) {
                url += `&user_id=${encodeURIComponent(creds.userId)}&api_key=${encodeURIComponent(creds.apiKey)}`;
            }
        }

        var xhr = new XMLHttpRequest();
        currentTagRequest = xhr;
        xhr.open("GET", url);
        xhr.onreadystatechange = function() {
            const zerochanHasPayload = requestProvider === "zerochan"
                && xhr.status === 500
                && (xhr.responseText ?? "").includes('"items"');
            if (xhr.readyState === XMLHttpRequest.DONE && (xhr.status === 200 || zerochanHasPayload)) {
                currentTagRequest = null;
                try {
                    const body = (xhr.responseText ?? "").trim();
                    const response = body.length > 0 ? provider.tagMapFunc(JSON.parse(body)) : [];
                    root.tagSuggestion(query, response);
                } catch (e) {
                    console.log("[Booru] Failed to parse tags (" + requestProvider + "): " + e);
                }
            }
            else if (xhr.readyState === XMLHttpRequest.DONE) {
                currentTagRequest = null;
                if (xhr.status !== 0) {
                    console.log("[Booru] Tag request failed (" + requestProvider + ") with status: " + xhr.status);
                }
            }
        }

        try {
            applyUserAgent(xhr, requestProvider);
            xhr.send();
        } catch (error) {
            console.log("[Booru] Could not send tag request:", error);
        }
    }
}
