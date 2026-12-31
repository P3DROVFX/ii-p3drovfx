pragma Singleton
pragma ComponentBehavior: Bound

import QtQuick
import Quickshell
import qs.modules.common
import qs.services

/**
 * Every option of the phone, as data: the settings page and the option sheets draw the same rows
 * (components/OptionRows.qml), and each one lives once, here.
 *
 * A row is { type, path, title, … }:
 *   toggle  on/off; `invert` shows the opposite, `on`/`off` name the two values when not booleans
 *   slider, stepper  from, to, step, show(value)
 *   field   placeholder
 *   choice  options: [{ value, label, icon }]
 *   choices the same, several at once
 *   button  button, icon, run(); `confirm` asks for a second press
 *   code    placeholder, run(text) on Enter: a field that keeps nothing
 *   info    value()
 * `path` is the option in the shell's config.json ("app.…" is the app's own). `description`, `value`,
 * `when` (is it shown) and `disabled` may be functions: they are read as bindings.
 */
Singleton {
    id: root

    function read(row: var): var {
        if (row.path === "app.embed")
            return ToolsStore.settings.embed;
        return PhoneLink.option(row.path, row.fallback);
    }
    function write(row: var, value: var): void {
        if (row.path === "app.embed")
            ToolsStore.settings.embed = value;
        else if (row.write)
            row.write(value);
        else
            PhoneLink.setOption(row.path, value);
    }
    function on(path: string): bool {
        return PhoneLink.option(path, false) === true;
    }

    readonly property var tr: Translation.tr
    readonly property string phoneAddress: String(PhoneLink.device.wireless || ToolsStore.phone?.address || "").replace(/:\d+$/, "")
    readonly property bool droidcam: PhoneLink.camera.backend !== "ii"
    readonly property bool micByLink: PhoneLink.mic.backend === "ii" && !root.on("iiTools.mic.useDroidcam")

    function _toggle(path, title, description, more): var {
        return Object.assign({ type: "toggle", path: path, title: title, description: description ?? "" }, more);
    }
    function _button(title, description, button, icon, run, more): var {
        return Object.assign({ type: "button", title: title, description: description, button: button, icon: icon, run: run }, more);
    }
    function _port(path, title, when): var {
        return { type: "stepper", path: path, title: title, from: 1024, to: 65535, step: 1, when: when };
    }
    readonly property var _plain: v => String(v)

    readonly property var effects: [
        root._toggle("phone.microphone.noiseSuppression", tr("Noise suppression"), ""),
        root._toggle("phone.microphone.echoCancellation", tr("Echo cancellation"), ""),
        root._toggle("phone.microphone.autoGainControl", tr("Auto gain control"), "")
    ]
    readonly property var micConnection: [
        { type: "choice", path: "phone.microphone.connection", title: tr("Connection type"), options: [{ value: "wifi", label: "Wi-Fi", icon: "wifi" }, { value: "usb", label: "USB", icon: "usb" }] },
        { type: "field", path: "phone.microphone.wifiIp", title: tr("Phone IP"), placeholder: tr("Auto-detect from the paired phone"), when: () => PhoneLink.option("phone.microphone.connection", "wifi") === "wifi" },
        root._port("phone.microphone.port", tr("Port"))
    ]

    readonly property var sections: ({
        // ── The screen ──
        mirror: { title: tr("Mirror"), icon: "smart_display", rows: [
            root._toggle("app.embed", tr("Mirror inside the app"), "", { help: tr("On, the phone's screen shows on the Screen and apps page, touch and keyboard included. Off, it opens as a separate scrcpy window.") }),
            root._toggle("phone.scrcpy.stayAwake", tr("Stay awake")),
            root._toggle("phone.scrcpy.turnScreenOff", tr("Turn screen off")),
            root._toggle("phone.scrcpy.noPowerOn", tr("No power on device")),
            root._toggle("phone.scrcpy.noAudio", tr("No audio forwarding")),
            root._toggle("phone.scrcpy.showTouches", tr("Show touches")),
            root._toggle("phone.scrcpy.fullscreen", tr("Fullscreen")),
            root._toggle("phone.scrcpy.alwaysOnTop", tr("Always on top")),
            root._toggle("phone.scrcpy.showTerminal", tr("Show terminal window"))
        ] },
        image: { title: tr("Image"), icon: "video_settings", rows: [
            { type: "slider", path: "phone.scrcpy.maxSize", title: tr("Resolution limit"), from: 0, to: 3840, step: 120, show: v => v ? `${v} px` : tr("Native") },
            { type: "slider", path: "phone.scrcpy.maxFps", title: tr("Frame rate"), from: 0, to: 120, step: 5, show: v => v ? `${v} fps` : tr("Native") },
            { type: "slider", path: "phone.scrcpy.videoBuffer", title: tr("Video buffer"), from: 0, to: 1000, step: 10, show: v => `${v} ms` },
            { type: "field", path: "phone.scrcpy.bitRate", title: tr("Bitrate"), placeholder: tr("e.g. 20M, 8M") }
        ] },
        adb: { title: tr("ADB and wireless debugging"), icon: "wifi_tethering", rows: [
            root._toggle("phone.scrcpy.useWireless", tr("Use wireless debugging")),
            root._toggle("phone.scrcpy.manageAdbConnection", tr("Keep the ADB connection alive"), () => root.on("phone.scrcpy.manageAdbConnection") ? "" : tr("Left to another service on this computer"), { help: tr("On, the shell reconnects ADB when the phone's port changes, drops dead connections and pins the port if asked.") }),
            root._toggle("phone.scrcpy.autoWirelessIp", tr("Auto-detect IP"), () => root.phoneAddress, { when: () => root.on("phone.scrcpy.useWireless") && root.on("phone.scrcpy.manageAdbConnection") }),
            { type: "field", path: "phone.scrcpy.wirelessIp", title: tr("Phone IP"), placeholder: tr("e.g. 192.168.1.50"), when: () => root.on("phone.scrcpy.useWireless") && root.on("phone.scrcpy.manageAdbConnection") && !root.on("phone.scrcpy.autoWirelessIp") },
            { type: "field", path: "phone.scrcpy.wirelessPort", title: tr("Port"), placeholder: "5555", when: () => root.on("phone.scrcpy.useWireless") && root.on("phone.scrcpy.manageAdbConnection") && !root.on("phone.scrcpy.autoWirelessIp") },
            root._toggle("phone.scrcpy.pinAdbPort", tr("Pin ADB to port 5555"), () => PhoneLink.device.pinned ?? "", { help: tr("Wireless debugging changes port whenever ADB restarts on the phone. Pinning keeps one until the phone reboots; that port stays open on every network the phone joins.") }),
            root._button(tr("Connect wirelessly"), () => root.on("phone.scrcpy.autoWirelessIp") ? tr("With the address the shell found") : tr("With the IP and port above"), tr("Connect"), "wifi_tethering", () => PhoneLink.ask("device.connectWireless")),
            root._button(tr("Turn on over USB"), tr("Runs adb tcpip 5555 on the phone plugged in by cable"), tr("Turn on"), "usb", () => PhoneLink.ask("device.wireless")),
            root._button(tr("Phone IP on the network"), () => root.phoneAddress || tr("Not found yet"), tr("Copy IP"), "content_copy", () => ToolsStore.copy(root.phoneAddress, tr("IP copied")), { disabled: () => root.phoneAddress === "" })
        ] },
        wifi: { title: tr("Streaming over Wi-Fi"), icon: "network_wifi", rows: [
            root._toggle("phone.scrcpy.wireless.limit", tr("Lighter stream over Wi-Fi"), tr("Only without the USB cable"), { help: tr("Over Wi-Fi, lag comes from the radio, not the bandwidth. Fewer frames and a lower bit rate keep the stream short on the air, so touches answer sooner.") }),
            { type: "stepper", path: "phone.scrcpy.wireless.maxFps", title: tr("Wi-Fi max FPS"), from: 0, to: 120, step: 10, when: () => root.on("phone.scrcpy.wireless.limit") },
            { type: "field", path: "phone.scrcpy.wireless.bitRate", title: tr("Wi-Fi bitrate"), placeholder: tr("e.g. 14M"), when: () => root.on("phone.scrcpy.wireless.limit") },
            { type: "stepper", path: "phone.scrcpy.wireless.maxSize", title: tr("Wi-Fi max size"), from: 0, to: 3840, step: 160, when: () => root.on("phone.scrcpy.wireless.limit") },
            { type: "choice", path: "phone.scrcpy.wireless.codec", title: tr("Wi-Fi video codec"), options: [{ value: "auto", label: tr("Auto") }, { value: "h265", label: "H.265" }, { value: "h264", label: "H.264" }], help: tr("H.265 needs roughly half the bit rate of H.264 for the same sharpness over Wi-Fi. Auto uses H.265 when the phone has an HEVC encoder and falls back to H.264 if not.") },
            root._toggle("phone.scrcpy.autoResume", tr("Reopen windows after a drop"), "", { help: tr("Reopens the same mirror or app window here once the phone answers again. Only affects windows on this machine, not what the phone is doing.") })
        ] },
        input: { title: tr("Input, clipboard & recording"), icon: "keyboard", rows: [
            root._toggle("phone.scrcpy.keyboardMode", tr("Hardware keyboard (UHID)"), "", { on: "uhid", off: "sdk", help: tr("The phone sees a real keyboard: accents, dead keys and shortcuts work. Set the phone's physical keyboard layout (Settings → General management → Physical keyboard) to match this PC's. Turn off if typing does nothing on your phone.") }),
            root._toggle("phone.scrcpy.clipboardSync", tr("Sync the clipboard while mirroring")),
            root._toggle("phone.scrcpy.recording.withAudio", tr("Record phone audio too")),
            { type: "field", path: "phone.scrcpy.recording.bitRate", title: tr("Recording bitrate"), placeholder: "24M" },
            { type: "stepper", path: "phone.scrcpy.recording.maxFps", title: tr("Recording FPS"), from: 0, to: 120, step: 5 },
            { type: "field", path: "phone.scrcpy.recording.folder", title: tr("Recordings folder"), placeholder: "~/Videos" },
            root._toggle("phone.remoteCommands", tr("Offer shell actions to the phone"), "", { help: tr("Lists mirror, record, media, mute, lock and suspend under KDE Connect → Run command on the phone. Your own commands there are kept.") })
        ] },

        // ── Android apps ──
        apps: { title: tr("Android apps"), icon: "apps", rows: [
            root._toggle("phone.scrcpy.appMode.enabled", tr("Enable Android App Mode"), tr("Needs scrcpy 4.0 or newer")),
            root._toggle("phone.scrcpy.appMode.showAppIcons", tr("Show real app icons"), "", { help: tr("Reads each app's launcher icon off the phone when you refresh the app list, then caches it. Apps without a cached icon keep a generic Android glyph."), extra: { icon: "delete_sweep", label: tr("Forget cached icons"), run: () => PhoneLink.ask("apps.forgetIcons") } }),
            { type: "choice", path: "phone.scrcpy.appMode.iconShape", title: tr("Icon shape"), when: () => root.on("phone.scrcpy.appMode.showAppIcons"), options: [
                { value: "circle", label: tr("Pixel"), icon: "circle" }, { value: "oneui", label: tr("Samsung One UI"), icon: "rounded_corner" }, { value: "ios", label: tr("iOS"), icon: "ios" },
                { value: "squircle", label: tr("Squircle"), icon: "crop_square" }, { value: "roundedSquare", label: tr("Rounded square"), icon: "square" }, { value: "square", label: tr("Square"), icon: "check_box_outline_blank" },
                { value: "sharpSquare", label: tr("Sharp square"), icon: "crop_din" }, { value: "teardrop", label: tr("Teardrop"), icon: "water_drop" }, { value: "cylinder", label: tr("Cylinder"), icon: "panorama_horizontal" }
            ] }
        ] },
        session: { title: tr("App session"), icon: "phonelink", rows: [
            root._toggle("phone.scrcpy.appMode.autoUnlock", tr("Unlock the phone automatically"), "", { help: tr("Dismisses the lock screen before opening the app. It only gets through when the phone already trusts this computer; otherwise a small mirror opens so it can be unlocked from here."), extra: { icon: "open_in_new", label: tr("Open Extend Unlock on the phone"), run: () => PhoneLink.ask("device.extendedUnlock") } }),
            { type: "choice", path: "phone.scrcpy.appMode.onSessionEnd", title: tr("When a session ends"), help: tr("What the phone does after you close the window."), options: [{ value: "home", label: tr("Home screen"), icon: "home" }, { value: "continue", label: tr("Keep the app"), icon: "phonelink" }, { value: "lock", label: tr("Lock"), icon: "lock" }] }
        ] },
        display: { title: tr("Virtual display"), icon: "desktop_windows", rows: [
            root._toggle("phone.scrcpy.appMode.flexDisplay", tr("Use a virtual second display"), "--flex-display", { help: tr("Launches apps in secondary virtual display. On Samsung Galaxy devices, this opens Samsung DeX. Disable to launch directly on main phone screen.") }),
            root._toggle("phone.scrcpy.appMode.keepActive", tr("Keep virtual display active")),
            root._toggle("phone.scrcpy.appMode.systemDecorations", tr("Show Android system decorations")),
            { type: "stepper", path: "phone.scrcpy.appMode.displayWidth", title: tr("Width"), from: 640, to: 2560, step: 80 },
            { type: "stepper", path: "phone.scrcpy.appMode.displayHeight", title: tr("Height"), from: 480, to: 1920, step: 60 },
            { type: "stepper", path: "phone.scrcpy.appMode.density", title: tr("Density (dpi)"), from: 120, to: 480, step: 20 }
        ] },

        // ── Camera and microphone ──
        camera: { title: tr("Camera"), icon: "videocam", rows: [
            root._toggle("iiTools.camera.useDroidcam", tr("Use DroidCam instead"), tr("With droidcam-cli, not ii tools"), { when: () => PhoneLink.device.isIi }),
            { type: "choice", path: "iiTools.camera.output", title: tr("Webcam output"), when: () => !root.droidcam, help: tr("Device: a virtual camera (v4l2loopback) every app lists. PipeWire: no kernel module, for OBS and apps that read cameras from PipeWire."), options: [{ value: "auto", label: tr("Auto"), icon: "auto_mode" }, { value: "v4l2", label: tr("Device"), icon: "videocam" }, { value: "pipewire", label: "PipeWire", icon: "graphic_eq" }] },
            { type: "choice", path: "phone.webcam.rotateDegrees", title: tr("Rotation"), options: [0, 90, 180, 270].map(d => ({ value: d, label: `${d}°` })), write: v => PhoneLink.ask("camera.rotate", v) },
            root._toggle("phone.webcam.mirrorHorizontally", tr("Mirror horizontally"), "", { read: () => PhoneLink.camera.mirrored === true, write: () => PhoneLink.ask("camera.mirror") }),
            { type: "choice", path: "phone.webcam.connection", title: tr("Connection"), when: () => root.droidcam, options: [{ value: "wifi", label: "Wi-Fi", icon: "wifi" }, { value: "usb", label: "USB", icon: "usb" }] },
            { type: "field", path: "phone.webcam.wifiIp", title: tr("Phone IP"), placeholder: tr("Auto-detect from the paired phone"), when: () => root.droidcam && PhoneLink.option("phone.webcam.connection", "wifi") === "wifi" },
            root._port("phone.webcam.port", tr("Port"), () => root.droidcam && PhoneLink.option("phone.webcam.connection", "wifi") === "wifi"),
            { type: "slider", path: "phone.webcam.fps", title: tr("Frame rate"), from: 10, to: 60, step: 5, show: v => `${v} fps`, when: () => root.droidcam }
        ] },
        mic: { title: tr("Microphone"), icon: "mic", rows: [
            root._toggle("iiTools.mic.useDroidcam", tr("Use scrcpy or DroidCam for the microphone"), tr("Instead of streaming over ii tools"), { when: () => PhoneLink.device.isIi }),
            root._toggle("phone.microphone.setAsDefault", tr("Set as default input"), "", { help: tr("Sets the phone as the default audio input while running. Other apps will use it automatically."), write: v => PhoneLink.ask("mic.default", v) }),
            ...root.effects.map(r => Object.assign({}, r, { when: () => root.micByLink })),
            ...root.micConnection.map(r => Object.assign({}, r, { when: () => !root.micByLink && (r.when?.() ?? true) }))
        ] },

        // ── What arrives ──
        notifications: { title: tr("Notifications"), icon: "notifications", rows: [
            root._toggle("phone.mirrorNotificationsToDesktop", tr("Show phone notifications with desktop ones"), "", { help: tr("On, they also pop up and stay in the sidebar's list. Off, they only show here and in the Phone tab.") }),
            root._toggle("iiTools.otp.enable", tr("Verification codes"), tr("A code that reaches the phone is copied here"), { when: () => root.on("iiTools.notifications.enable") }),
            root._toggle("iiTools.otp.autoCopy", tr("Copy codes automatically"), () => root.on("iiTools.otp.autoCopy") ? "" : tr("Off: the popup only offers Copy"), { when: () => root.on("iiTools.notifications.enable") && root.on("iiTools.otp.enable") }),
            root._button(tr("Apps that notify here"), () => {
                const apps = PhoneLink.link.notifApps ?? [];
                return apps.length ? tr("%1 of %2 blocked on this PC").arg(apps.filter(a => !a.allowed).length).arg(apps.length) : tr("The phone has not sent its list yet");
            }, tr("Choose"), "checklist", () => ToolsStore.sheet = "notifApps", { when: () => PhoneLink.device.isIi && root.on("iiTools.notifications.enable") })
        ] },
        dnd: { title: tr("Do Not Disturb"), icon: "do_not_disturb_on", rows: [
            root._toggle("iiTools.dnd.enable", tr("Sync Do Not Disturb"), tr("Keep silence states coordinated between phone and PC")),
            root._toggle("iiTools.dnd.phoneFollowsShell", tr("Phone follows PC Do Not Disturb"), "", { when: () => root.on("iiTools.dnd.enable") }),
            { type: "choices", path: "iiTools.dnd.modes", title: tr("Modes that silence the phone"), options: root._modes, when: () => root.on("iiTools.dnd.enable") && root.on("iiTools.dnd.phoneFollowsShell") && root._modes.length > 0 },
            root._toggle("iiTools.dnd.shellFollowsPhone", tr("PC follows phone Do Not Disturb"), "", { when: () => root.on("iiTools.dnd.enable") }),
            { type: "choice", path: "iiTools.dnd.phoneTurnsOn", title: tr("Phone Do Not Disturb triggers"), options: [{ value: "", label: tr("Do Not Disturb"), icon: "do_not_disturb_on" }, ...root._modes], when: () => root.on("iiTools.dnd.enable") && root.on("iiTools.dnd.shellFollowsPhone") }
        ] },
        calls: { title: tr("Calls"), icon: "call", rows: [
            root._toggle("iiTools.calls.enable", tr("Answer and dial from the PC")),
            root._toggle("iiTools.callAudio.enable", tr("Call audio on PC"), tr("The PC becomes the phone's headset during the call")),
            root._toggle("iiTools.callAudio.auto", tr("Calls on this PC automatically"), "", { when: () => root.on("iiTools.callAudio.enable") }),
            root._toggle("iiTools.calls.pauseMedia", tr("Pause media during calls"), tr("It plays again when the call ends"))
        ] },
        people: { title: tr("Contacts"), icon: "contacts", rows: [
            root._toggle("phone.contacts.enabled", tr("Sync contacts from phone")),
            root._toggle("phone.contacts.hideUnnamed", tr("Hide contacts without a name"), () => PhoneLink.contacts.hidden > 0 ? tr("%1 hidden").arg(PhoneLink.contacts.hidden) : "", { help: tr("The phone exports every number any app knows. Favorites are never hidden.") })
        ] },

        // ── The link ──
        service: { title: tr("Integration"), icon: "phonelink_ring", rows: [
            { type: "choice", path: "service", title: tr("Phone service"), read: () => PhoneLink.device.service, write: v => PhoneLink.ask("service", v), options: [{ value: "iiTools", label: "ii tools", icon: "phonelink_ring" }, { value: "kdeconnect", label: "KDE Connect", icon: "devices" }, { value: "off", label: tr("Off"), icon: "sync_disabled" }] }
        ] },
        reach: { title: tr("How the phone gets here"), icon: "route", rows: [
            root._toggle("iiTools.wol.enable", tr("Wake-on-LAN"), tr("Wakes this PC from the phone")),
            root._toggle("iiTools.tailscale.enable", tr("Away from home"), tr("On any network, through Tailscale")),
            root._toggle("iiTools.usb.enable", tr("USB cable"), () => ({ unauthorized: tr("Allow USB debugging on the phone"), noAdb: tr("Install adb to use the cable"), noApp: tr("Install ii tools on the phone"), ready: tr("Connected by cable") })[PhoneLink.link.usb] ?? tr("Works with no network at all"))
        ] },
        web: { title: tr("iPhone, iPad and other devices"), icon: "devices_other", rows: [
            root._toggle("iiTools.web.enable", tr("Web access"), () => root.on("iiTools.web.enable") ? "" : tr("Off: no device reaches this PC")),
            { type: "choice", path: "iiTools.web.mode", title: tr("Where it works"), options: [{ value: "local", label: tr("Home network"), icon: "home" }, { value: "tailscale", label: "Tailscale", icon: "public" }], when: () => root.on("iiTools.web.enable") },
            { type: "field", path: "iiTools.web.name", title: tr("Name of this PC"), placeholder: tr("Use letters and numbers."), when: () => root.on("iiTools.web.enable") && PhoneLink.option("iiTools.web.mode", "local") === "local" },
            root._toggle("iiTools.web.unlock", tr("Unlock from the web app"), "", { when: () => root.on("iiTools.web.enable") }),
            root._button(tr("Connect a device"), () => {
                const n = PhoneLink.link.web?.peers?.length ?? 0;
                return PhoneLink.link.web?.problem || (n ? tr("%1 devices paired").arg(n) : tr("No device paired yet"));
            }, tr("Open"), "open_in_new", () => PhoneLink.ask("settings.open", "iiTools"), { when: () => root.on("iiTools.web.enable") })
        ] },

        // ── Modules ──
        sharing: { title: tr("Media, clipboard and power"), icon: "sync_alt", rows: [
            root._toggle("iiTools.clipboard.history", tr("Clipboard history on phone")),
            root._toggle("dock.utilities.shelf.phoneRecents", tr("Phone media in Drop Shelf")),
            root._toggle("iiTools.screenshots.autoToPhone", tr("Send PC screenshots automatically")),
            root._toggle("iiTools.wallSync.enable", tr("Share the wallpaper with the phone")),
            root._toggle("iiTools.handoff.onLock", tr("Continue on the phone when locking"), tr("Videos and pages go on from the same point")),
            root._toggle("iiTools.remote.power", tr("Shut down and restart from phone"))
        ] },
        monitor: { title: tr("Phone as a monitor"), icon: "monitor", rows: [
            root._toggle("iiTools.screen.wireless", tr("Use over Wi-Fi"), tr("With the cable in, USB still comes first")),
            root._toggle("iiTools.screen.keepPcAudio", tr("Keep the PC's sound"))
        ] },

        // ── Diagnostics ──
        diagnostics: { title: tr("Connection & diagnostics"), icon: "troubleshoot", rows: [
            root._port("iiTools.port", tr("Port (TCP & UDP)")),
            { type: "info", title: tr("Helper status"), value: () => PhoneLink.link.running ? tr("running · pid %1").arg(PhoneLink.link.pid) : PhoneLink.link.present ? tr("standby") : tr("not installed") },
            { type: "info", title: tr("Addresses"), value: () => (PhoneLink.link.addresses ?? []).join(", ") || "—" },
            root._button(tr("Fingerprint"), () => String(PhoneLink.link.fingerprint ?? "").match(/.{1,4}/g)?.slice(0, 6).join(" ") ?? "—", tr("Copy"), "content_copy", () => ToolsStore.copy(PhoneLink.link.fingerprint, tr("Fingerprint copied")), { disabled: () => !PhoneLink.link.fingerprint }),
            root._button(tr("Firewall"), () => tr("Opens port %1 in ufw").arg(PhoneLink.option("iiTools.port", 47210)), tr("Copy command"), "terminal", () => {
                const port = PhoneLink.option("iiTools.port", 47210);
                ToolsStore.copy(`sudo ufw allow ${port}/tcp && sudo ufw allow ${port}/udp`, tr("Command copied"));
            })
        ] },
        helper: { title: tr("Link helper"), icon: "memory", rows: [
            root._button(tr("Ready-made version"), () => PhoneLink.link.build?.state === "ok" ? tr("Up to date with its source") : tr("Behind its source"), tr("Download"), "download", () => PhoneLink.ask("link.fetchHelper"), { disabled: () => PhoneLink.link.build?.busy === true || PhoneLink.link.build?.prebuilt === false }),
            root._button(tr("Build here"), tr("Needs Rust (cargo)"), () => PhoneLink.link.build?.busy ? tr("Building…") : tr("Rebuild"), "build", () => PhoneLink.ask("link.buildHelper"), { disabled: () => PhoneLink.link.build?.busy === true || PhoneLink.link.build?.cargo === false }),
            root._button(tr("Dependencies"), tr("scrcpy, FFmpeg, adb and PipeWire"), tr("Check"), "fact_check", () => {
                PhoneLink.ask("device.checkTools");
                ToolsStore.openDeps("");
            })
        ] },
        more: { title: tr("Goes on in Settings"), icon: "open_in_new", rows: [
            root._button(tr("Deck keys"), tr("Your own commands on the phone"), tr("Open"), "open_in_new", () => PhoneLink.ask("settings.open", "iiTools")),
            root._button("LocalSend", tr("Send and receive on the local network"), tr("Open"), "open_in_new", () => PhoneLink.ask("settings.open", "localSend"))
        ] }
    })
    // These two list what is paired, so they change by themselves.
    readonly property var phones: ({ title: tr("Paired phones"), icon: "smartphone", rows: PhoneLink.link.peers.map(p => root._button(p.name || tr("Phone"),
        p.online ? tr("Connected · %1").arg(p.address) : p.seen > 0 ? tr("Seen %1 ago").arg(ToolsFormat.ago(p.seen)) : tr("Not seen yet"), tr("Unpair"), "link_off", () => PhoneLink.ask("link.unpair", p.id), { confirm: true })) })
    readonly property var pcs: ({ title: tr("Other PCs"), icon: "computer", rows: [
        root._toggle("iiTools.pcLink.enable", tr("Link with other PCs"), tr("Directly, without the phone in between")),
        root._toggle("iiTools.pcLink.clipboard", tr("Universal clipboard"), "", { when: () => root.on("iiTools.pcLink.enable") }),
        ...PhoneLink.link.pcs.map(pc => root._button(pc.name || "PC", pc.online ? tr("Connected") : tr("Offline"), pc.online ? tr("Unpair") : tr("Wake"), pc.online ? "link_off" : "power_settings_new",
            () => PhoneLink.ask(pc.online ? "pc.unpair" : "pc.wake", pc.id), { confirm: pc.online })),
        root._button(tr("Show a code"), PhoneLink.link.pcCode ? tr("Code: %1").arg(PhoneLink.link.pcCode) : tr("The code is valid for 2 minutes"), PhoneLink.link.pcCode ? tr("Close") : tr("Show code"), "pin", () => PhoneLink.ask("pc.code", !PhoneLink.link.pcCode), { when: () => root.on("iiTools.pcLink.enable") }),
        root._button(tr("I have a code"), PhoneLink.link.pcLooking ? tr("Looking for PCs on this network…") : PhoneLink.link.pcFound.length ? tr("Type the code the other PC shows, then press Enter") : tr("Looks for PCs that show a code on this network"), tr("Look"), "search", () => PhoneLink.ask("pc.look"), { when: () => root.on("iiTools.pcLink.enable") }),
        ...PhoneLink.link.pcFound.map((pc, i) => ({ type: "code", title: pc.name || pc.addr, placeholder: "000 000", run: text => PhoneLink.ask("pc.join", i, text.replace(/\D/g, "")) }))
    ] })
    function section(id: string): var {
        return id === "phones" ? root.phones : id === "pcs" ? root.pcs : root.sections[id];
    }
    readonly property var _modes: (Config.options?.modes?.modes ?? []).map(m => ({ value: m.id, label: m.name, icon: m.icon || "tune" }))

    /// The settings page's tabs, and what each one holds.
    readonly property var categories: [
        { id: "link", name: tr("Connection"), icon: "phonelink_ring", sections: ["service", "phones", "reach", "web", "pcs"] },
        { id: "screen", name: tr("Screen"), icon: "smart_display", sections: ["mirror", "image", "input", "adb", "wifi"] },
        { id: "apps", name: tr("Apps"), icon: "apps", sections: ["apps", "session", "display"] },
        { id: "av", name: tr("Camera and mic"), icon: "videocam", sections: ["camera", "mic"] },
        { id: "people", name: tr("Alerts and contacts"), icon: "notifications", sections: ["notifications", "dnd", "calls", "people"] },
        { id: "modules", name: tr("Modules"), icon: "extension", sections: ["sharing", "monitor"] },
        { id: "diagnostics", name: tr("Diagnostics"), icon: "troubleshoot", sections: ["diagnostics", "helper", "more"] }
    ]
    /// What the option sheets of a page hold.
    readonly property var sheets: ({
        mirror: ["mirror", "image", "adb", "wifi", "input"],
        apps: ["apps", "session", "display"],
        camera: ["camera"],
        mic: ["mic"]
    })

    /// The switches of what ii tools does, as tiles: [icon, name, what it is, path].
    readonly property var modules: [
        { name: tr("Phone sync"), about: tr("What the phone sends to this PC."), list: [
            ["local_shipping", tr("Live updates"), tr("Deliveries and rides under way"), "iiTools.liveUpdates.enable"],
            ["cast_connected", tr("PC live updates"), tr("Recordings and tasks under way on the PC"), "iiTools.pcLive.enable"],
            ["notifications", tr("Notifications"), tr("With images, actions and reply"), "iiTools.notifications.enable"],
            ["call", tr("Calls"), tr("Answer, decline and dial without ADB"), "iiTools.calls.enable"],
            ["headset_mic", tr("Call audio on PC"), tr("The PC becomes the phone's headset"), "iiTools.callAudio.enable"],
            ["contact_phone", tr("Phone data"), tr("Contacts, battery and signal"), "iiTools.phoneData.enable"],
            ["calendar_month", tr("Phone calendar"), tr("Google, Samsung and Outlook"), "iiTools.calendar.enable"],
            ["screenshot", tr("Screenshots"), tr("Shared between the phone and the PC"), "iiTools.screenshots.enable"],
            ["timelapse", tr("Screen time"), tr("Phone use next to the PC's"), "iiTools.usage.enable"],
            ["cardiology", tr("Vitals"), tr("Steps and sleep in ii Vitals"), "iiTools.vitals.enable"]
        ] },
        { name: tr("Control, media & sharing"), about: tr("What the phone does on this PC, and what the two share."), list: [
            ["settings_remote", tr("Remote control"), tr("Lock, workspaces and presets"), "iiTools.remote.enable"],
            ["tune", tr("PC audio"), tr("Outputs, volume per app and EasyEffects"), "iiTools.audio.enable"],
            ["music_note", tr("Phone media"), tr("On the island, in widgets and here"), "iiTools.media.enable"],
            ["play_circle", tr("PC media"), tr("Controls on the phone's lock screen"), "iiTools.pcMedia.enable"],
            ["folder_shared", tr("Phone files"), tr("Browse them while connected"), "iiTools.files.enable"],
            ["photo_library", tr("Gallery"), tr("The phone's photos and videos"), "iiTools.gallery.enable"],
            ["videocam", tr("Phone as webcam"), tr("Its camera in any app"), "iiTools.camera.enable"],
            ["mic", tr("Phone as microphone"), tr("An audio input of the PC"), "iiTools.mic.enable"],
            ["touch_app", tr("Touchpad & keyboard"), tr("Pointer and text from the phone"), "iiTools.touchpad.enable"],
            ["draw", tr("Drawing pad"), tr("The ink shows on the focused screen"), "iiTools.draw.enable"],
            ["co_present", tr("Presenter"), tr("Changes slides and points with a laser"), "iiTools.present.enable"],
            ["monitor", tr("Phone as a monitor"), tr("Extends or mirrors the PC"), "iiTools.screen.enable"],
            ["monitoring", tr("Performance panel"), tr("The PC's CPU, GPU and RAM on the phone"), "iiTools.perf.enable"],
            ["headphones", tr("Voice console"), tr("Discord calls"), "iiTools.voice.enable"],
            ["content_paste", tr("Clipboard"), tr("Text and images on both sides"), "iiTools.clipboard.enable"],
            ["move_to_inbox", tr("Send to PC"), tr("Links, notes and files"), "iiTools.share.enable"],
            ["wallpaper", tr("Wallpaper from phone"), tr("Applies pictures sent from there"), "iiTools.wallpaper.enable"],
            ["imagesmode", tr("Wallpaper on phone"), tr("Behind the PC's card in the app"), "iiTools.look.enable"],
            ["grid_view", tr("Deck"), tr("Keys for actions, apps and scripts"), "iiTools.deck.enable"]
        ] }
    ]
    readonly property var modulePaths: root.modules.reduce((all, g) => all.concat(g.list.map(m => m[3])), [])
    readonly property int modulesOn: root.modulePaths.filter(p => root.on(p)).length
}
