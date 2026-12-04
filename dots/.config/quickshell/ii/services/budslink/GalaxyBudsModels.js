/**
 * GalaxyBudsModels.js
 *
 * Feature capability matrix and option definitions for Samsung Galaxy Buds
 * models managed by BudsLink (`galaxy-buds-list` GSettings schema).
 */
.pragma library

const EQ_PRESETS = [
    { key: "off", label: "Off", value: 255 },
    { key: "bassBoost", label: "Bass Boost", value: 0 },
    { key: "soft", label: "Soft", value: 1 },
    { key: "dynamic", label: "Dynamic", value: 2 },
    { key: "clear", label: "Clear", value: 3 },
    { key: "trebleBoost", label: "Treble Boost", value: 4 }
];

const WEAR_DETECTION_OPTIONS = [
    { label: "Default", description: "Keep default media playback behavior", value: 0 },
    { label: "Both in ear", description: "Resume with both earbuds, pause if any is removed", value: 1 },
    { label: "Any in ear", description: "Resume with any earbud, pause if both are removed", value: 2 }
];

const VOICE_DURATION_OPTIONS = [
    { label: "5 seconds", value: 0 },
    { label: "10 seconds", value: 1 },
    { label: "15 seconds", value: 2 }
];

const LIGHTING_OPTIONS = [
    { label: "Blinking", value: 2 },
    { label: "Fade in and out", value: 3 },
    { label: "Steady", value: 1 }
];

const TOUCH_OPTION_LABELS = {
    voiceAssistant: "Voice Assistant",
    quickAmbientSound: "Quick Ambient Sound",
    volume: "Volume Control",
    ambientSound: "Ambient Sound",
    spotifySpotOn: "Spotify",
    noiseControl: "Noise Control",
    anc: "ANC"
};

const STANDARD_TOUCH_OPTIONS = {
    voiceAssistant: 1,
    noiseControl: 2,
    volume: 3,
    spotifySpotOn: 4
};

