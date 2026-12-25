.pragma library

var _MOD_CTRL = 0x04000000;
var _MOD_SHIFT = 0x02000000;
var _MOD_ALT = 0x08000000;
var _MOD_META = 0x10000000;

var _KEY_SPACE = 0x20;
var _KEY_ESCAPE = 0x01000000;
var _KEY_BACKSPACE = 0x01000003;
var _KEY_LEFT = 0x01000012;
var _KEY_UP = 0x01000013;
var _KEY_RIGHT = 0x01000014;
var _KEY_DOWN = 0x01000015;

var _KEY_A = 0x41;
var _KEY_F = 0x46;
var _KEY_I = 0x49;
var _KEY_J = 0x4a;
var _KEY_K = 0x4b;
var _KEY_L = 0x4c;
var _KEY_M = 0x4d;
var _KEY_N = 0x4e;
var _KEY_O = 0x4f;
var _KEY_P = 0x50;
var _KEY_R = 0x52;
var _KEY_S = 0x53;
var _KEY_V = 0x56;
var _KEY_W = 0x57;

var _KEY_0 = 0x30;
var _KEY_9 = 0x39;
var _KEY_COMMA = 0x2c;
var _KEY_PERIOD = 0x2e;
var _KEY_BRACKETLEFT = 0x5b;
var _KEY_BRACKETRIGHT = 0x5d;
var _KEY_QUESTION = 0x3f;

function actionFor(event) {
    if (!event)
        return null;
    var mods = event.modifiers || 0;
    var ctrl = (mods & _MOD_CTRL) !== 0;
    var shift = (mods & _MOD_SHIFT) !== 0;
    var alt = (mods & _MOD_ALT) !== 0;
    var meta = (mods & _MOD_META) !== 0;
    var key = event.key || 0;
    var text = event.text || "";

    if (alt || meta)
        return null;

    if (ctrl) {
        if (key === _KEY_O)
            return shift ? "openFolder" : "open";
        if (key === _KEY_L && !shift)
            return "openUrl";
        if (key === _KEY_P && !shift)
            return "pip";
        if ((key === _KEY_COMMA || text === ",") && !shift)
            return "settings";
        if (key === _KEY_W && !shift)
            return "close";
        return null;
    }

    // Symbol keys matched by event.text first so non-US keyboard layouts work cleanly
    if (text === "?")
        return "shortcuts";
    if (text === "[")
        return "speedDown";
    if (text === "]")
        return "speedUp";
    if (text === ",")
        return "frameBack";
    if (text === ".")
        return "frameForward";

    if (key === _KEY_QUESTION)
        return "shortcuts";
    if (key === _KEY_BRACKETLEFT)
        return "speedDown";
    if (key === _KEY_BRACKETRIGHT)
        return "speedUp";
    if (key === _KEY_COMMA)
        return "frameBack";
    if (key === _KEY_PERIOD)
        return "frameForward";

    if (key === _KEY_SPACE || key === _KEY_K)
        return "playPause";
    if (key === _KEY_F)
        return "fullscreen";
    if (key === _KEY_ESCAPE)
        return "back";
    if (key === _KEY_LEFT)
        return shift ? "seekLongBack" : "seekShortBack";
    if (key === _KEY_RIGHT)
        return shift ? "seekLongForward" : "seekShortForward";
    if (key === _KEY_J)
        return "seekButtonBack";
    if (key === _KEY_L)
        return "seekButtonForward";
    if (key === _KEY_UP)
        return "volumeUp";
    if (key === _KEY_DOWN)
        return "volumeDown";
    if (key === _KEY_M)
        return "mute";
    if (key === _KEY_BACKSPACE)
        return "resetSpeed";
    if (key === _KEY_S)
        return "toggleSubtitles";
    if (key === _KEY_V)
        return "subtitlesSheet";
    if (key === _KEY_A)
        return "audioSheet";
    if (key === _KEY_P)
        return "queueSheet";
    if (key === _KEY_I)
        return "info";
    if (key === _KEY_N)
        return shift ? "previous" : "next";
    if (key === _KEY_R)
        return "loop";

    if (!shift && key >= _KEY_0 && key <= _KEY_9)
        return "seekPercent:" + (key - _KEY_0) * 10;

    return null;
}

function list() {
    return [
        {
            title: "Playback",
            items: [
                { keys: "Space / K", action: "playPause", label: "Play or pause" },
                { keys: "← / →", action: "seekShort", label: "Seek back or forward" },
                { keys: "Shift + ← / →", action: "seekLong", label: "Long seek" },
                { keys: "J / L", action: "seekButton", label: "Skip 10 s" },
                { keys: ", / .", action: "frameStep", label: "Previous or next frame" },
                { keys: "[ / ]", action: "speed", label: "Slower or faster" },
                { keys: "Backspace", action: "resetSpeed", label: "Reset speed" },
                { keys: "R", action: "loop", label: "Repeat video" },
                { keys: "0–9", action: "seekPercent", label: "Jump to 0%–90%" }
            ]
        },
        {
            title: "Audio & Subtitles",
            items: [
                { keys: "↑ / ↓", action: "volume", label: "Volume up or down" },
                { keys: "M", action: "mute", label: "Mute or unmute" },
                { keys: "S", action: "toggleSubtitles", label: "Show or hide subtitles" },
                { keys: "V", action: "subtitlesSheet", label: "Subtitles" },
                { keys: "A", action: "audioSheet", label: "Audio tracks" }
            ]
        },
        {
            title: "View & Queue",
            items: [
                { keys: "F", action: "fullscreen", label: "Fullscreen" },
                { keys: "Esc", action: "back", label: "Back or exit fullscreen" },
                { keys: "P", action: "queueSheet", label: "Queue" },
                { keys: "N / Shift + N", action: "nextPrev", label: "Next or previous video" },
                { keys: "I", action: "info", label: "Media info" },
                { keys: "Ctrl + P", action: "pip", label: "Picture-in-Picture" }
            ]
        },
        {
            title: "Files & App",
            items: [
                { keys: "Ctrl + O", action: "open", label: "Open file" },
                { keys: "Ctrl + Shift + O", action: "openFolder", label: "Open folder" },
                { keys: "Ctrl + L", action: "openUrl", label: "Open URL" },
                { keys: "Ctrl + ,", action: "settings", label: "Settings" },
                { keys: "Ctrl + W", action: "close", label: "Close" },
                { keys: "?", action: "shortcuts", label: "Keyboard shortcuts" }
            ]
        }
    ];
}
