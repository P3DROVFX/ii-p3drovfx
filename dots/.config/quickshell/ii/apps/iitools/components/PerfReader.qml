import QtQuick
import qs.modules.common
import qs.services
import qs.iitools
import qs.monitor

/// The phone's last sample put in words: the performance card and its sheet say the same things.
QtObject {
    id: root
    readonly property var sample: PhoneLink.perf.sample
    readonly property var shell: root.sample?.shell ?? null
    readonly property real memoryUsed: root.sample?.ram ? root.sample.ram.total - root.sample.ram.avail : 0
    readonly property string memoryTotal: root.sample?.ram ? ToolsFormat.gigabytes(root.sample.ram.total) : "—"
    readonly property var heat: [Translation.tr("Cool"), Translation.tr("Slightly warm"), Translation.tr("Moderate"), Translation.tr("Severe"), Translation.tr("Critical"), Translation.tr("Emergency"), Translation.tr("Shutting down")]
    readonly property var tiles: {
        const s = root.sample, b = s?.battery, none = "—";
        const watts = b?.mv && b?.ma ? Math.abs(b.mv * b.ma) / 1e6 : -1;
        return [
            { name: Translation.tr("Storage"), icon: "hard_drive", value: s?.storage ? `${ToolsFormat.gigabytes(s.storage.free)} GB` : none, detail: s?.storage ? Translation.tr("free of %1 GB").arg(ToolsFormat.gigabytes(s.storage.total)) : "" },
            { name: Translation.tr("Temperature"), icon: "thermostat", value: s ? root.heat[Math.max(0, Math.min(6, s.thermal?.status ?? 0))] : none, detail: s?.thermal?.headroom != null ? Translation.tr("%1% of the limit").arg(Math.max(0, Math.round(s.thermal.headroom * 100))) : "" },
            { name: Translation.tr("Battery"), icon: b?.charging ? "battery_charging_full" : "battery_android_full", value: b?.temp != null ? `${ToolsFormat.number(b.temp, 1)} °C` : none,
              detail: [root.shell?.health != null ? Translation.tr("health %1%").arg(root.shell.health) : "", watts >= 0 ? `${b.charging ? "+" : ""}${ToolsFormat.number(watts, 1)} W` : ""].filter(Boolean).join(" · ") },
            { name: Translation.tr("Network"), icon: "swap_vert", value: s?.net ? ToolsFormat.rate(s.net.rx) : none, detail: s?.net ? Translation.tr("sending %1").arg(ToolsFormat.rate(s.net.tx)) : "" }
        ];
    }
    readonly property var kinds: {
        const st = root.shell?.storage;
        return !st ? [] : [
            { name: Translation.tr("Apps"), bytes: (st.apps ?? 0) + (st.appData ?? 0), color: MonitorStyle.p },
            { name: Translation.tr("Photos"), bytes: st.photos ?? 0, color: MonitorStyle.t },
            { name: Translation.tr("Videos"), bytes: st.videos ?? 0, color: MonitorStyle.pc },
            { name: Translation.tr("System"), bytes: st.system ?? 0, color: MonitorStyle.tc },
            { name: Translation.tr("Audio"), bytes: st.audio ?? 0, color: MonitorStyle.sub },
            { name: Translation.tr("Other"), bytes: (st.other ?? 0) + (st.downloads ?? 0), color: MonitorStyle.sc },
            { name: Translation.tr("Free"), bytes: root.sample?.storage?.free ?? 0, color: MonitorStyle.alpha(MonitorStyle.tx, 0.16) }
        ].filter(k => k.bytes > 0);
    }
    readonly property var sensors: {
        const t = root.shell?.temps ?? {}, names = { skin: Translation.tr("Phone body"), cpu: "CPU", gpu: "GPU", ram: "RAM", modem: "Modem", usb: "USB" };
        return Object.keys(names).filter(k => typeof t[k] === "number").map(k => ({ name: names[k], value: `${Math.round(t[k])} °C` }));
    }
    /// Each core's load (0 to 1) with Shizuku, its clock against its highest otherwise.
    readonly property var cores: root.shell?.cpu?.cores ?? (root.sample?.cpu?.freq ?? []).map((f, i) => f / Math.max(1, f, root.sample.cpu.max?.[i] ?? 0))
    readonly property real gpu: root.shell?.gpu ?? -1
    readonly property string clock: {
        const f = (root.sample?.cpu?.freq ?? []).filter(v => v > 0);
        return f.length ? `${ToolsFormat.number(f.reduce((a, b) => a + b, 0) / f.length / 1000, 1)} GHz` : "";
    }
}
