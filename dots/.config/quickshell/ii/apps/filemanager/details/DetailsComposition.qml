pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Layouts
import qs.services
import qs.modules.common
import qs.modules.common.widgets
import ".."
import "../FileManagerFormat.js" as Fmt

/**
 * Segmented 36px horizontal composition bar + 2-column legend by file kind,
 * matching Details.tsx:Composition.
 */
ColumnLayout {
    id: root

    property var items: []

    readonly property var breakdown: {
        const list = root.items ?? [];
        const byKind = {};
        const countByKind = {};
        let totalBytes = 0;
        for (let i = 0; i < list.length; i++) {
            const it = list[i];
            if (!it) continue;
            const isDir = !!(it.isDir || it.kind === "folder");
            const k = isDir ? "folder" : String(it.kind ?? "text");
            const sz = Math.max(0, Number(it.size ?? 0));
            countByKind[k] = (countByKind[k] || 0) + 1;
            if (sz > 0) {
                byKind[k] = (byKind[k] || 0) + sz;
                totalBytes += sz;
            }
        }
        const entries = [];
        const useCounts = totalBytes <= 0;
        const sourceMap = useCounts ? countByKind : byKind;
        const denom = useCounts ? Math.max(1, list.length) : totalBytes;
        for (const k in sourceMap) {
            const info = Fmt.kindInfo(k);
            entries.push({
                kind: k,
                label: k === "folder" ? Translation.tr("Folders") : Translation.tr(info.label),
                hue: info.hue,
                bytes: byKind[k] || 0,
                count: countByKind[k] || 0,
                useCounts: useCounts,
                ratio: denom > 0 ? (sourceMap[k] / denom) : 0
            });
        }
        entries.sort((a, b) => (b.useCounts ? b.count : b.bytes) - (a.useCounts ? a.count : a.bytes));
        return entries.slice(0, 6);
    }

    Layout.fillWidth: true
    spacing: 12
    visible: root.breakdown.length > 0

    // Segmented 36px bar (explicit Layout.preferredHeight/minimumHeight so ColumnLayout never collapses it)
    RowLayout {
        id: barRow
        Layout.fillWidth: true
        Layout.preferredHeight: 36
        Layout.minimumHeight: 36
        spacing: 3

        property real growProgress: FileManagerStyle.reducedMotion ? 1.0 : 0.0
        Component.onCompleted: {
            if (!FileManagerStyle.reducedMotion)
                Qt.callLater(() => { barRow.growProgress = 1.0; });
        }
        Behavior on growProgress {
            enabled: !FileManagerStyle.reducedMotion
            NumberAnimation {
                duration: 520
                easing.type: Easing.BezierSpline
                easing.bezierCurve: Appearance.animationCurves.emphasizedDecel
            }
        }
        transform: Scale {
            origin.x: 0
            origin.y: barRow.height / 2
            xScale: barRow.growProgress
        }

        Repeater {
            model: root.breakdown

            delegate: Rectangle {
                required property var modelData
                required property int index

                readonly property bool isFirst: index === 0
                readonly property bool isLast: index === root.breakdown.length - 1
                readonly property var hueObj: FileManagerStyle.hueTokens(modelData.hue)

                Layout.fillHeight: true
                Layout.fillWidth: true
                Layout.preferredWidth: Math.max(10, Math.round(modelData.ratio * 1000))
                Layout.minimumWidth: 10
                color: hueObj.accent
                topLeftRadius: isFirst ? 14 : 4
                bottomLeftRadius: isFirst ? 14 : 4
                topRightRadius: isLast ? 14 : 4
                bottomRightRadius: isLast ? 14 : 4

                HoverHandler {
                    id: segHover
                }

                StyledToolTip {
                    extraVisibleCondition: segHover.hovered
                    text: modelData.useCounts
                        ? `${modelData.label}: ${modelData.count}`
                        : `${modelData.label}: ${Fmt.fmtSize(modelData.bytes)}`
                }
            }
        }
    }

    // 2-column legend
    GridLayout {
        Layout.fillWidth: true
        columns: 2
        columnSpacing: 12
        rowSpacing: 6

        Repeater {
            model: root.breakdown

            delegate: RowLayout {
                required property var modelData
                readonly property var hueObj: FileManagerStyle.hueTokens(modelData.hue)

                Layout.fillWidth: true
                spacing: 8

                Rectangle {
                    width: 10
                    height: 10
                    radius: 5
                    color: hueObj.accent
                }

                StyledText {
                    Layout.fillWidth: true
                    elide: Text.ElideRight
                    text: modelData.label
                    font.pixelSize: 12
                    color: FileManagerStyle.colOnSurfaceVariant
                }

                StyledText {
                    text: modelData.useCounts ? String(modelData.count) : Fmt.fmtSize(modelData.bytes, 0)
                    font.pixelSize: 12
                    font.weight: Font.Bold
                    font.variableAxes: FileManagerStyle.axesCondensed
                    color: FileManagerStyle.colOnSurface
                }
            }
        }
    }
}