const MODELS_BY_ID = {
    1: {
        modelId: 1,
        name: "Galaxy Buds",
        features: {
            ambientSound: true,
            ambientSoundVolume: true,
            ambientVolumeMax: 4,
            ambientVoiceFocus: true
        },
        touchOptions: {
            voiceAssistant: 0,
            quickAmbientSound: 1,
            volume: 2,
            ambientSound: 3,
            spotifySpotOn: 4
        }
    },
    2: {
        modelId: 2,
        name: "Galaxy Buds+",
        features: {
            ambientExtraLoud: true,
            ambientSidetone: true,
            ambientSound: true,
            ambientSoundVolume: true,
            ambientVolumeMax: 2,
            caseBattery: true,
            doubleTapVolume: true
        },
        touchOptions: {
            voiceAssistant: 1,
            ambientSound: 2,
            volume: 3,
            spotifySpotOn: 4
        }
    },
    3: {
        modelId: 3,
        name: "Galaxy Buds Live",
        features: {
            caseBattery: true,
            noiseCancellation: true,
            stereoPan: true
        },
        touchOptions: {
            voiceAssistant: 1,
            anc: 2,
            volume: 3,
            spotifySpotOn: 4
        }
    },
    4: {
        modelId: 4,
        name: "Galaxy Buds Pro",
        features: {
            ambientCustomize: true,
            ambientCustomizeVolume: 4,
            ambientSidetone: true,
            ambientSound: true,
            ambientSoundVolume: true,
            ambientVolumeMax: 3,
            caseBattery: true,
            detectConversations: true,
            doubleTapVolume: true,
            noiseCancellation: true,
            noiseControl: true,
            noiseControlModeDualSide: true,
            noiseControlsWithOneEarbud: true,
            stereoPan: true
        },
        touchOptions: STANDARD_TOUCH_OPTIONS
    },
    5: {
        modelId: 5,
        name: "Galaxy Buds2",
        features: {
            advancedTouchLock: true,
            advancedTouchLockForCalls: true,
            ambientCustomize: true,
            ambientCustomizeVolume: 2,
            ambientSidetone: true,
            ambientSound: true,
            ambientVolumeMax: 2,
            caseBattery: true,
            doubleTapVolume: true,
            noiseCancellation: true,
            noiseControl: true,
            noiseControlModeDualSide: true,
            noiseControlsWithOneEarbud: true,
            stereoPan: true
        },
        touchOptions: STANDARD_TOUCH_OPTIONS
    },
    6: {
        modelId: 6,
        name: "Galaxy Buds2 Pro",
        features: {
            advancedTouchLock: true,
            advancedTouchLockForCalls: true,
            ambientCustomize: true,
            ambientCustomizeVolume: 2,
            ambientSidetone: true,
            ambientSound: true,
            ambientVolumeMax: 2,
            caseBattery: true,
            detectConversations: true,
            doubleTapVolume: true,
            noiseCancellation: true,
            noiseControl: true,
            noiseControlModeDualSide: true,
            noiseControlsWithOneEarbud: true,
            stereoPan: true
        },
        touchOptions: STANDARD_TOUCH_OPTIONS
    },
    7: {
        modelId: 7,
        name: "Galaxy Buds FE",
        features: {
            advancedTouchLock: true,
            advancedTouchLockForCalls: true,
            ambientCustomize: true,
            ambientCustomizeVolume: 2,
            ambientSidetone: true,
            ambientSound: true,
            ambientVolumeMax: 2,
            caseBattery: true,
            noiseCancellation: true,
            noiseControl: true,
            noiseControlModeDualSide: true,
            noiseControlsWithOneEarbud: true,
            stereoPan: true
        },
        touchOptions: STANDARD_TOUCH_OPTIONS
    },
    8: {
        modelId: 8,
        name: "Galaxy Buds3",
        features: {
            advancedTouchLockForCalls: true,
            advancedTouchIsPinch: true,
            caseBattery: true,
            doubleTapVolume: true,
            noiseCancellation: true,
            noiseControl: true,
            noiseControlModeDualSide: true,
            stereoPan: true
        },
        touchOptions: STANDARD_TOUCH_OPTIONS
    },
    9: {
        modelId: 9,
        name: "Galaxy Buds3 Pro",
        features: {
            adaptiveNoiseControl: true,
            advancedTouchLockForCalls: true,
            advancedTouchIsPinch: true,
            ambientCustomize: true,
            ambientCustomizeVolume: 4,
            ambientSidetone: true,
            ambientSound: true,
            ambientSoundVolume: true,
            ambientVolumeMax: 4,
            caseBattery: true,
            detectConversations: true,
            doubleTapVolume: true,
            lightingControl: true,
            noiseCancellation: true,
            noiseControl: true,
            noiseControlModeDualSide: true,
            noiseControlsWithOneEarbud: true,
            stereoPan: true
        },
        touchOptions: STANDARD_TOUCH_OPTIONS
    },
    10: {
        modelId: 10,
        name: "Galaxy Buds3 FE",
        features: {
            adaptiveNoiseControl: true,
            advancedTouchLockForCalls: true,
            advancedTouchIsPinch: true,
            ambientSidetone: true,
            ambientSound: true,
            ambientSoundVolume: true,
            ambientVolumeMax: 4,
            caseBattery: true,
            detectConversations: true,
            doubleTapVolume: true,
            noiseCancellation: true,
            noiseControl: true,
            noiseControlModeDualSide: true,
            noiseControlsWithOneEarbud: true,
            stereoPan: true
        },
        touchOptions: STANDARD_TOUCH_OPTIONS
    },
    11: {
        modelId: 11,
        name: "Galaxy Buds Core",
        features: {
            advancedTouchLock: true,
            advancedTouchLockForCalls: true,
            ambientCustomize: true,
            ambientCustomizeVolume: 2,
            ambientSidetone: true,
            ambientSound: true,
            ambientVolumeMax: 2,
            caseBattery: true,
            doubleTapVolume: true,
            noiseCancellation: true,
            noiseControl: true,
            noiseControlModeDualSide: true,
            noiseControlsWithOneEarbud: true,
            stereoPan: true
        },
        touchOptions: STANDARD_TOUCH_OPTIONS
    },
    12: {
        modelId: 12,
        name: "Galaxy Buds4",
        features: {
            adaptiveNoiseControl: true,
            advancedTouchLockForCalls: true,
            advancedTouchIsPinch: true,
            ambientSidetone: true,
            ambientSound: true,
            caseBattery: true,
            doubleTapVolume: true,
            noiseCancellation: true,
            noiseControl: true,
            noiseControlModeDualSide: true,
            noiseControlsWithOneEarbud: true,
            stereoPan: true
        },
        touchOptions: STANDARD_TOUCH_OPTIONS
    },
    13: {
        modelId: 13,
        name: "Galaxy Buds4 Pro",
        features: {
            adaptiveNoiseControl: true,
            advancedTouchLockForCalls: true,
            advancedTouchIsPinch: true,
            ambientCustomize: true,
            ambientCustomizeVolume: 4,
            ambientSidetone: true,
            ambientSound: true,
            ambientSoundVolume: true,
            ambientVolumeMax: 4,
            caseBattery: true,
            detectConversations: true,
            doubleTapVolume: true,
            noiseCancellation: true,
            noiseControl: true,
            noiseControlModeDualSide: true,
            noiseControlsWithOneEarbud: true,
            stereoPan: true
        },
        touchOptions: STANDARD_TOUCH_OPTIONS
    }
};

