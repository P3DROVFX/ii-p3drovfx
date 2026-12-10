pragma Singleton
pragma ComponentBehavior: Bound

import QtQuick
import Quickshell
import qs.modules.common

Singleton {
    id: root

    readonly property var options: Config.options.background.mediaMode
    readonly property string language: options.lyricsTranslationLanguage
    readonly property bool useSyncedLyrics: LyricsService.hasSyncedLines
    readonly property var lines: {
        if (!root.language || !root.options.showLyrics || LyricsService.mediaModeOpenCount === 0)
            return [];
        const source = root.useSyncedLyrics
            ? LyricsService.syncedLines.map(line => line.text)
            : LyricsService.plainLyrics.split("\n");
        return Array.from(new Set(source.map(line => String(line ?? "").trim()).filter(Boolean)));
    }
    readonly property string requestKey: lines.length ? JSON.stringify([language, lines]) : ""
    readonly property var translations: requestKey && requestKey === resultKey ? result : null
    readonly property bool hasTranslations: translations !== null && Object.keys(translations).length > 0
    readonly property bool failed: requestKey !== "" && requestKey === failedKey

    property string resultKey: ""
    property var result: null
    property string failedKey: ""
    property var request: null
    property var cache: new Map()

    function forLine(text: string): string {
        return root.translations?.[text.trim()] ?? "";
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
