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

    property var duRows: []
    property int _duToken: 0

    readonly property real totalBytes: Math.max(1, Number(root.diskRoot?.total ?? 1))
    readonly property real usedBytes: Math.max(0, Number(root.diskRoot?.used ?? 0))
    readonly property real freeBytes: Math.max(0, totalBytes - usedBytes)
    readonly property real pct: Math.max(0, Math.min(1, usedBytes / totalBytes))
    readonly property string mountPath: String(root.diskRoot?.mount ?? "")
    readonly property bool ejectable: root.diskRoot?.type === "external" || root.diskRoot?.type === "phone" || !!root.diskRoot?.removable

    function loadUsage(): void {
        root.duRows = [];
        if (!root.mountPath)
            return;
        const tok = ++root._duToken;
        FileManagerService.loadDu(root.mountPath, 6, res => {
            if (tok !== root._duToken)
                return;
            if (res && res.ok && Array.isArray(res.items)) {
                const hues = ["primary", "tertiary", "blue", "amber", "violet", "rose"];
                const out = [];
                let known = 0;
                for (let i = 0; i < res.items.length; i++) {
                    const e = res.items[i];
                    known += Number(e.size ?? 0);
                    out.push({
                        id: String(e.path ?? ""),
                        name: String(e.name ?? ""),
                        size: Number(e.size ?? 0),
                        hue: hues[i % hues.length],
                        icon: e.isDir ? "folder" : "description"
                    });
                }
                const other = Math.max(0, root.usedBytes - known);
                if (other > 1024 * 1024 * 16) {
                    out.push({
                        id: "__other",
                        name: root.diskRoot?.type === "disk" ? Translation.tr("System & other") : Translation.tr("Other files"),
                        size: other,
                        hue: "outline",
                        icon: "more_horiz"
                    });
                }
                out.sort((a, b) => b.size - a.size);
                root.duRows = out;
            }
        });
    }

    onMountPathChanged: root.loadUsage()
    Component.onCompleted: root.loadUsage()

    Layout.fillWidth: true
    spacing: 0

    // ── Circular Storage Ring Hero (Scene-graph Shape, 0 Canvas RAM) ───
    Item {
        Layout.alignment: Qt.AlignHCenter
        Layout.topMargin: 6
        implicitWidth: 216
        implicitHeight: 216

        Shape {
            anchors.fill: parent
            preferredRendererType: Shape.CurveRenderer

            // Background track
            ShapePath {
                fillColor: "transparent"
                strokeColor: FileManagerStyle.colSurfaceHighest
                strokeWidth: 16
                capStyle: ShapePath.RoundCap
                PathAngleArc {
                    centerX: 108; centerY: 108
                    radiusX: 94; radiusY: 94
                    startAngle: 0
                    sweepAngle: 360
                }
            }

            // Active usage arc
            ShapePath {
                fillColor: "transparent"
                strokeColor: root.pct > 0.85 ? FileManagerStyle.colAmber : FileManagerStyle.colPrimary
                strokeWidth: 16
                capStyle: ShapePath.RoundCap
                PathAngleArc {
                    centerX: 108; centerY: 108
                    radiusX: 94; radiusY: 94
                    startAngle: -90
                    sweepAngle: Math.max(4, root.pct * 360)
                }
            }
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
                    text: String(Math.round(root.pct * 100))
                    font.family: FileManagerStyle.fontDigits
                    font.pixelSize: 56
                    font.weight: Font.Bold
                    font.variableAxes: FileManagerStyle.axesDigits
                    color: FileManagerStyle.colOnSurface
                }
                StyledText {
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
                    text: Fmt.fmtSize(root.usedBytes, 0)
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
            color: FileManagerStyle.colSurfaceHighest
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
                    text: Fmt.fmtSize(root.freeBytes, 0)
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
        visible: root.duRows.length > 0
        title: Translation.tr("Folders by usage")
        trailing: Translation.tr("of %1").arg(Fmt.fmtSize(root.usedBytes, 0))
    }

    DetailsRanked {
        visible: root.duRows.length > 0
        rows: root.duRows
        onRowClicked: id => {
            if (id && id !== "__other")
                root.store.navigate(id);
        }
    }

    // ── Hardware / Mount info ───────────────────────────────────────────
    DetailsSectionTitle {
        title: root.diskRoot?.type === "phone" ? Translation.tr("Device") : Translation.tr("Hardware")
    }

    DetailsInfoRows {
        rows: [
            { icon: "memory", label: Translation.tr("Device"), value: String(root.diskRoot?.model ?? root.diskRoot?.label ?? "—"), condensed: true },
            { icon: "dataset", label: Translation.tr("File system"), value: `${String(root.diskRoot?.fs ?? "—")} · ${Fmt.fmtSize(root.totalBytes, 0)}` },
            { icon: "link", label: Translation.tr("Mounted at"), value: root.mountPath || "/", condensed: true }
        ]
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
