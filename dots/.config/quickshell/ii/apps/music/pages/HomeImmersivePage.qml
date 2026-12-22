pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Controls
import QtQuick.Layouts
import qs.modules.common.widgets
import qs.services
import qs.music

// Home C · Immersive (Início C — mídia):
// Full-bleed editorial media home built from the user's real taste + home sections:
// 1. Spotlight Carousel Hero + "Your most played" frosted card
// 2. "Continue listening" 4-card strip with progress bars
// 3. "Your most listened" Top-4 giant overlap-number artist posters
// 4. Tertiary-container New Release feature banner with "Start with" 3-track list
// 5. "Made for you" 3 colorful mix cards with 2x2 cover mosaics
// 6. Recap + Listening Stats 2-column row
// 7. The remaining service sections, then the endless feed (MusicHomeList)
MusicHomeList {
    id: root
    objectName: "musicHomeImmersive"
    look: "immersive"
    narrow: width < MusicStyle.narrowBreakpoint - MusicStyle.windowPadding * 2
    status: MusicStore.homeHeld && ["ready", "partial"].includes(MusicStore.homeStatus) ? "loading" : MusicStore.homeStatus
    spacing: MusicStyle.immersiveSectionTop
    bottomMargin: MusicPlayer.hasTrack ? MusicStyle.contentBottomRail + MusicStyle.gapHuge : MusicStyle.contentBottomNoPlayer

    // One object per opening block for the page's lifetime: new data updates the block in
    // place instead of rebuilding the page.
    readonly property var openers: ["hero", "continue", "artists", "release", "mixes", "recap"].map(kind => ({ kind: "own:" + kind }))
    readonly property var openersShown: [heroSlides.length > 0, continueItems.length > 1, topArtists.length > 1, !!releaseData, mixCards.length > 0, MusicStore.caps.recap || statsData.tracks > 0]
    // The service's own "listen again" shelf is the Continue row under another name.
    function repeatsContinue(section): bool {
        const shown = new Set(continueItems.map(x => idOf(x.item)));
        const lead = (section.items || []).slice(0, 6);
        return continueItems.length > 1 && lead.filter(x => shown.has(idOf(x))).length >= Math.max(2, lead.length / 2);
    }
    readonly property var rest: sections.filter(s => (s.items || []).length > 0 && !repeatsContinue(s)).map(s =>
        ({ kind: MusicStore.sectionKind(s) === "artists" ? "artists" : "shelf", section: s }))
    // Neighbours never share a treatment: it follows the place on the page.
    base: MusicStore.withFamiliar(openers.filter((_, i) => openersShown[i]).concat(rest), 2, 2)
        .map((b, i) => b.kind.startsWith("own:") ? b : Object.assign({}, b, { n: i }))
    componentFor: (block, index) => {
        switch (block.kind) {
        case "own:hero": return heroBlock;
        case "own:continue": return continueBlock;
        case "own:artists": return artistsBlock;
        case "own:release": return releaseBlock;
        case "own:mixes": return mixesBlock;
        case "own:recap": return recapBlock;
        default: return null;
        }
    }

    readonly property var sections: Array.from(MusicStore.homeData?.sections || [])
    readonly property var allItems: {
        const out = [];
        for (const s of sections) {
            for (const it of (s.items || [])) {
                if (it) out.push(Object.assign({ _section: s.title || "" }, it));
            }
        }
        return out;
    }

    // Distinct songs by an artist among the liked and recently played ones.
    function tracksBy(artist): int {
        const ids = new Set();
        for (const it of (MusicStore.taste.liked || []).concat(MusicStore.taste.history || []))
            if (it.videoId && MusicStore.artistKeys(it).includes(artist.key)) ids.add(it.videoId);
        return ids.size;
    }

    // ── Real play counts (MusicStats). Rankings only claim what was counted. ─
    readonly property var monthArtists: MusicStats.topArtists(MusicStats.thisMonth, 4, MusicStats.onlineOnly)
    readonly property var countedArtists: MusicStats.topArtists("all", 4, MusicStats.onlineOnly)
    readonly property var countedTracks: MusicStats.topTracks("all", 200, MusicStats.onlineOnly)
    readonly property var yearTracks: MusicStats.topTracks(MusicStats.thisYear, 50, MusicStats.onlineOnly)
    readonly property bool artistsRanked: countedArtists.length >= 4 && countedArtists[3].plays >= 2
    function idOf(item): string { return item?.videoId || item?.playlistId || item?.browseId || item?.title || ""; }
    // The library knows the artist's photo and page; the local count only a song's cover.
    function withFace(artist): var {
        const known = (MusicStore.taste.topArtists || []).find(a => a.key === artist.key);
        return Object.assign({}, artist, {
            browseId: artist.browseId || known?.browseId || "",
            thumbnail: known && !known.fromCover && known.thumbnail ? known.thumbnail : artist.thumbnail
        });
    }

    // ── 1. Spotlight hero slides ────────────────────────────────────────────
    readonly property var heroSlides: {
        const slides = [];
        const champion = monthArtists.length > 0 && monthArtists[0].plays >= 5 ? withFace(monthArtists[0]) : null;
        const taste = (MusicStore.taste.topArtists || []).filter(a => a.key !== champion?.key);
        const artists = (champion ? [champion] : []).concat(taste).slice(0, 4);
        const pool = (MusicStore.taste.liked || []).concat(MusicStore.taste.history || []);

        for (const a of artists) {
            const counted = countedTracks.filter(it => MusicStore.artistKeys(it).includes(a.key));
            const ranked = counted.length >= 3;
            const seen = new Set();
            const tracks = (ranked ? counted : counted.concat(pool.filter(it => MusicStore.artistKeys(it).includes(a.key))))
                .filter(t => t.videoId && !seen.has(t.videoId) && seen.add(t.videoId)).slice(0, 3).map(t => ({
                    title: t.title || "",
                    subtitle: t.album || t.subtitle || "",
                    coverUrl: t.coverUrl || t.thumbnail || "",
                    item: t
                }));
            const count = root.tracksBy(a);
            slides.push({
                eyebrow: a === champion ? Translation.tr("Your artist of the month") : Translation.tr("Featured for you"),
                icon: a === champion ? "trophy" : "auto_awesome",
                title: a.title || "",
                subtitle: a === champion
                    ? Translation.tr("%1 plays this month").arg(a.plays)
                    : count > 1
                        ? Translation.tr("%1 tracks in your likes and history").arg(count)
                        : Translation.tr("From your library"),
                artUrl: a.thumbnail || (tracks[0]?.coverUrl || ""),
                artistId: a.browseId || a.id || "",
                item: a,
                playLabel: Translation.tr("Play mix"),
                openLabel: Translation.tr("Open artist"),
                tracks: tracks.length > 1 ? tracks : [],
                ranked: ranked,
                tracksTitle: ranked ? Translation.tr("Your most played") : Translation.tr("Songs you know")
            });
        }

        // Fallback from feed sections when guest / no taste history yet
        if (slides.length === 0) {
            const seen = new Set();
            for (const it of allItems) {
                const key = idOf(it);
                if (!key || seen.has(key) || !(it.thumbnail || it.coverUrl)) continue;
                seen.add(key);
                slides.push({
                    eyebrow: it._section || Translation.tr("Featured for you"),
                    icon: "auto_awesome",
                    title: it.title || "",
                    subtitle: it.artistsText || it.subtitle || "",
                    artUrl: it.thumbnail || it.coverUrl || "",
                    artistId: it.type === "artist" ? (it.browseId || it.id || "") : "",
                    item: it,
                    playLabel: Translation.tr("Play"),
                    openLabel: Translation.tr("Open"),
                    tracks: []
                });
                if (slides.length >= 4) break;
            }
        }
        return slides;
    }

    // ── 2. Continue listening: only things that were really played ──────────
    readonly property var continueItems: {
        const out = [];
        const seen = new Set();
        const push = it => {
            const k = idOf(it);
            if (!k || seen.has(k) || out.length >= 8) return;
            seen.add(k);
            out.push({
                title: it.title || "",
                subtitle: it.artistsText || it.subtitle || it.album || "",
                coverUrl: it.coverUrl || it.thumbnail || "",
                item: it
            });
        };
        if (MusicPlayer.current && MusicStats.onlineOnly(MusicPlayer.current.videoId)) push(MusicPlayer.current);
        for (const h of (MusicStore.taste.history || []).slice(0, 8)) push(h);
        countedTracks.slice().sort((a, b) => b.lastPlayed - a.lastPlayed).slice(0, 8).forEach(push);
        return out;
    }

    // ── 3. Artists: numbered only when the count is real ────────────────────
    readonly property var topArtists: {
        if (artistsRanked)
            return countedArtists.map(withFace).map(a => ({
                title: a.title, subtitle: Translation.tr("%1 plays").arg(a.plays), thumbnail: a.thumbnail, browseId: a.browseId, item: a
            }));
        const fromTaste = MusicStore.taste.topArtists || [];
        const list = fromTaste.length >= 2 ? fromTaste : allItems.filter(it => it.type === "artist");
        // Best match first: the row numbers them.
        return list.slice(0, 4).map(a => ({
            title: a.title || "",
            subtitle: root.tracksBy(a) > 1 ? Translation.tr("%1 tracks").arg(root.tracksBy(a)) : Translation.tr("Artist"),
            thumbnail: a.thumbnail || "",
            browseId: a.browseId || a.id || "",
            item: a
        }));
    }

    // ── 4. New release feature banner ───────────────────────────────────────
    // An album the service lists as new, by an artist the user plays when there is one; its
    // own songs come from the album page.
    readonly property var release: {
        const fresh = sections.filter(s => /\b(new|novos?|lancamentos?|releases?)\b/.test(MusicStore.normalizeSectionTitle(s.title)))
            .reduce((list, s) => list.concat(s.items || []), []).filter(it => it.type === "album" && it.browseId);
        return fresh.find(it => MusicStore.artistKeys(it).some(k => MusicStore.taste.artistSet.has(k))) || fresh[0] || null;
    }
    readonly property string releaseId: release?.browseId || ""
    property var releaseTracks: []
    onReleaseIdChanged: {
        releaseTracks = [];
        const id = releaseId;
        if (id) MusicStore.backend.browse("album", { id: id }, "", "", result => {
            if (root && id === root.releaseId && result.ok)
                root.releaseTracks = (result.data?.tracks || []).filter(t => t.videoId).slice(0, 3);
        });
    }
    readonly property var releaseData: release ? ({
        title: release.title || "",
        subtitle: [MusicStore.subtitle(release), release.year || ""].filter(Boolean).join(" · "),
        coverUrl: release.thumbnail || "",
        item: release,
        tracks: releaseTracks.map(t => ({ title: t.title || "", duration: MusicStyle.formatDuration(t.duration || 0), item: t }))
    }) : null

    // ── 5. Made for you 3 mix cards ─────────────────────────────────────────
    readonly property var mixCards: {
        const coversOf = list => list.map(x => x?.coverUrl || x?.thumbnail || "").filter(Boolean).slice(0, 4);
        const liked = MusicStore.taste.liked || [];
        const history = MusicStore.taste.history || [];
        const feedSongs = allItems.filter(x => x.videoId);
        const fallbackCovers = coversOf(allItems);

        const inHero = new Set(heroSlides.map(x => idOf(x.item)));
        const fresh = feedSongs.filter(x => !inHero.has(x.videoId));
        const replay = yearTracks.length >= 8 && yearTracks[0].playCount >= 3;

        const c1Items = liked.length ? liked : fresh.slice(0, 12);
        const c2Items = fresh.slice(12, 24).length >= 4 ? fresh.slice(12, 24) : fresh;
        const c3Items = replay ? yearTracks : history;

        const artistNames = (MusicStore.taste.topArtists || []).slice(0, 3).map(a => a.title).join(", ");
        const cards = [
            {
                eyebrow: liked.length ? Translation.tr("Your likes") : Translation.tr("Home"),
                title: Translation.tr("Your Mix"),
                description: artistNames ? artistNames + "…" : Translation.tr("Picked from your Home"),
                covers: coversOf(c1Items).length ? coversOf(c1Items) : fallbackCovers,
                items: c1Items
            },
            {
                eyebrow: Translation.tr("Explore"),
                title: Translation.tr("Discover"),
                description: Translation.tr("Similar to what you listen to, and new picks"),
                covers: coversOf(c2Items).length ? coversOf(c2Items) : fallbackCovers.slice().reverse(),
                items: c2Items
            },
            {
                eyebrow: replay ? MusicStats.thisYear : Translation.tr("History"),
                title: replay ? Translation.tr("Replay") : Translation.tr("Played recently"),
                description: replay ? Translation.tr("The tracks you repeated the most") : Translation.tr("Your latest songs, in order"),
                covers: coversOf(c3Items),
                items: c3Items
            }
        ];
        return cards.filter(c => c.items.length > 0);
    }

    // ── 6. Listening stats ──────────────────────────────────────────────────
    function timeText(seconds): string {
        const mins = Math.max(0, Math.round(seconds / 60));
        const hrs = Math.floor(mins / 60);
        return mins <= 0 ? "" : hrs > 0 ? (hrs + " h " + String(mins % 60).padStart(2, "0")) : (mins + " min");
    }
    readonly property var statsData: {
        const year = MusicStats.totals(MusicStats.thisYear, "online");
        const counted = year.plays >= 5;
        const pool = MusicStore.taste.history || [];
        const top = artistsRanked ? withFace(countedArtists[0]) : null;
        return {
            listened: counted ? timeText(year.seconds) : "",
            period: Translation.tr("this year, on this computer"),
            tracks: counted ? year.tracks : new Set(pool.map(it => it.videoId)).size,
            artists: counted ? year.artists : new Set([].concat(...pool.map(it => MusicStore.artistKeys(it)))).size,
            highlightArtist: top?.title || "",
            highlightAvatar: top?.thumbnail || "",
            highlightArtistId: top?.browseId || ""
        };
    }

    header: Column {
        width: root.width
        MusicSkeleton {
            width: parent.width
            height: visible ? root.height : 0
            visible: (root.status === "loading" || root.status === "idle") && !MusicStore.backend.preparing
        }
        MusicStatusRow {
            width: parent.width
            visible: root.status === "partial"
            onRetry: MusicStore.reload(MusicStore.homeFilter)
        }
    }

    MusicHomeState {
        anchors.horizontalCenter: parent.horizontalCenter
        y: root.height * 0.3
        status: root.status
    }

    Component {
        id: heroBlock
        ImmersiveHero { property var block; slides: root.heroSlides; narrow: root.narrow }
    }
    Component {
        id: continueBlock
        ImmersiveContinueRow {
            property var block
            items: root.continueItems
            narrow: root.narrow
            canSeeMore: MusicStore.signedIn
            onSeeMoreClicked: MusicNav.go("listenagain")
        }
    }
    Component {
        id: artistsBlock
        ImmersiveTopArtistsRow {
            property var block
            artists: root.topArtists
            title: root.artistsRanked ? Translation.tr("Your most listened") : Translation.tr("Artists for you")
            subtitle: root.artistsRanked ? Translation.tr("Artists by plays on this computer")
                : MusicStore.taste.topArtists?.length ? Translation.tr("From your likes, subscriptions and history") : ""
            narrow: root.narrow
            onSeeAllClicked: MusicNav.go("library")
        }
    }
    Component {
        id: releaseBlock
        ImmersiveReleaseBanner {
            property var block
            eyebrow: root.release && MusicStore.artistKeys(root.release).some(k => MusicStore.taste.artistSet.has(k))
                ? Translation.tr("New from who you listen to") : Translation.tr("New release")
            title: root.releaseData?.title || ""
            subtitle: root.releaseData?.subtitle || ""
            coverUrl: root.releaseData?.coverUrl || ""
            item: root.releaseData?.item || null
            tracks: root.releaseData?.tracks || []
            narrow: root.narrow
        }
    }
    Component {
        id: mixesBlock
        ImmersiveMixRow { property var block; cards: root.mixCards; narrow: root.narrow }
    }
    Component {
        id: recapBlock
        ImmersiveRecapStatsRow {
            property var block
            narrow: root.narrow
            listenedText: root.statsData.listened
            periodText: root.statsData.period
            trackCount: root.statsData.tracks
            artistCount: root.statsData.artists
            highlightArtist: root.statsData.highlightArtist
            highlightAvatar: root.statsData.highlightAvatar
            highlightArtistId: root.statsData.highlightArtistId
        }
    }
}