function modelForId(modelId) {
    const id = Number(modelId);
    return MODELS_BY_ID[id] || null;
}

function touchHoldOptionList(modelId) {
    const model = modelForId(modelId);
    const opts = model ? model.touchOptions : STANDARD_TOUCH_OPTIONS;
    const list = [];
    for (const key in opts) {
        if (key === "otherL" || key === "otherR")
            continue;
        list.push({
            key: key,
            label: TOUCH_OPTION_LABELS[key] || key,
            value: opts[key]
        });
    }
    return list;
}

function ncCycleOptionList(modelId) {
    const model = modelForId(modelId);
    const features = model ? model.features : {};
    const items = [
        { key: "off", label: "Off", icon: "hearing", bit: 1 << 0 },
        { key: "ambient", label: "Ambient", icon: "visibility", bit: 1 << 1 },
        { key: "anc", label: "Noise Cancellation", icon: "noise_control_off", bit: 1 << 2 }
    ];
    if (features.adaptiveNoiseControl) {
        items.push({ key: "adaptive", label: "Adaptive", icon: "auto_awesome", bit: 1 << 3 });
    }
    return items;
}

function countBits(mask) {
    let n = Number(mask) || 0;
    let count = 0;
    while (n > 0) {
        count += (n & 1);
        n >>= 1;
    }
    return count;
}

function normalizeDeviceSettings(rawEntry) {
    if (!rawEntry || typeof rawEntry !== "object") {
        return { available: false };
    }
    const settings = rawEntry.settings;
    if (!settings || typeof settings !== "object") {
        return { available: false };
    }
    const model = modelForId(settings.modelId);
    return {
        available: true,
        family: rawEntry.family || "galaxyBuds",
        mac: rawEntry.mac || "",
        bluezPath: rawEntry.bluezPath || settings.path || "",
        modelId: Number(settings.modelId) || 0,
        modelName: model ? model.name : "Galaxy Buds",
        features: model ? model.features : {},
        touchHoldOptions: touchHoldOptionList(settings.modelId),
        ncCycleOptions: ncCycleOptionList(settings.modelId),
        settings: settings
    };
}
