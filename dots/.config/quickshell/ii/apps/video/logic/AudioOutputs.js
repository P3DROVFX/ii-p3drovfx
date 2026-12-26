.pragma library

// Engines list every output once per sound API (PipeWire, PulseAudio, ALSA, JACK…).
// One API is enough, and the sound server knows which of its outputs are plugged in.
var APIS = ["pipewire", "pulse", "alsa"];
var MULTI_OUTPUT = "ii_multi_output";

function sinkName(deviceName) {
    var s = String(deviceName || "");
    for (var i = 0; i < APIS.length; i++) {
        if (s.indexOf(APIS[i] + "/") === 0)
            return s.slice(APIS[i].length + 1);
    }
    return s;
}

function _api(deviceName) {
    var slash = deviceName.indexOf("/");
    return slash > 0 ? deviceName.slice(0, slash) : "";
}

function _find(sinks, name) {
    for (var i = 0; i < sinks.length; i++) {
        if (sinks[i].name === name)
            return sinks[i];
    }
    return null;
}

/**
 * devices: [{name, description}] from the engine; sinks: `library.py audio-outputs`;
 * active: the chosen device, listed even when unplugged so that it can be seen and changed.
 */
function list(devices, sinks, active) {
    var known = sinks || [];
    var all = [];
    var i;
    for (i = 0; i < (devices ? devices.length : 0); i++) {
        var name = String(devices[i].name || "");
        if (name && name !== "auto")
            all.push({ name: name, description: String(devices[i].description || name) });
    }

    var api = "";
    for (i = 0; i < APIS.length && !api; i++) {
        for (var j = 0; j < all.length; j++) {
            if (_api(all[j].name) === APIS[i]) {
                api = APIS[i];
                break;
            }
        }
    }

    var out = [];
    for (i = 0; i < all.length; i++) {
        var d = all[i];
        var isActive = d.name === active;
        if (api && _api(d.name) !== api && !isActive)
            continue;
        var id = sinkName(d.name);
        if (id === MULTI_OUTPUT)
            continue;
        var sink = _find(known, id);
        if (sink && !sink.plugged && !sink.isDefault && !isActive)
            continue;
        out.push({
            name: d.name,
            label: sink ? sink.label : d.description,
            detail: sink && sink.description !== sink.label ? sink.description : "",
            icon: sink ? sink.icon : "speaker"
        });
    }
    return out;
}

function labelFor(sinks, deviceName) {
    var sink = _find(sinks || [], sinkName(deviceName));
    return sink ? sink.label : sinkName(deviceName);
}

function defaultLabel(sinks) {
    for (var i = 0; i < (sinks ? sinks.length : 0); i++) {
        if (sinks[i].isDefault)
            return sinks[i].label;
    }
    return "";
}
