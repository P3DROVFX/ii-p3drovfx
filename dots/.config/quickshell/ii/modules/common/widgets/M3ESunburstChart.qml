pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Shapes
import qs.services
import qs.modules.common
import qs.modules.common.functions
import qs.modules.common.widgets

/**
 * Interactive 3-ring radial sunburst chart matching Expressive File Manager's SpaceLens.tsx.
 * Pure QtQuick.Shapes scene-graph geometry (zero Canvas bitmap RAM), polar hover hit-testing,
 * smooth arc-draw entrance, drill-down click, and clickable center readout.
 * Zero shell-service dependencies (safe for standalone apps/ processes).
 */
Item {
    id: root

    property var focusNode: null        // { id, name, size, isDir, hue, color, children: [...] }
    property string rootIcon: "hard_drive_2"
    property int rootShape: MaterialShape.Shape.Cookie9Sided
    property bool atRoot: true
    property string rootTotalText: ""
    property var externalHoverId: ""
    // Also offer folders whose children were not scanned (the outer ring);
    // the host rescans them on drillDown instead of drilling in place.
    property bool drillAnyFolder: false

    signal nodeHovered(var node)
    signal drillDown(var node)
    signal goUp()

    implicitWidth: 440
    implicitHeight: 440

    readonly property real chartSize: Math.min(width, height)
    readonly property real scaleF: chartSize / 440.0
    readonly property real cx: width / 2
    readonly property real cy: height / 2

    property var hoveredNode: null
    property real drawProgress: 0.0

    onFocusNodeChanged: {
        root.hoveredNode = null;
        root.nodeHovered(null);
        drawAnim.stop();
        if (Appearance.reducedMotion) {
            root.drawProgress = 1.0;
        } else {
            root.drawProgress = 0.0;
            drawAnim.start();
        }
    }

    NumberAnimation {
        id: drawAnim
        target: root
        property: "drawProgress"
        from: 0.0
        to: 1.0
        duration: 650
        easing.type: Easing.OutCubic
    }

    readonly property var rings: [
        { r: 92, t: 52 },
        { r: 148, t: 40 },
        { r: 192, t: 26 }
    ]

    function _fmtSize(bytes: real): string {
        const b = Number(bytes || 0);
        if (b < 1024) return Math.round(b) + " B";
        const units = ["KB", "MB", "GB", "TB"];
        let v = b / 1024;
        let i = 0;
        while (v >= 1024 && i < units.length - 1) {
            v /= 1024;
            i++;
        }
        return (v >= 100 ? v.toFixed(0) : v.toFixed(1).replace(/\.0$/, "")) + " " + units[i];
    }

    function _containsNode(parentNode, targetId: string): bool {
        if (!parentNode || !targetId)
            return false;
        if (String(parentNode.id) === targetId)
            return true;
        const ch = parentNode.children ?? [];
        for (let i = 0; i < ch.length; i++) {
            if (_containsNode(ch[i], targetId))
                return true;
        }
        return false;
    }

    // Flatten focusNode into arc descriptors
    readonly property var arcs: {
        const fn = root.focusNode;
        if (!fn || !Array.isArray(fn.children) || fn.children.length === 0)
            return [];
        const out = [];
        const lay = (node, depth, a0, span) => {
            let cur = a0;
            const kids = node.children ?? [];
            const denom = Math.max(Number(node.size || 0), 1);
            for (let i = 0; i < kids.length; i++) {
                const c = kids[i];
                const w = (Number(c.size || 0) / denom) * span;
                if (w > 0.008) {
                    out.push({
                        node: c,
                        id: String(c.id ?? ""),
                        depth: depth,
                        a0: cur,
                        a1: cur + w,
                        color: c.color ?? Appearance.colors.colPrimary
                    });
                }
                if (depth < 2 && w > 0.025 && Array.isArray(c.children) && c.children.length > 0)
                    lay(c, depth + 1, cur, w);
                cur += w;
            }
        };
        lay(fn, 0, 0, Math.PI * 2);
        return out;
    }

    function _canDrill(node): bool {
        return !!node && node.isDir && (root.drillAnyFolder || (Array.isArray(node.children) && node.children.length > 0));
    }

    function _hitTestPolar(px: real, py: real): var {
        const dx = (px - root.cx) / Math.max(0.01, root.scaleF);
        const dy = (py - root.cy) / Math.max(0.01, root.scaleF);
        const dist = Math.sqrt(dx * dx + dy * dy);
        // The 4 px gaps between rings and the hairlines between arcs count as the nearest
        // slice: otherwise crossing them clears the hover and the readout flickers back
        // to the focused folder on every move from one slice to the next.
        const radialSlack = 2.5;
        let depth = -1;
        for (let d = 0; d < root.rings.length; d++) {
            const r0 = root.rings[d].r - radialSlack;
            const r1 = root.rings[d].r + root.rings[d].t + radialSlack;
            if (dist >= r0 && dist <= r1) {
                depth = d;
                break;
            }
        }
        if (depth < 0)
            return null;
        let ang = Math.atan2(dy, dx) + Math.PI / 2;
        if (ang < 0)
            ang += Math.PI * 2;
        const angSlack = 2.2 / root.rings[depth].r;
        const list = root.arcs;
        for (let i = 0; i < list.length; i++) {
            const a = list[i];
            if (a.depth === depth && ang >= a.a0 - angSlack && ang <= a.a1 + angSlack)
                return a.node;
        }
        return null;
    }

    // Scene-graph vector arcs (zero Canvas memory; each Repeater delegate is a lightweight Shape Item)
    Item {
        anchors.fill: parent

        Repeater {
            model: root.arcs

            delegate: Shape {
                id: arcShape
                required property var modelData
                required property int index

                anchors.fill: parent
                preferredRendererType: Shape.CurveRenderer

                readonly property var ring: root.rings[modelData.depth]
                readonly property real midR: (ring.r + ring.t / 2) * root.scaleF
                readonly property real strokeW: ring.t * root.scaleF
                readonly property real gapRad: 2.2 / Math.max(1, ring.r)
                readonly property real s0: modelData.a0 + gapRad / 2
                readonly property real s1Full: Math.max(s0 + 0.002, modelData.a1 - gapRad / 2)
                readonly property real startDeg: (s0 * 180 / Math.PI) - 90
                readonly property real fullSweepDeg: Math.min(359.5, (s1Full - s0) * 180 / Math.PI)
                readonly property real sweepDeg: fullSweepDeg * root.drawProgress

                readonly property string activeHoverId: root.hoveredNode ? String(root.hoveredNode.id) : String(root.externalHoverId || "")
                readonly property bool isRelated: {
                    if (!activeHoverId)
                        return true;
                    if (String(modelData.id) === activeHoverId)
                        return true;
                    if (root.hoveredNode && root._containsNode(root.hoveredNode, String(modelData.id)))
                        return true;
                    return false;
                }

                readonly property color baseCol: modelData.color
                readonly property color depthCol: modelData.depth === 0
                    ? baseCol
                    : ColorUtils.mix(baseCol, Appearance.m3colors.m3surfaceContainer, modelData.depth === 1 ? 0.62 : 0.38)

                opacity: isRelated ? 1.0 : 0.30
                Behavior on opacity {
                    enabled: !Appearance.reducedMotion
                    NumberAnimation { duration: 180 }
                }

                ShapePath {
                    fillColor: "transparent"
                    strokeColor: arcShape.depthCol
                    strokeWidth: arcShape.strokeW
                    capStyle: ShapePath.FlatCap

                    PathAngleArc {
                        centerX: root.cx
                        centerY: root.cy
                        radiusX: arcShape.midR
                        radiusY: arcShape.midR
                        startAngle: arcShape.startDeg
                        sweepAngle: arcShape.sweepDeg
                    }
                }
            }
        }
    }

    // Polar pointer interaction over the rings
    MouseArea {
        anchors.fill: parent
        hoverEnabled: true
        cursorShape: root._canDrill(root.hoveredNode)
            ? Qt.PointingHandCursor
            : Qt.ArrowCursor

        onPositionChanged: mouse => {
            const hit = root._hitTestPolar(mouse.x, mouse.y);
            if (hit !== root.hoveredNode) {
                root.hoveredNode = hit;
                root.nodeHovered(hit);
            }
        }
        onExited: {
            root.hoveredNode = null;
            root.nodeHovered(null);
        }
        onClicked: mouse => {
            const hit = root._hitTestPolar(mouse.x, mouse.y);
            if (root._canDrill(hit))
                root.drillDown(hit);
        }
    }

    // Clickable center readout circle (172x172 scaled)
    RippleButton {
        id: centerReadoutBtn
        anchors.centerIn: parent
        readonly property real d: Math.round(172 * root.scaleF)
        implicitWidth: d
        implicitHeight: d
        width: d
        height: d
        buttonRadius: d / 2
        padding: 0
        colBackground: Appearance.m3colors.m3surfaceContainerHigh
        colBackgroundHover: root.atRoot
            ? Appearance.m3colors.m3surfaceContainerHigh
            : Appearance.colors.colSurfaceContainerHighestHover
        onClicked: {
            if (!root.atRoot)
                root.goUp();
        }

        readonly property var shownNode: root.hoveredNode ?? root.focusNode

        contentItem: Item {
            anchors.fill: parent

            Column {
                anchors.centerIn: parent
                width: parent.width - 24
                spacing: 2

                MaterialShapeWrappedMaterialSymbol {
                    visible: !root.hoveredNode && root.atRoot
                    anchors.horizontalCenter: parent.horizontalCenter
                    shape: root.rootShape
                    text: root.rootIcon
                    iconSize: Math.round(18 * root.scaleF)
                    padding: Math.round(9 * root.scaleF)
                    color: Appearance.colors.colPrimaryContainer
                    colSymbol: Appearance.colors.colOnPrimaryContainer
                }

                StyledText {
                    anchors.horizontalCenter: parent.horizontalCenter
                    text: root._fmtSize(centerReadoutBtn.shownNode?.size ?? 0)
                    font.family: Appearance.font.family.main
                    font.pixelSize: Math.max(22, Math.round(36 * root.scaleF))
                    font.weight: Font.Bold
                    font.variableAxes: ({ wght: 760, wdth: 30, ROND: 100 })
                    color: Appearance.colors.colOnSurface
                }

                StyledText {
                    width: parent.width
                    horizontalAlignment: Text.AlignHCenter
                    elide: Text.ElideRight
                    text: String(centerReadoutBtn.shownNode?.name ?? "")
                    font.pixelSize: Math.max(10, Math.round(12.5 * root.scaleF))
                    font.weight: Font.Bold
                    color: Appearance.colors.colOnSurface
                }

                StyledText {
                    width: parent.width
                    horizontalAlignment: Text.AlignHCenter
                    elide: Text.ElideRight
                    text: {
                        if (root.hoveredNode && root.focusNode) {
                            const pct = Math.round((Number(root.hoveredNode.size || 0) / Math.max(1, Number(root.focusNode.size || 1))) * 100);
                            return `${pct}% ${Translation.tr("of")} ${root.focusNode.name}`;
                        }
                        if (!root.atRoot)
                            return Translation.tr("click to go up");
                        return root.rootTotalText ? `${Translation.tr("of")} ${root.rootTotalText}` : "";
                    }
                    font.pixelSize: Math.max(9, Math.round(11 * root.scaleF))
                    color: Appearance.colors.colSubtext
                }
            }
        }
    }
}
