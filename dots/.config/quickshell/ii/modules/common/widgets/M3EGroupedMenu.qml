pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Layouts
import qs.modules.common
import qs.modules.common.widgets

/**
 * Material 3 Expressive multi-group stacked context / dropdown menu.
 *
 * Groups stack with a 3px gap; outer group corners use 22px radius and inner
 * joins use 8px radius (matching Expressive File Manager's menu.tsx). Row
 * corners that meet a group corner are concentric with it (radius − 6px pad).
 * Lazily mounted via an internal Loader so it keeps 0 scene-graph overhead when closed.
 * Zero shell-service dependencies (safe for standalone apps/ processes).
 */
Item {
    id: root
    LayoutMirroring.enabled: Config.interfaceRtl
    LayoutMirroring.childrenInherit: true

    property bool opened: false
    property real anchorX: 0
    property real anchorY: 0
    property string align: "left"     // "left" | "right"
    property real menuWidth: 240
    // The group surface. Hosts that open the menu over a surface of the same
    // colour (a side sheet on surfaceContainerHigh) raise it one step.
    property color surfaceColor: Appearance.m3colors.m3surfaceContainerHigh
    property var groups: []           // array of arrays: [[{ icon, label, shortcut, checked, danger, disabled, onClick }]]
    // Bottom edge for the menu when it has no room below its item; -1 = never flip.
    property real flipY: -1
    property var _onCloseCallback: null

    signal closed()

    anchors.fill: parent
    z: 100
    visible: opened

    function openAtPoint(x: real, y: real, menuGroups, opts): void {
        if (root._onCloseCallback) {
            const prev = root._onCloseCallback;
            root._onCloseCallback = null;
            prev();
        }
        root.anchorX = x;
        root.anchorY = y;
        root.flipY = -1;
        root.groups = Array.isArray(menuGroups) ? menuGroups : [];
        root.align = (opts && opts.align) ? String(opts.align) : "left";
        root.menuWidth = (opts && opts.width) ? Number(opts.width) : 240;
        root._onCloseCallback = (opts && opts.onClose) ? opts.onClose : null;
        root.opened = true;
    }

    function openAtItem(targetItem, menuGroups, opts): void {
        if (!targetItem)
            return;
        const alignMode = (opts && opts.align) ? String(opts.align) : "left";
        const pt = targetItem.mapToItem(root, alignMode === "right" ? targetItem.width : 0, targetItem.height + 6);
        root.openAtPoint(pt.x, pt.y, menuGroups, opts);
        root.flipY = targetItem.mapToItem(root, 0, -6).y;
    }

    function close(): void {
        if (!root.opened)
            return;
        root.opened = false;
        const cb = root._onCloseCallback;
        root._onCloseCallback = null;
        if (cb)
            cb();
        root.closed();
    }

    Loader {
        id: menuLoader
        anchors.fill: parent
        active: root.opened

        sourceComponent: FocusScope {
            id: overlay
            anchors.fill: parent
            focus: true

            Keys.onEscapePressed: root.close()

            // Click or wheel anywhere outside closes the menu.
            MouseArea {
                anchors.fill: parent
                acceptedButtons: Qt.AllButtons
                onPressed: root.close()
                onWheel: wheel => {
                    wheel.accepted = false;
                    root.close();
                }
            }

            readonly property real clampedX: {
                const raw = root.align === "right" ? (root.anchorX - root.menuWidth) : root.anchorX;
                return Math.max(12, Math.min(raw, overlay.width - root.menuWidth - 12));
            }
            readonly property real clampedY: {
                const h = menuCol.implicitHeight;
                if (root.anchorY + h > overlay.height - 12 && root.flipY - h >= 12)
                    return root.flipY - h;
                return Math.max(12, Math.min(root.anchorY, overlay.height - h - 12));
            }

            Column {
                id: menuCol
                x: overlay.clampedX
                y: overlay.clampedY
                width: root.menuWidth
                spacing: 3
                opacity: 0
                transform: Translate { id: menuSlide; y: -6 }

                Component.onCompleted: {
                    overlay.forceActiveFocus();
                    if (Appearance.reducedMotion) {
                        menuCol.opacity = 1;
                        menuSlide.y = 0;
                    } else {
                        enterAnim.start();
                    }
                }

                ParallelAnimation {
                    id: enterAnim
                    NumberAnimation {
                        target: menuCol
                        property: "opacity"
                        from: 0.25
                        to: 1.0
                        duration: 220
                        easing.type: Easing.OutCubic
                    }
                    NumberAnimation {
                        target: menuSlide
                        property: "y"
                        from: -6
                        to: 0
                        duration: 260
                        easing.type: Easing.OutCubic
                    }
                }

                Repeater {
                    model: root.groups

                    delegate: Rectangle {
                        id: groupBox
                        required property var modelData
                        required property int index

                        readonly property bool isFirst: index === 0
                        readonly property bool isLast: index === (root.groups.length - 1)
                        readonly property real rOuter: Math.round(22 * Appearance.rounding.scale)
                        readonly property real rInner: Math.round(8 * Appearance.rounding.scale)
                        // Rows sit `pad` inside the group, so a row corner that meets a group corner
                        // is concentric with it (group radius − pad); corners between rows have no
                        // container corner to follow and keep a medium radius.
                        readonly property real pad: 6
                        readonly property real rRowMin: Math.round(4 * Appearance.rounding.scale)
                        readonly property real rRowTop: Math.max(rRowMin, (isFirst ? rOuter : rInner) - pad)
                        readonly property real rRowBottom: Math.max(rRowMin, (isLast ? rOuter : rInner) - pad)
                        readonly property real rRowMid: Math.round(12 * Appearance.rounding.scale)

                        width: menuCol.width
                        height: groupCol.implicitHeight + 12
                        color: root.surfaceColor
                        topLeftRadius: isFirst ? rOuter : rInner
                        topRightRadius: isFirst ? rOuter : rInner
                        bottomLeftRadius: isLast ? rOuter : rInner
                        bottomRightRadius: isLast ? rOuter : rInner

                        StyledRectangularShadow {
                            target: groupBox
                        }

                        // Swallow clicks inside the group background so it doesn't dismiss prematurely.
                        MouseArea {
                            anchors.fill: parent
                            acceptedButtons: Qt.AllButtons
                            onPressed: mouse => mouse.accepted = true
                        }

                        ColumnLayout {
                            id: groupCol
                            anchors.left: parent.left
                            anchors.right: parent.right
                            anchors.top: parent.top
                            anchors.margins: groupBox.pad
                            spacing: 2

                            Repeater {
                                model: groupBox.modelData

                                delegate: RippleButton {
                                    id: rowBtn
                                    required property var modelData
                                    required property int index
                                    readonly property bool firstRow: index === 0
                                    readonly property bool lastRow: index === groupBox.modelData.length - 1
                                    readonly property bool isDanger: !!modelData.danger
                                    readonly property bool isChecked: !!modelData.checked
                                    readonly property bool isDisabled: !!modelData.disabled

                                    Layout.fillWidth: true
                                    implicitHeight: 40
                                    padding: 0
                                    enabled: !isDisabled
                                    opacity: isDisabled ? 0.35 : 1.0
                                    buttonRadius: groupBox.rRowMid
                                    topLeftRadius: firstRow ? groupBox.rRowTop : groupBox.rRowMid
                                    topRightRadius: firstRow ? groupBox.rRowTop : groupBox.rRowMid
                                    bottomLeftRadius: lastRow ? groupBox.rRowBottom : groupBox.rRowMid
                                    bottomRightRadius: lastRow ? groupBox.rRowBottom : groupBox.rRowMid

                                    colBackground: isChecked
                                        ? Appearance.colors.colSecondaryContainer
                                        : "transparent"
                                    colBackgroundHover: isDanger
                                        ? Appearance.colors.colErrorContainer
                                        : (isChecked
                                            ? Appearance.colors.colSecondaryContainerHover
                                            : Qt.alpha(Appearance.colors.colOnSurface, 0.08))
                                    colRipple: isDanger
                                        ? Appearance.colors.colErrorContainer
                                        : Qt.alpha(Appearance.colors.colOnSurface, 0.14)

                                    Accessible.name: String(modelData.label ?? "")
                                    onClicked: {
                                        const fn = rowBtn.modelData.onClick;
                                        // Closing unloads this delegate. Let RippleButton finish releasing first.
                                        Qt.callLater(() => {
                                            root.close();
                                            if (fn)
                                                fn();
                                        });
                                    }

                                    readonly property color fgColor: (isDanger && rowBtn.hovered)
                                        ? Appearance.colors.colOnErrorContainer
                                        : (isChecked
                                            ? Appearance.colors.colOnSecondaryContainer
                                            : Appearance.colors.colOnSurface)

                                    contentItem: RowLayout {
                                        anchors.fill: parent
                                        anchors.leftMargin: 12
                                        anchors.rightMargin: 12
                                        spacing: 12

                                        MaterialSymbol {
                                            visible: String(rowBtn.modelData.icon ?? "").length > 0 || rowBtn.isChecked
                                            text: rowBtn.isChecked ? "check" : String(rowBtn.modelData.icon ?? "")
                                            iconSize: 20
                                            fill: 1
                                            color: (rowBtn.isChecked || (rowBtn.isDanger && rowBtn.hovered))
                                                ? rowBtn.fgColor
                                                : Appearance.colors.colOnSurfaceVariant
                                        }

                                        StyledText {
                                            Layout.fillWidth: true
                                            text: Config.menuLabel(String(rowBtn.modelData.label ?? ""))
                                            elide: Text.ElideRight
                                            font.pixelSize: 14
                                            font.weight: Font.Medium
                                            color: rowBtn.fgColor
                                        }

                                        StyledText {
                                            visible: String(rowBtn.modelData.shortcut ?? "").length > 0
                                            text: String(rowBtn.modelData.shortcut ?? "")
                                            font.pixelSize: 12
                                            font.weight: Font.DemiBold
                                            color: (rowBtn.isDanger && rowBtn.hovered)
                                                ? Appearance.colors.colOnErrorContainer
                                                : Appearance.colors.colSubtext
                                        }
                                    }
                                }
                            }
                        }
                    }
                }
            }
        }
    }
}
