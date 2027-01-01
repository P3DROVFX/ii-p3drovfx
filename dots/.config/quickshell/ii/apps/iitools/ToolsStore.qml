pragma Singleton
pragma ComponentBehavior: Bound

import QtQuick
import Quickshell
import Quickshell.Io
import qs.modules.common
import qs.services

/// Where the person is in the app, what they chose, and what the app says back.
Singleton {
    id: root

    // ── Place ───────────────────────────────────────────────────────────

    /// home | screen | camera | gallery | people | settings
    property string page: "home"
    /// "" | cards | devices | stats | contact | keyboard | deps | notifApps | mirror | apps | camera | mic
    property string sheet: ""
    /// The contact whose sheet is open.
    property string contact: ""
    /// What the install guide is about: mirror | camera | mic | "" (everything).
    property string depsFor: ""
    /// The settings category on screen.
    property string category: "link"
    property bool editing: false
    /// The photo or video open in the gallery ("" for the grid).
    property string photo: ""
    readonly property list<string> pages: ["home", "screen", "camera", "gallery", "people", "settings"]

    function go(page: string): void {
        if (!root.pages.includes(page))
            return;
        root.sheet = "";
        root.editing = false;
        root.photo = "";
        root.page = page;
    }
    function toggleSheet(name: string): void {
        root.sheet = root.sheet === name ? "" : name;
    }
    function openContact(id: string): void {
        root.contact = id;
        root.sheet = "contact";
    }
    function openDeps(what: string): void {
        root.depsFor = what;
        root.sheet = "deps";
    }
    function openPhoto(id: string): void {
        root.go("gallery");
        root.photo = id;
    }
    function openPairing(): void {
        root.go("settings");
        root.category = "link";
        PhoneLink.ask("link.pair");
    }

    // ── The phone ───────────────────────────────────────────────────────

    readonly property var phone: PhoneLink.device.active
    /// "" while the phone answers; otherwise why not: starting | noShell | off | unpaired | away
    readonly property string absence: !PhoneLink.online || !PhoneLink.loaded.device ? (PhoneLink.settled && !PhoneLink.online ? "noShell" : "starting")
        : PhoneLink.device.service === "off" ? "off"
        : !root.phone && PhoneLink.device.others.length === 0 ? "unpaired"
        : !root.phone?.reachable ? "away" : ""
    readonly property bool connected: root.absence === ""
    readonly property string phoneName: root.phone?.name || Translation.tr("Phone")
    /// The paired phone's id on ii tools, "" for a KDE Connect one: what its files are kept under.
    readonly property string phoneKey: root.phone?.id.startsWith("iitools:") ? root.phone.id.slice(8) : ""
    readonly property var routes: ({ wifi: { icon: "wifi", name: "Wi-Fi" }, usb: { icon: "usb", name: Translation.tr("USB cable") }, tailscale: { icon: "public", name: "Tailscale" } })
    readonly property var route: root.routes[root.phone?.route] ?? root.routes.wifi
    readonly property string linkLabel: PhoneLink.device.isIi ? Translation.tr("Connected · %1").arg(root.route.name) : `KDE Connect · ${root.route.name}`

    // The mirror, whoever is showing it: "idle" | "busy" | "live".
    readonly property string mirrorState: PhoneLink.mirror.window === "live" || PhoneLink.mirror.embed === "live" ? "live"
        : PhoneLink.mirror.window === "busy" || PhoneLink.mirror.embed === "busy" ? "busy" : "idle"
    /// The page has asked for the mirror inside the app.
    property bool mirrorHere: false
    readonly property bool cameraOn: PhoneLink.camera.state === "live"
    readonly property bool micOn: PhoneLink.mic.state === "live"

    /// Starts the mirror where the person likes it, or explains what is missing.
    function startMirror(): void {
        if (!PhoneLink.mirror.available)
            root.openDeps("mirror");
        else if (settings.embed) {
            root.go("screen");
            root.mirrorHere = true;
        } else {
            PhoneLink.ask("mirror.window");
        }
    }
    function stopMirror(): void {
        root.mirrorHere = false;
        PhoneLink.ask("mirror.stop");
    }
    function openMirrorWindow(): void {
        root.mirrorHere = false;
        PhoneLink.ask("mirror.window");
    }
    function toggleCamera(): void {
        if (PhoneLink.camera.state !== "idle")
            PhoneLink.ask("camera.stop");
        else if (!PhoneLink.camera.available)
            root.openDeps("camera");
        else
            PhoneLink.ask("camera.start");
    }
    function toggleMic(): void {
        if (PhoneLink.mic.state !== "idle")
            PhoneLink.ask("mic.stop");
        else if (!PhoneLink.mic.available)
            root.openDeps("mic");
        else
            PhoneLink.ask("mic.start");
    }
    function copy(text: string, said: string): void {
        Quickshell.clipboardText = text;
        root.say(said, true);
    }

    // ── Saying ──────────────────────────────────────────────────────────

    /// {text, ok} or null.
    property var notice: null
    function say(text: string, ok: bool): void {
        root.notice = { text: text, ok: ok };
        hide.restart();
    }
    Timer {
        id: hide
        interval: 3000
        onTriggered: root.notice = null
    }
    Connections {
        target: PhoneLink
        function onToasted(text, ok) {
            root.say(text, ok);
        }
        function onMirrorChanged() {
            // The mirror ended by itself, or failed: the stage is free again.
            if (root.mirrorHere && PhoneLink.mirror.error && PhoneLink.mirror.embed === "idle")
                root.mirrorHere = false;
        }
    }

    // ── What the app remembers ──────────────────────────────────────────

    readonly property alias settings: settings
    /// Home's cards as [id, size]: the first ones someone sees.
    readonly property var defaultCards: ["use:0", "now:0", "media:0", "photos:0", "apps:0", "clip:0", "transfers:0"]
    readonly property var cards: settings.cards.map(c => {
        const [id, size] = c.split(":");
        return { id: id, size: Number(size) || 0 };
    }).filter(c => root.cardKinds[c.id])
    function setCards(cards: var): void {
        settings.cards = cards.map(c => `${c.id}:${c.size}`);
    }
    /// Every card there is: sizes are [columns, rows] of the grid, the first one is where it starts.
    readonly property var cardKinds: ({
        use: { title: Translation.tr("Use on this PC"), about: Translation.tr("The phone's screen, camera and microphone"), icon: "devices", sizes: [[4, 3], [2, 3]] },
        now: { title: Translation.tr("Now on the phone"), about: Translation.tr("What is live and the notifications, with reply"), icon: "notifications", sizes: [[2, 6], [4, 4], [2, 4]] },
        media: { title: Translation.tr("Playing on the phone"), about: Translation.tr("The music, and a button to continue it on the PC"), icon: "music_note", sizes: [[2, 3], [4, 3]] },
        photos: { title: Translation.tr("Recent photos"), about: Translation.tr("The latest from the camera, and screenshots"), icon: "photo_library", sizes: [[2, 3], [4, 3], [4, 2]] },
        apps: { title: Translation.tr("Phone apps"), about: Translation.tr("The favorites, opened in a window"), icon: "apps", sizes: [[4, 2], [2, 3], [2, 2]] },
        clip: { title: Translation.tr("Copied on the phone"), about: Translation.tr("Text and images that came from there"), icon: "content_paste", sizes: [[2, 3], [2, 2]] },
        transfers: { title: Translation.tr("Transfers"), about: Translation.tr("Files going to the phone and coming from it"), icon: "swap_vert", sizes: [[2, 3], [4, 3], [2, 2]] },
        perf: { title: Translation.tr("Phone performance"), about: Translation.tr("Memory, storage and temperature"), icon: "monitoring", sizes: [[4, 2], [2, 4], [2, 2]] },
        people: { title: Translation.tr("Favorite contacts"), about: Translation.tr("Call or send a message"), icon: "contacts", sizes: [[2, 2]] },
        screentime: { title: Translation.tr("Screen time"), about: Translation.tr("Phone use today and over the week"), icon: "timelapse", sizes: [[2, 2], [2, 3]] }
    })
    readonly property var hiddenCards: Object.keys(root.cardKinds).filter(id => !root.cards.some(c => c.id === id))

    function moveCard(id: string, to: int): void {
        const list = root.cards.slice(), from = list.findIndex(c => c.id === id);
        const at = Math.max(0, Math.min(list.length - 1, to));
        if (from < 0 || from === at)
            return;
        list.splice(at, 0, list.splice(from, 1)[0]);
        root.setCards(list);
    }
    function resizeCard(id: string): void {
        root.setCards(root.cards.map(c => c.id === id ? { id: id, size: (c.size + 1) % root.cardKinds[id].sizes.length } : c));
    }
    function removeCard(id: string): void {
        root.setCards(root.cards.filter(c => c.id !== id));
    }
    function addCard(id: string): void {
        root.setCards([...root.cards, { id: id, size: 0 }]);
        root.say(Translation.tr("%1 is on Home").arg(root.cardKinds[id].title), true);
    }
    function resetCards(): void {
        settings.cards = root.defaultCards;
        root.say(Translation.tr("Home is back to how it came"), true);
    }

    FileView {
        path: `${Directories.appsState}/iitools.json`
        printErrors: false
        atomicWrites: true
        blockLoading: true
        onAdapterUpdated: if (PhoneLink.fixture === "") writeAdapter()
        onLoaded: {
            if (settings.offered.includes("transfers"))
                return;
            settings.offered = [...settings.offered, "transfers"];
            if (!root.cards.some(c => c.id === "transfers"))
                root.setCards([...root.cards, { id: "transfers", size: 0 }]);
        }
        JsonAdapter {
            id: settings
            property list<string> cards: ["use:0", "now:0", "media:0", "photos:0", "apps:0", "clip:0", "transfers:0"]
            /// Cards added to the app since, already put on a Home that was there before them.
            property list<string> offered: []
            /// The mirror opens inside the app; off, in scrcpy's own window. The sidebar has its own switch.
            property bool embed: true
            /// The webcam's picture shows on its page. Off at first: decoding video costs tens of MB.
            property bool watchCamera: false
        }
    }
}
