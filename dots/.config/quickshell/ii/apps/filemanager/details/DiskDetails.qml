pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Layouts
import QtQuick.Shapes
import qs.services
import qs.modules.common
import qs.modules.common.widgets
import ".."
import "../FileManagerFormat.js" as Fmt

/**
 * Storage drive / external device contextual details matching Details.tsx:DiskDetails,
 * backed by real /proc/mounts + async depth-1 `du`.
 */
ColumnLayout {
    id: root

    required property var store
    required property var diskRoot

    property var _rawDuItems: []
    property bool duLoading: false
    property int _duToken: 0
    property string _loadedMount: ""

    readonly property var duRows: {
        const items = root._rawDuItems ?? [];
        if (items.length === 0)
            return [];
        const hues = ["primary", "tertiary", "blue", "amber", "violet", "rose"];
        const out = [];
        let known = 0;
        let hasSystemBucket = false;
        for (let i = 0; i < items.length; i++) {
            const e = items[i];
            const sz = Number(e.size ?? 0);
            known += sz;
            const eid = String(e.path ?? e.id ?? "");
            if (eid === "__other" || eid.startsWith("__system"))
                hasSystemBucket = true;
            out.push({
                id: eid,
                name: String(e.name ?? ""),
                size: sz,
                hue: eid.startsWith("__system") ? "outline" : hues[i % hues.length],
                icon: eid.startsWith("__system") ? "memory" : (e.isDir ? "folder" : "description")
            });
        }
        if (root.hasStorage && !hasSystemBucket) {
            const other = Math.max(0, root.usedBytes - known);
            if (other > 1024 * 1024 * 64) {
                out.push({
                    id: "__other",
                    name: root.mountPath === "/" ? Translation.tr("System (outside Home)") : Translation.tr("Other files"),
                    size: other,
                    hue: "outline",
                    icon: "more_horiz"
                });
            }
        }
        out.sort((a, b) => b.size - a.size);
        return out.slice(0, 8);
    }

    readonly property bool isPhone: root.diskRoot?.type === "phone"
    readonly property bool hasStorage: Number(root.diskRoot?.total ?? 0) > 0
    readonly property bool isMounted: root.diskRoot?.mounted !== false
    readonly property bool hasKnownUsage: root.hasStorage && root.isMounted
    readonly property real totalBytes: Math.max(1, Number(root.diskRoot?.total ?? 1))
    readonly property real usedBytes: root.hasKnownUsage ? Math.max(0, Number(root.diskRoot?.used ?? 0)) : 0
    readonly property real freeBytes: root.hasKnownUsage ? Math.max(0, totalBytes - usedBytes) : 0
    readonly property real pct: root.hasKnownUsage ? Math.max(0, Math.min(1, usedBytes / totalBytes)) : 0
    readonly property string mountPath: String(root.diskRoot?.mount ?? "")
    readonly property bool ejectable: root.diskRoot?.type === "external" || root.isPhone || !!root.diskRoot?.removable

    readonly property var deviceInfoRows: {
        const r = root.diskRoot ?? {};
        const rows = [];
        const modelBase = String(r.model ?? r.label ?? "—");
        const androidVer = String(r.android ?? "");
        rows.push({
            icon: "memory",
            label: Translation.tr("Model"),
            value: androidVer.length > 0 ? `${modelBase} · Android ${androidVer}` : modelBase,
            condensed: true
        });
        const fsStr = String(r.fs ?? "—");
        rows.push({
            icon: "dataset",
            label: Translation.tr("File system"),
            value: root.hasStorage ? `${fsStr} · ${Fmt.fmtSize(root.totalBytes, 0)}` : fsStr
        });
        rows.push({
            icon: "link",
            label: Translation.tr("Mounted at"),
            value: String(r.mountBase || root.mountPath || "/"),
            condensed: true
        });
        const bat = (r.battery !== undefined && r.battery !== null) ? Number(r.battery) : -1;
        if (bat >= 0) {
            let batVal = `${Math.round(bat)}%`;
            if (r.charging)
                batVal += ` · ${Translation.tr("charging")}`;
            if (r.batteryTemp !== undefined && r.batteryTemp !== null && Number(r.batteryTemp) > 0)
                batVal += ` · ${Math.round(Number(r.batteryTemp))} °C`;
            rows.push({
                icon: r.charging ? "battery_charging_full" : "battery_5_bar",
                label: Translation.tr("Battery"),
                value: batVal
            });
        }
        const lnk = String(r.link ?? "");
        if (lnk.length > 0) {
            rows.push({
                icon: "wifi",
                label: Translation.tr("Connection"),
                value: lnk,
                condensed: true
            });
        }
        return rows;
    }

    function loadUsage(): void {
        if (!root.mountPath) {
            root._loadedMount = "";
            root._rawDuItems = [];
            root.duLoading = false;
            return;
        }
        if (root._loadedMount === root.mountPath && (root.duLoading || root._rawDuItems.length > 0))
            return;
        root._loadedMount = root.mountPath;
        root._rawDuItems = [];
        if (root.isPhone && !root.hasStorage && root.diskRoot?.iiLinkDev)
            FileManagerService.refreshPhoneStorage(String(root.diskRoot.iiLinkDev));
        const isUsbMtp = root.mountPath.indexOf("/gvfs/mtp:") >= 0
            || root.mountPath.indexOf("/gvfs/gphoto2:") >= 0
            || root.mountPath.indexOf("/gvfs/afc:") >= 0;
        if (isUsbMtp) {
            root.duLoading = false;
            return;
        }
        const tok = ++root._duToken;
        root.duLoading = true;
        if (root.mountPath === "/") {
            FileManagerService.scanSpaceLens("/", false, res => {
                if (tok !== root._duToken)
                    return;
                root.duLoading = false;
                const ch = res?.tree?.children ?? [];
                if (res && res.ok && Array.isArray(ch) && ch.length > 0) {
                    root._rawDuItems = ch.slice(0, 8).map(c => ({
                        path: String(c.id || ""),
                        name: String(c.name || ""),
                        size: Number(c.size || 0),
                        isDir: !!c.isDir
                    }));
                }
            });
        } else {
            FileManagerService.loadDu(root.mountPath, 7, res => {
                if (tok !== root._duToken)
                    return;
                root.duLoading = false;
                if (res && res.ok && Array.isArray(res.items))
                    root._rawDuItems = res.items;
            }, false);
        }
    }

    onMountPathChanged: root.loadUsage()
    Component.onCompleted: root.loadUsage()
    Layout.fillWidth: true
    spacing: 0

    // ── M3E Wavy Storage Ring Hero (Scene-graph Shape, 0 Canvas RAM) ───
    Item {
        Layout.alignment: Qt.AlignHCenter
        Layout.topMargin: 6
        implicitWidth: 216
        implicitHeight: 216

        M3EWavyProgressRing {
            anchors.fill: parent
            value: root.pct
            strokeWidth: 16
            amplitude: 4.5
            waves: 12
            indicatorColor: root.pct > 0.85 ? FileManagerStyle.colAmber : (root.isPhone ? FileManagerStyle.colTertiary : FileManagerStyle.colPrimary)
            trackColor: FileManagerStyle.colLayer3
        }

        Column {
            anchors.centerIn: parent
            spacing: 2

            MaterialShapeWrappedMaterialSymbol {
                anchors.horizontalCenter: parent.horizontalCenter
                shape: MaterialShape.Shape.Cookie6Sided
                text: String(root.diskRoot?.icon ?? "hard_drive_2")
                iconSize: 20
                padding: 10
                color: FileManagerStyle.colPrimaryContainer
                colSymbol: FileManagerStyle.colOnPrimaryContainer
            }

            Row {
                anchors.horizontalCenter: parent.horizontalCenter
                spacing: 1
                StyledText {
                    text: root.hasStorage ? String(Math.round(root.pct * 100)) : "—"
                    font.family: FileManagerStyle.fontDigits
                    font.pixelSize: 56
                    font.weight: Font.Bold
                    font.variableAxes: FileManagerStyle.axesDigits
                    color: FileManagerStyle.colOnSurface
                }
                StyledText {
                    visible: root.hasStorage
                    anchors.bottom: parent.bottom
                    anchors.bottomMargin: 6
                    text: "%"
                    font.family: FileManagerStyle.fontDigits
                    font.pixelSize: 24
                    font.weight: Font.Bold
                    font.variableAxes: FileManagerStyle.axesDigits
                    color: FileManagerStyle.colSubtext
                }
            }

            StyledText {
                anchors.horizontalCenter: parent.horizontalCenter
                text: Translation.tr("in use")
                font.pixelSize: 12
                font.weight: Font.DemiBold
                color: FileManagerStyle.colSubtext
            }
        }
    }

    // ── Split Used / Free Cards ─────────────────────────────────────────
    RowLayout {
        Layout.fillWidth: true
        Layout.topMargin: 12
        spacing: 6

        Rectangle {
            Layout.fillWidth: true
            implicitHeight: 82
            color: FileManagerStyle.colPrimaryContainer
            topLeftRadius: 20
            bottomLeftRadius: 20
            topRightRadius: 6
            bottomRightRadius: 6

            Column {
                anchors.fill: parent
                anchors.margins: 14
                spacing: 4
                StyledText {
                    text: Translation.tr("Used")
                    font.pixelSize: 11
                    font.weight: Font.Bold
                    opacity: 0.8
                    color: FileManagerStyle.colOnPrimaryContainer
                }
                StyledText {
                    text: root.hasKnownUsage ? Fmt.fmtSize(root.usedBytes, 0) : "—"
                    font.family: FileManagerStyle.fontDigits
                    font.pixelSize: 30
                    font.weight: Font.Bold
                    font.variableAxes: FileManagerStyle.axesDigits
                    color: FileManagerStyle.colOnPrimaryContainer
                }
            }
        }

        Rectangle {
            Layout.fillWidth: true
            implicitHeight: 82
            color: FileManagerStyle.colLayer2
            topLeftRadius: 6
            bottomLeftRadius: 6
            topRightRadius: 20
            bottomRightRadius: 20

            Column {
                anchors.fill: parent
                anchors.margins: 14
                spacing: 4
                StyledText {
                    text: Translation.tr("Free")
                    font.pixelSize: 11
                    font.weight: Font.Bold
                    color: FileManagerStyle.colOnSurfaceVariant
                }
                StyledText {
                    text: root.hasKnownUsage ? Fmt.fmtSize(root.freeBytes, 0) : "—"
                    font.family: FileManagerStyle.fontDigits
                    font.pixelSize: 30
                    font.weight: Font.Bold
                    font.variableAxes: FileManagerStyle.axesDigits
                    color: FileManagerStyle.colOnSurface
                }
            }
        }
    }

    // ── Folders by usage (real async du) ────────────────────────────────
    DetailsSectionTitle {
        visible: root.duLoading || root.duRows.length > 0
        title: Translation.tr("Folders by usage")
        trailing: root.duLoading
            ? Translation.tr("Scanning…")
            : (root.hasKnownUsage ? Translation.tr("of %1").arg(Fmt.fmtSize(root.usedBytes, 0)) : "")
    }

    M3EWavyProgressBar {
        visible: root.duLoading && root.duRows.length === 0
        Layout.fillWidth: true
        Layout.topMargin: 4
        Layout.bottomMargin: 4
        value: 0.45
        running: visible
        indicatorColor: root.isPhone ? FileManagerStyle.colTertiary : FileManagerStyle.colPrimary
    }

    DetailsRanked {
        visible: root.duRows.length > 0
        rows: root.duRows
        onRowClicked: id => {
            if (id && !String(id).startsWith("__"))
                root.store.navigate(id);
        }
    }

    // ── Hardware / Device info ──────────────────────────────────────────
    DetailsSectionTitle {
        title: root.isPhone ? Translation.tr("Device") : Translation.tr("Hardware")
    }

    DetailsInfoRows {
        rows: root.deviceInfoRows
    }

    // ── Eject button (removable/external/phone) ─────────────────────────
    RippleButton {
        visible: root.ejectable
        Layout.fillWidth: true
        Layout.topMargin: 16
        implicitHeight: 42
        buttonRadius: 21
        padding: 0
        colBackground: "transparent"
        colBackgroundHover: Qt.alpha(FileManagerStyle.colOnSurface, 0.08)
        onClicked: {
            const lbl = String(root.diskRoot?.label ?? root.mountPath);
            FileManagerService.ejectMount(root.mountPath, res => {
                if (res && res.ok) {
                    root.store.showToast(Translation.tr("%1 can be safely removed").arg(lbl), "eject", "", null);
                    root.store.navigate("home");
                    FileManagerService.loadRoots(null);
                } else {
                    root.store.showToast(String(res?.error ?? Translation.tr("Failed to eject")), "error", "", null);
                }
            });
        }

        DashedBorder {
            anchors.fill: parent
            color: FileManagerStyle.colOutline
            borderWidth: 2
            dashLength: 6
            gapLength: 4
            radius: 21
        }

        contentItem: Item {
            anchors.fill: parent
            Row {
                anchors.centerIn: parent
                spacing: 8
                MaterialSymbol { anchors.verticalCenter: parent.verticalCenter; text: "eject"; iconSize: 18; color: FileManagerStyle.colOnSurface }
                StyledText {
                    anchors.verticalCenter: parent.verticalCenter
                    text: Translation.tr("Eject %1").arg(String(root.diskRoot?.label ?? ""))
                    font.pixelSize: 13
                    font.weight: Font.Bold
                    color: FileManagerStyle.colOnSurface
                }
            }
        }
    }
}
