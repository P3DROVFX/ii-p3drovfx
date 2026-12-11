pragma Singleton
pragma ComponentBehavior: Bound

import QtQuick
import Quickshell
import qs.modules.common

Singleton {
    id: root

    property var _instantiatedModels: ({})
    property var _componentCache: ({})
    property int _instantiatedCount: 0
    property bool suspended: true

    readonly property bool hasInstantiatedModels: root._instantiatedCount > 0

    function ensureLoaded(): void {
        if (!root.suspended)
            return;
        for (const entry of root.allEntries)
            root.getModel(entry.id);
        root.suspended = false;
    }

    function getModel(id: string): var {
        if (root._instantiatedModels[id])
            return root._instantiatedModels[id];
        let comp = root._componentCache[id];
        if (!comp) {
            const relUrl = root._modelUrlMap[id];
            if (!relUrl)
                return null;
            comp = Qt.createComponent(Qt.resolvedUrl(relUrl));
            if (!comp || comp.status === Component.Error) {
                if (comp)
                    console.warn("[QuickToggleRegistry] Failed to load", relUrl, comp.errorString());
                return null;
            }
            root._componentCache[id] = comp;
        }
        const m = comp.createObject(root);
        if (m) {
            root._instantiatedModels[id] = m;
            root._instantiatedCount = Object.keys(root._instantiatedModels).length;
            return m;
        }
        return null;
    }

    /**
     * Match quick toggles against a lowercased query without instantiating
     * non-matching toggle models (and the backing services they pull in).
     */
    function matchEntries(queryLower: string): var {
        const q = String(queryLower ?? "").trim().toLowerCase();
        if (q.length === 0)
            return [];
        const hidden = Config.options.search.modules.quickToggles.hidden ?? [];
        const matched = [];
        for (let i = 0; i < root.allEntries.length; i++) {
            const entry = root.allEntries[i];
            if (hidden.includes(entry.id))
                continue;
            const hit = entry.keywords.some(keyword => keyword.includes(q))
                || entry.id.toLowerCase().includes(q);
            if (!hit)
                continue;
            const model = root.getModel(entry.id);
            if (!model || !model.available)
                continue;
            matched.push({ id: entry.id, keywords: entry.keywords, model: model });
        }
        return matched;
    }

    function purge(): void {
        // Disable the reactive entries binding before clearing its model map;
        // otherwise evaluating entry.model creates every model again on purge.
        root.suspended = true;
        for (const id in root._instantiatedModels) {
            const m = root._instantiatedModels[id];
            if (m && typeof m.destroy === "function") {
                m.destroy();
            }
        }
        root._instantiatedModels = ({});
        root._instantiatedCount = 0;
        for (const id in root._componentCache) {
            const c = root._componentCache[id];
            if (c && typeof c.destroy === "function")
                c.destroy();
        }
        root._componentCache = ({});
    }

    readonly property var _modelUrlMap: ({
        "network": "../modules/common/models/quickToggles/NetworkToggle.qml",
        "bluetooth": "../modules/common/models/quickToggles/BluetoothToggle.qml",
        "vpn": "../modules/common/models/quickToggles/VpnToggle.qml",
        "tailscale": "../modules/common/models/quickToggles/TailscaleToggle.qml",
        "kdeConnect": "../modules/common/models/quickToggles/KdeConnectToggle.qml",
        "dnsOverTls": "../modules/common/models/quickToggles/DnsOverTlsToggle.qml",
        "idleInhibitor": "../modules/common/models/quickToggles/IdleInhibitorToggle.qml",
        "easyEffects": "../modules/common/models/quickToggles/EasyEffectsToggle.qml",
        "nightLight": "../modules/common/models/quickToggles/NightLightToggle.qml",
        "darkMode": "../modules/common/models/quickToggles/DarkModeToggle.qml",
        "cloudflareWarp": "../modules/common/models/quickToggles/CloudflareWarpToggle.qml",
        "gameMode": "../modules/common/models/quickToggles/GameModeToggle.qml",
        "screenSnip": "../modules/common/models/quickToggles/ScreenSnipToggle.qml",
        "screenRecord": "../modules/common/models/quickToggles/ScreenRecordToggle.qml",
        "liveDraw": "../modules/common/models/quickToggles/LiveDrawToggle.qml",
        "colorPicker": "../modules/common/models/quickToggles/ColorPickerToggle.qml",
        "videoEditor": "../modules/common/models/quickToggles/VideoEditorToggle.qml",
        "onScreenKeyboard": "../modules/common/models/quickToggles/OnScreenKeyboardToggle.qml",
        "mic": "../modules/common/models/quickToggles/MicToggle.qml",
        "audio": "../modules/common/models/quickToggles/AudioToggle.qml",
        "notifications": "../modules/common/models/quickToggles/NotificationToggle.qml",
        "autoDnd": "../modules/common/models/quickToggles/AutoDndToggle.qml",
        "powerProfile": "../modules/common/models/quickToggles/PowerProfilesToggle.qml",
        "musicRecognition": "../modules/common/models/quickToggles/MusicRecognitionToggle.qml",
        "discordVoice": "../modules/common/models/quickToggles/DiscordVoiceToggle.qml",
        "phoneCamera": "../modules/common/models/quickToggles/PhoneCameraToggle.qml",
        "phoneMic": "../modules/common/models/quickToggles/PhoneMicToggle.qml",
        "phoneMirror": "../modules/common/models/quickToggles/PhoneMirrorToggle.qml",
        "speedTest": "../modules/common/models/quickToggles/SpeedTestToggle.qml",
        "antiFlashbang": "../modules/common/models/quickToggles/AntiFlashbangToggle.qml",
        "screenShader": "../modules/common/models/quickToggles/ScreenShaderToggle.qml",
        "soundcoreAnc": "../modules/common/models/quickToggles/SoundcoreAncToggle.qml",
        "systemSounds": "../modules/common/models/quickToggles/SystemSoundsToggle.qml",
        "localSend": "../modules/common/models/quickToggles/LocalSendToggle.qml",
        "keyboardBacklight": "../modules/common/models/quickToggles/KeyboardBacklightToggle.qml",
        "laptopKeyboard": "../modules/common/models/quickToggles/LaptopKeyboardToggle.qml",
        "modes": "../modules/common/models/quickToggles/ModesToggle.qml",
        "smartDevices": "../modules/common/models/quickToggles/SmartDevicesToggle.qml"
    })

    readonly property var allEntries: [
        { id: "network", keywords: ["internet", "wifi", "wi-fi", "network", "rede"], get model() { return root.getModel("network"); } },
        { id: "bluetooth", keywords: ["bluetooth", "bt", "fone"], get model() { return root.getModel("bluetooth"); } },
        { id: "vpn", keywords: ["vpn", "private", "rede privada"], get model() { return root.getModel("vpn"); } },
        { id: "tailscale", keywords: ["tailscale", "vpn", "mesh"], get model() { return root.getModel("tailscale"); } },
        { id: "kdeConnect", keywords: ["kde connect", "kdeconnect", "phone", "celular", "android", "device"], get model() { return root.getModel("kdeConnect"); } },
        { id: "dnsOverTls", keywords: ["dns", "tls", "secure dns", "dns over tls"], get model() { return root.getModel("dnsOverTls"); } },
        { id: "idleInhibitor", keywords: ["idle", "idle inhibitor", "keep awake", "sleep", "suspender"], get model() { return root.getModel("idleInhibitor"); } },
        { id: "easyEffects", keywords: ["easyeffects", "easy effects", "effects", "audio", "equalizer"], get model() { return root.getModel("easyEffects"); } },
        { id: "nightLight", keywords: ["night", "night light", "light", "luz noturna"], get model() { return root.getModel("nightLight"); } },
        { id: "darkMode", keywords: ["dark", "dark mode", "light", "tema escuro", "modo escuro"], get model() { return root.getModel("darkMode"); } },
        { id: "cloudflareWarp", keywords: ["warp", "cloudflare", "cloudflare warp", "vpn"], get model() { return root.getModel("cloudflareWarp"); } },
        { id: "gameMode", keywords: ["game", "game mode", "gaming", "jogo", "modo jogo"], get model() { return root.getModel("gameMode"); } },
        { id: "screenSnip", keywords: ["screenshot", "screen snip", "snip", "captura"], get model() { return root.getModel("screenSnip"); } },
        { id: "screenRecord", keywords: ["record", "screen record", "gravar", "screen"], get model() { return root.getModel("screenRecord"); } },
        { id: "liveDraw", keywords: ["draw", "live draw", "desenhar", "annotate", "anotar", "pen", "caneta"], get model() { return root.getModel("liveDraw"); } },
        { id: "colorPicker", keywords: ["color", "color picker", "picker", "cor"], get model() { return root.getModel("colorPicker"); } },
        { id: "videoEditor", keywords: ["video", "video editor", "editor", "editar"], get model() { return root.getModel("videoEditor"); } },
        { id: "onScreenKeyboard", keywords: ["keyboard", "on-screen keyboard", "teclado", "osk"], get model() { return root.getModel("onScreenKeyboard"); } },
        { id: "mic", keywords: ["microphone", "mic", "microfone", "mute"], get model() { return root.getModel("mic"); } },
        { id: "audio", keywords: ["audio", "sound", "volume", "som"], get model() { return root.getModel("audio"); } },
        { id: "notifications", keywords: ["notifications", "do not disturb", "dnd", "notificacoes", "notificações"], get model() { return root.getModel("notifications"); } },
        { id: "autoDnd", keywords: ["auto dnd", "focus", "nao perturbe", "não perturbe"], get model() { return root.getModel("autoDnd"); } },
        { id: "powerProfile", keywords: ["power", "power profile", "battery", "energia", "desempenho"], get model() { return root.getModel("powerProfile"); } },
        { id: "musicRecognition", keywords: ["music", "music recognition", "shazam", "recognition", "musica", "música"], get model() { return root.getModel("musicRecognition"); } },
        { id: "discordVoice", keywords: ["discord", "discord voice", "voice", "call", "mute", "deafen"], get model() { return root.getModel("discordVoice"); } },
        { id: "phoneCamera", keywords: ["phone", "phone camera", "camera", "webcam", "droidcam"], get model() { return root.getModel("phoneCamera"); } },
        { id: "phoneMic", keywords: ["phone", "phone mic", "microphone", "mic"], get model() { return root.getModel("phoneMic"); } },
        { id: "phoneMirror", keywords: ["phone", "phone mirror", "mirror", "scrcpy", "screen", "espelhamento", "celular", "tela"], get model() { return root.getModel("phoneMirror"); } },
        { id: "speedTest", keywords: ["speed", "speed test", "test", "internet", "bandwidth"], get model() { return root.getModel("speedTest"); } },
        { id: "antiFlashbang", keywords: ["flash", "anti-flashbang", "antiflashbang", "brightness", "brilho"], get model() { return root.getModel("antiFlashbang"); } },
        { id: "screenShader", keywords: ["shader", "screen shader", "screen", "tela"], get model() { return root.getModel("screenShader"); } },
        { id: "soundcoreAnc", keywords: ["anc", "soundcore", "noise", "cancelamento"], get model() { return root.getModel("soundcoreAnc"); } },
        { id: "systemSounds", keywords: ["system sounds", "sons", "sistema"], get model() { return root.getModel("systemSounds"); } },
        { id: "localSend", keywords: ["localsend", "local send", "send", "enviar"], get model() { return root.getModel("localSend"); } },
        { id: "keyboardBacklight", keywords: ["backlight", "keyboard backlight", "keyboard", "teclado"], get model() { return root.getModel("keyboardBacklight"); } },
        { id: "laptopKeyboard", keywords: ["laptop", "laptop keyboard", "keyboard", "teclado", "builtin", "internal"], get model() { return root.getModel("laptopKeyboard"); } },
        { id: "modes", keywords: ["modes", "modos", "routines", "rotinas"], get model() { return root.getModel("modes"); } },
        { id: "smartDevices", keywords: ["smart", "smart devices", "tuya", "devices", "light", "led", "lampada", "lâmpada", "fita", "casa"], get model() { return root.getModel("smartDevices"); } }
    ]

    readonly property var entries: root.suspended ? [] : root.allEntries.filter(entry => entry.model?.available && !Config.options.search.modules.quickToggles.hidden.includes(entry.id))
    readonly property int revision: root._instantiatedCount === 0 ? 0 : Object.keys(root._instantiatedModels).reduce((value, id) => {
        const m = root._instantiatedModels[id];
        return value + (m?.toggled ? 1 : 0) + String(m?.statusText ?? "").length;
    }, 0)
}
