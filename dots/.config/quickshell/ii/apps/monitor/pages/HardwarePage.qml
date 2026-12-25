import QtQuick
import qs.services
import qs.monitor
import qs.monitor.components

/**
 * Hardware overview page: row 1 is the SystemCard (OS, Shell, Uptime/Age);
 * rows 2 and 3 lay out every part of the machine according to its kind (VM, desktop, hybrid with NPU,
 * or laptop). When a card in the table is absent, its neighbour expands to avoid empty holes.
 */
Item {
    id: root

    readonly property bool isVm: MonitorDevices.virtual
    readonly property bool hasBattery: MonitorDevices.batteries.length > 0
    readonly property bool isPc: !root.hasBattery && !root.isVm
    readonly property bool hasNpu: MonitorDevices.npus.length > 0
    readonly property int cols: root.isPc ? 13 : 12
    readonly property int osEnd: root.isPc ? 8 : 7
    readonly property int shellEnd: root.isPc ? 11 : 10

    readonly property int gap: MonitorStyle.gap
    readonly property real colW: (root.width - (root.cols - 1) * root.gap) / root.cols
    readonly property real rowH: Math.max(120, (root.height - MonitorStyle.hero - 2 * root.gap) / 2)

    function _rect(area: var): var {
        const r1 = area[0], c1 = area[1], r2 = area[2], c2 = area[3];
        return {
            x: (c1 - 1) * (root.colW + root.gap),
            y: (MonitorStyle.hero + root.gap) + (r1 - 2) * (root.rowH + root.gap),
            w: (c2 - c1) * root.colW + (c2 - c1 - 1) * root.gap,
            h: (r2 - r1) * root.rowH + (r2 - r1 - 1) * root.gap,
            tall: (r2 - r1) > 1,
            span: c2 - c1,
            horizontal: (r2 - r1) === 1 && (c2 - c1) > 2
        };
    }

    function _temp(v: var): string {
        return root.isVm || v === null || v === undefined ? "" : MonitorFormat.temperature(v);
    }

    readonly property var cards: {
        const beat = MonitorData.beat;
        const D = MonitorDevices, F = MonitorFormat, S = MonitorStyle;
        const cpus = D.cpus, mem = D.memories[0] ?? null, gpus = D.gpus, npu = D.npus[0] ?? null;
        const disks = D.disks, nets = D.nets, bats = D.batteries, display = MonitorSystem.display;
        const gm = gpus.find(x => !x.integrated) ?? gpus[0] ?? null;
        const go2 = gpus.filter(x => x !== gm);

        // Determine which cards exist
        const has = {
            cpu: cpus.length > 0,
            mem: !!mem,
            gpu: !!gm,
            npu: !!npu,
            disk: disks.length > 0,
            net: nets.length > 0,
            scr: !!display,
            pc: root.isPc,
            vm: root.isVm,
            bat: bats.length > 0
        };

        // Base grid area table: [rowStart, colStart, rowEnd, colEnd] (1-indexed)
        const A = root.isVm
            ? { cpu: [2, 1, 3, 4], mem: [3, 1, 4, 4], vm: [2, 4, 4, 8], disk: [2, 8, 3, 13], net: [3, 8, 4, 13] }
            : root.isPc
            ? { cpu: [2, 1, 3, 5], mem: [3, 1, 4, 5], gpu: [2, 5, 3, 9], disk: [3, 5, 4, 9], pc: [2, 9, 4, 12], scr: [2, 12, 3, 14], net: [3, 12, 4, 14] }
            : root.hasNpu
            ? { cpu: [2, 1, 3, 4], mem: [3, 1, 4, 4], gpu: [2, 4, 4, 7], npu: [2, 7, 3, 9], net: [3, 7, 4, 9], disk: [2, 9, 3, 13], scr: [3, 9, 4, 11], bat: [3, 11, 4, 13] }
            : { cpu: [2, 1, 3, 4], mem: [3, 1, 4, 4], gpu: [2, 4, 4, 8], disk: [2, 8, 3, 11], net: [2, 11, 3, 13], scr: [3, 8, 4, 11], bat: [3, 11, 4, 13] };

        // Fill holes when a card is absent by letting its neighbour take the space
        if (root.isVm) {
            if (!has.cpu && has.mem) A.mem = [2, 1, 4, 4];
            if (!has.mem && has.cpu) A.cpu = [2, 1, 4, 4];
            if (!has.disk && has.net) A.net = [2, 8, 4, 13];
            if (!has.net && has.disk) A.disk = [2, 8, 4, 13];
        } else if (root.isPc) {
            if (!has.gpu && has.disk) A.disk = [2, 5, 4, 9];
            if (!has.disk && has.gpu) A.gpu = [2, 5, 4, 9];
            if (!has.scr && has.net) A.net = [2, 12, 4, 14];
            if (!has.net && has.scr) A.scr = [2, 12, 4, 14];
            if (!has.gpu && !has.disk) A.pc = [2, 5, 4, 12];
        } else if (root.hasNpu) {
            if (!has.gpu) { A.npu = [2, 4, 3, 9]; A.net = [3, 4, 4, 9]; }
            if (!has.scr && has.bat) A.bat = [3, 9, 4, 13];
            if (!has.bat && has.scr) A.scr = [3, 9, 4, 13];
            if (!has.scr && !has.bat && has.disk) A.disk = [2, 9, 4, 13];
        } else {
            if (!has.gpu) {
                if (has.disk) A.disk[1] = 4;
                if (has.scr) A.scr[1] = 4;
                else if (has.bat) A.bat[1] = 4;
            }
            if (!has.scr && has.bat) A.bat = [3, has.gpu ? 8 : 4, 4, 13];
            if (!has.bat && has.scr) A.scr = [3, has.gpu ? 8 : 4, 4, 13];
            if (!has.disk && has.net) A.net = [2, has.gpu ? 8 : 4, 3, 13];
            if (!has.net && has.disk) A.disk = [2, has.gpu ? 8 : 4, 3, 13];
            if (!has.scr && !has.bat) {
                if (has.disk) A.disk[2] = 4;
                if (has.net) A.net[2] = 4;
            }
        }

        const out = [];
        const push = (id, o) => {
            if (!has[id] || !A[id])
                return;
            out.push(Object.assign({
                id: id, area: A[id], tag: "", art: "", note: "", name: "", about: "",
                base: S.l1, textColor: S.tx, page: "", level: 100, cores: []
            }, o));
        };

        if (has.cpu) {
            const totalCores = cpus.reduce((a, c) => a + (c.cores || 0), 0);
            const totalThreads = cpus.reduce((a, c) => a + (c.threads || 0), 0);
            const cpuNow = D.now(cpus[0]);
            const threads = MonitorData.tick?.threads ?? [];
            const cores = [];
            if (threads.length > 0) {
                for (let i = 0; i < 8; i++) {
                    const a = Math.floor(i * threads.length / 8);
                    const b = Math.max(a + 1, Math.floor((i + 1) * threads.length / 8));
                    let sum = 0;
                    for (let j = a; j < b; j++) sum += threads[j] ?? 0;
                    cores.push(sum / (b - a) / 100);
                }
            }
            push("cpu", {
                title: cpus.length > 1 ? Translation.tr("Processors") : Translation.tr("Processor"),
                tag: root._temp(cpuNow?.temp),
                art: cpus[0].art,
                cores: cores,
                name: (cpus.length > 1 ? `${cpus.length}× ` : "") + cpus[0].name,
                about: cpus.length > 1
                    ? Translation.tr("%1 cores, %2 threads").arg(totalCores).arg(totalThreads)
                    : root.isVm
                    ? Translation.tr("Borrowed from the real computer")
                    : cpus[0].about.split(",").slice(0, 2).join(","),
                page: "cpu"
            });
        }

        if (has.mem) {
            const memPct = D.value(mem);
            push("mem", {
                title: Translation.tr("Memory"),
                tag: memPct !== null && memPct !== undefined ? Translation.tr("%1% in use").arg(F.f0(memPct)) : "",
                art: mem.art,
                name: mem.name,
                about: mem.about,
                page: "mem"
            });
        }

        if (has.gpu) {
            const gNow = D.now(gm);
            const st = D.state(gm);
            push("gpu", {
                title: gpus.length > 1 ? Translation.tr("Graphics cards") : gm.integrated ? Translation.tr("Integrated graphics") : Translation.tr("Graphics card"),
                tag: st === "sleep" ? Translation.tr("Sleeping") : gpus.length > 2 ? Translation.tr("%1 video cards").arg(gpus.length) : root._temp(gNow?.temp),
                art: gm.art,
                name: gm.name,
                about: go2.length ? Translation.tr("More %1").arg(go2.map(x => x.label).join(Translation.tr(" and "))) : gm.about,
                base: S.sc,
                textColor: S.onsc,
                page: "gpu"
            });
        }

        if (has.npu) {
            push("npu", {
                title: "NPU",
                art: "npu",
                name: npu.name,
                about: npu.about.split(",")[0],
                page: "npu"
            });
        }

        if (has.disk) {
            const d0 = disks[0], dNow = D.now(d0);
            const ssdPart = disks.find(d => d.art === "ssd" || d.art === "sata");
            const hddPart = disks.find(d => d.art === "hdd");
            const isSsdHdd = disks.length === 2 && !!ssdPart && !!hddPart;
            let diskArt = d0.art, diskName = d0.name, diskAbout = d0.about;
            if (isSsdHdd) {
                diskArt = "ssdhdd";
                diskName = disks.map(d => d.name.replace(/ (NVMe|SATA)$/, "")).join(" + ");
                diskAbout = ssdPart.art === "ssd"
                    ? (hddPart.usb ? Translation.tr("SSD NVMe and USB HDD") : Translation.tr("SSD NVMe and HDD"))
                    : (hddPart.usb ? Translation.tr("SSD SATA and USB HDD") : Translation.tr("SSD SATA and HDD"));
            } else if (disks.length > 1) {
                diskName = Translation.tr("%1 disks").arg(disks.length);
                diskAbout = disks.slice(0, 2).map(d => d.name).join(", ") + (disks.length > 2 ? " " + Translation.tr("and %1 more").arg(disks.length - 2) : "");
            }
            push("disk", {
                title: Translation.tr("Storage"),
                tag: root._temp(dNow?.temp),
                art: diskArt,
                name: diskName,
                about: diskAbout,
                page: "disk"
            });
        }

        if (has.net) {
            const w = nets[0];
            push("net", {
                title: Translation.tr("Network"),
                art: w.art,
                name: w.name,
                about: nets.length > 1 ? Translation.tr("More %1").arg(nets.slice(1).map(x => x.label).join(Translation.tr(" and "))) : w.about.split(",")[0],
                page: "net"
            });
        }

        if (has.scr) {
            push("scr", {
                title: display.count > 1 ? Translation.tr("Screens") : Translation.tr("Screen"),
                art: display.laptop ? "lap" : "mon",
                name: display.title,
                about: display.about,
                base: root.isPc ? S.l1 : S.tc,
                textColor: root.isPc ? S.tx : S.ontc
            });
        }

        if (has.pc) {
            const boardName = MonitorData.machine?.board?.name ?? "";
            push("pc", {
                title: Translation.tr("Computer"),
                art: "pc",
                name: MonitorStore.machineKind,
                about: Translation.tr("Motherboard %1, no battery").arg(boardName),
                base: S.tc,
                textColor: S.ontc
            });
        }

        if (has.vm) {
            push("vm", {
                title: Translation.tr("Virtual machine"),
                note: Translation.tr("Temperature, fans, graphics card and battery belong to the computer hosting this machine."),
                name: Translation.tr("QEMU and KVM"),
                about: Translation.tr("Sensors do not reach here"),
                base: S.tc,
                textColor: S.ontc
            });
        }

        if (has.bat) {
            push("bat", {
                title: bats.length > 1 ? Translation.tr("Batteries") : Translation.tr("Battery"),
                tag: F.percent(D.batteryPercent),
                art: "bat",
                level: D.batteryPercent,
                name: bats.map(b => b.name).join(" + "),
                about: bats.length > 1 ? Translation.tr("Internal and removable") : (bats[0].health !== null && bats[0].health !== undefined ? Translation.tr("%1% health").arg(bats[0].health) : bats[0].about),
                page: "bat"
            });
        }

        return out;
    }

    SystemCard {
        width: root.width
        height: MonitorStyle.hero
        columns: root.cols
        osEnd: root.osEnd
        shellEnd: root.shellEnd
    }

    Repeater {
        model: root.cards.length
        delegate: HardwareCard {
            required property int index
            readonly property var entry: root.cards[index]
            readonly property var box: root._rect(entry.area)

            x: box.x
            y: box.y
            width: box.w
            height: box.h

            title: entry.title
            tag: entry.tag
            art: entry.art
            cores: entry.cores
            level: entry.level
            note: entry.note
            name: entry.name
            about: entry.about
            base: entry.base
            textColor: entry.textColor
            tall: box.tall
            span: box.span
            horizontal: box.horizontal
            clickable: entry.page.length > 0
            label: entry.title
            onClicked: if (entry.page.length) MonitorStore.go(entry.page)
        }
    }
}
