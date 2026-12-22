pragma Singleton
pragma ComponentBehavior: Bound

import QtQuick
import Quickshell
import qs.music

// Lyrics translation for the app (the shell's LyricsTranslation, fed by the app): the
// lyrics tab sets `sourceLines` (the lines it shows), the target language is the app's
// own preference. Unique lines go to Google's web translate endpoint in batches; the
// result maps each trimmed original line to its translation. Cached per song+language.
Singleton {
    id: root

    readonly property string language: MusicStore.lyricsTranslation
    // Set (bound) by the lyrics tab while it is open; [] otherwise.
    property var sourceLines: []
    readonly property var lines: {
        if (!root.language) return [];
        const source = Array.from(root.sourceLines || []);
        return Array.from(new Set(source.map(line => String(line ?? "").trim()).filter(Boolean)));
    }
    readonly property string requestKey: lines.length ? JSON.stringify([language, lines]) : ""
    readonly property var translations: requestKey && requestKey === resultKey ? result : null
    readonly property bool hasTranslations: translations !== null && Object.keys(translations).length > 0
    readonly property bool loading: requestKey !== "" && translations === null && !failed
    readonly property bool failed: requestKey !== "" && requestKey === failedKey

    property string resultKey: ""
    property var result: null
    property string failedKey: ""
    property var request: null
    property var cache: new Map()

    // Languages offered (the shell's list), each name in its own language.
    readonly property var languages: [
        ["Afrikaans", "af"], ["Bahasa Indonesia", "id"], ["Bahasa Melayu", "ms"],
        ["Bosanski", "bs"], ["Català", "ca"], ["Čeština", "cs"], ["Cymraeg", "cy"],
        ["Dansk", "da"], ["Deutsch", "de"], ["Eesti", "et"], ["English", "en"],
        ["Español", "es"], ["Euskara", "eu"], ["Filipino", "tl"], ["Français", "fr"],
        ["Gaeilge", "ga"], ["Galego", "gl"], ["Hrvatski", "hr"], ["Íslenska", "is"],
        ["Italiano", "it"], ["Latviešu", "lv"], ["Lietuvių", "lt"], ["Magyar", "hu"],
        ["Nederlands", "nl"], ["Norsk", "no"], ["Polski", "pl"],
        ["Português (Brasil)", "pt-BR"], ["Português (Portugal)", "pt-PT"],
        ["Română", "ro"], ["Shqip", "sq"], ["Slovenčina", "sk"], ["Slovenščina", "sl"],
        ["Suomi", "fi"], ["Svenska", "sv"], ["Tiếng Việt", "vi"], ["Türkçe", "tr"],
        ["Ελληνικά", "el"], ["Български", "bg"], ["Русский", "ru"], ["Српски", "sr"],
        ["Українська", "uk"], ["עברית", "he"], ["العربية", "ar"], ["فارسی", "fa"],
        ["اردو", "ur"], ["हिन्दी", "hi"], ["বাংলা", "bn"], ["தமிழ்", "ta"],
        ["ไทย", "th"], ["한국어", "ko"], ["中文（简体）", "zh-CN"],
        ["中文（繁體）", "zh-TW"], ["日本語", "ja"]
    ].map(entry => ({ label: entry[0], code: entry[1] }))

    function languageName(code: string): string {
        return root.languages.find(l => l.code === code)?.label ?? code;
    }

    function forLine(text): string {
        return root.translations?.[String(text ?? "").trim()] ?? "";
    }

    function cancel() {
        deadline.stop();
        const xhr = root.request;
        root.request = null;
        if (xhr)
            xhr.abort();
    }

    function retry() {
        root.cancel();
        root.failedKey = "";
        debounce.restart();
    }

    onRequestKeyChanged: {
        debounce.stop();
        root.cancel();
        root.failedKey = "";
        if (!root.requestKey)
            return;
        const cached = root.cache.get(root.requestKey);
        if (cached) {
            root.result = cached;
            root.resultKey = root.requestKey;
        } else {
            debounce.restart();
        }
    }

    Timer {
        id: debounce
        interval: 500
        onTriggered: {
            if (root.requestKey)
                root.translateBatch(root.requestKey, root.language, root.lines, 0, Object.create(null));
        }
    }

    Timer {
        id: deadline
        interval: 12000
        onTriggered: {
            root.cancel();
            root.failedKey = root.requestKey;
        }
    }

    function translateBatch(key, target, source, offset, translated) {
        if (offset === source.length) {
            root.cache.set(key, translated);
            if (root.cache.size > 16)
                root.cache.delete(root.cache.keys().next().value);
            root.result = translated;
            root.resultKey = key;
            return;
        }

        const fields = [];
        let chars = 0;
        for (let i = offset; i < source.length && fields.length < 32; i++) {
            const length = source[i].length;
            if (fields.length > 0 && chars + length > 4000)
                break;
            fields.push("q=" + encodeURIComponent(source[i]));
            chars += length;
        }

        const xhr = new XMLHttpRequest();
        root.request = xhr;
        xhr.onreadystatechange = () => {
            if (xhr.readyState !== XMLHttpRequest.DONE || root.request !== xhr || root.requestKey !== key)
                return;
            deadline.stop();
            root.request = null;
            try {
                const data = xhr.status === 200 ? JSON.parse(xhr.responseText) : null;
                if (!Array.isArray(data) || data.length !== fields.length)
                    throw new Error("Invalid translation response");
                for (let i = 0; i < data.length; i++) {
                    const text = Array.isArray(data[i]) ? data[i][0] : data[i];
                    if (typeof text !== "string")
                        throw new Error("Invalid translated line");
                    const original = source[offset + i];
                    if (text.trim() && text.trim() !== original)
                        translated[original] = text.trim();
                }
            } catch (_) {
                root.failedKey = key;
                return;
            }
            root.translateBatch(key, target, source, offset + fields.length, translated);
        };

        // The web endpoint accepts repeated q fields and returns them in input order.
        xhr.open("POST", "https://translate.googleapis.com/translate_a/t?client=gtx&sl=auto&tl="
            + encodeURIComponent(target));
        xhr.setRequestHeader("Content-Type", "application/x-www-form-urlencoded");
        deadline.restart();
        xhr.send(fields.join("&"));
    }
}
