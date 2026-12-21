pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Shapes
import qs.modules.common
import qs.modules.common.widgets
import qs.texteditor

/**
 * Base Material 3 Expressive button for ii Text Editor.
 *
 * Guarantees pixel-perfect horizontal and vertical centering of icon, label,
 * or icon + label as a single centered Row snapped to integer pixels (§7.1).
 *
 * Variants:
 *   - "tonal"            (colTonal / colOnTonal)
 *   - "filled"           (colPrimary / colOnPrimary)
 *   - "primaryContainer" (colPrimaryContainer / colOnPrimaryContainer)
 *   - "tertiary"         (colTertiary / colOnTertiary)
 *   - "control"          (colControl / colOnControl)
 *   - "dashed"           (transparent + dashed colDashed outline / colOnSurface)
 *   - "dashedError"      (transparent + dashed colError outline / colError)
 *   - "dashedTertiary"   (transparent + dashed colOnTertiaryContainer / colOnTertiaryContainer)
 *   - "ghost"            (transparent / colOnSurface)
 */
RippleButton {
    id: root

    property string variant: "tonal"
    property string symbol: ""
    property string label: ""
    property int iconSize: variant === "tonal" ? 18 : 20
    property bool iconFill: false
    property int sidePadding: label.length > 0 ? 16 : 0
    property int contentSpacing: 8
    property int labelSize: TeStyle.sizeButton
    property color colContent: _defaultContentColor()
    property bool interactiveScale: true
    property real iconRotation: 0

    readonly property bool hasIcon: symbol.length > 0
    readonly property bool hasLabel: label.length > 0
    readonly property bool isDashed: variant === "dashed" || variant === "dashedError" || variant === "dashedTertiary"
    readonly property Item contentRow: row

    function _defaultContentColor(): color {
        switch (variant) {
        case "filled":           return TeStyle.colOnPrimary;
        case "primaryContainer": return TeStyle.colOnPrimaryContainer;
        case "tertiary":         return TeStyle.colOnTertiary;
        case "control":          return TeStyle.colOnControl;
        case "dashedError":      return TeStyle.colError;
        case "dashedTertiary":   return TeStyle.colOnTertiaryContainer;
        case "dashed":
        case "ghost":            return TeStyle.colOnSurface;
        case "tonal":
        default:                 return TeStyle.colOnTonal;
        }
    }

    function _defaultBgColor(): color {
        switch (variant) {
        case "filled":           return TeStyle.colPrimary;
        case "primaryContainer": return TeStyle.colPrimaryContainer;
        case "tertiary":         return TeStyle.colTertiary;
        case "control":          return TeStyle.colControl;
        case "dashed":
        case "dashedError":
        case "dashedTertiary":
        case "ghost":            return "transparent";
        case "tonal":
        default:                 return TeStyle.colTonal;
        }
    }

    function _defaultBgHoverColor(): color {
        switch (variant) {
        case "filled":           return TeStyle.colPrimaryHover;
        case "primaryContainer": return TeStyle.colPrimaryContainerHover;
        case "tertiary":         return TeStyle.colTertiaryHover;
        case "control":          return TeStyle.colControlHover;
        case "dashedError":      return Qt.alpha(TeStyle.colError, 0.10);
        case "dashedTertiary":   return Qt.alpha(TeStyle.colOnTertiaryContainer, 0.10);
        case "dashed":
        case "ghost":            return Qt.alpha(TeStyle.colOnSurface, 0.08);
        case "tonal":
        default:                 return TeStyle.colTonalHover;
        }
    }

    function _defaultDashColor(): color {
        if (variant === "dashedError")
            return TeStyle.colError;
        if (variant === "dashedTertiary")
            return TeStyle.colOnTertiaryContainer;
        return TeStyle.colDashed;
    }

    implicitHeight: TeStyle.controlHeight
    implicitWidth: hasLabel ? Math.round(row.implicitWidth + 2 * sidePadding) : implicitHeight
    padding: 0
    topPadding: 0
    bottomPadding: 0
    leftPadding: 0
    rightPadding: 0

    buttonRadius: TeStyle.pill(height)
    colBackground: _defaultBgColor()
    colBackgroundHover: _defaultBgHoverColor()
    colRipple: Qt.alpha(colContent, 0.14)
    opacity: enabled ? 1.0 : 0.38

    scale: (!interactiveScale || !enabled || TeStyle.reducedMotion)
        ? 1.0
        : (down ? 0.95 : (hovered ? 1.02 : 1.0))

    Behavior on scale {
        enabled: !TeStyle.reducedMotion
        NumberAnimation { duration: 120; easing.type: Easing.OutCubic }
    }

    // Dashed outline — the ONLY border permitted by the design system (§0.4)
    Loader {
        active: root.isDashed
        anchors.fill: parent
        z: 1
        sourceComponent: Shape {
            id: dashShape
            anchors.fill: parent
            preferredRendererType: Shape.CurveRenderer
            readonly property real r: Math.min(root.buttonEffectiveRadius, width / 2, height / 2)
            readonly property real inset: 0.75
            readonly property real w: Math.max(0, width - 2 * inset)
            readonly property real h: Math.max(0, height - 2 * inset)
            readonly property real rr: Math.min(r, w / 2, h / 2)

            ShapePath {
                fillColor: "transparent"
                strokeColor: root._defaultDashColor()
                strokeWidth: 1.5
                strokeStyle: ShapePath.DashLine
                dashPattern: [4, 3]
                capStyle: ShapePath.RoundCap
                startX: dashShape.inset + dashShape.rr
                startY: dashShape.inset

                PathLine { x: dashShape.inset + dashShape.w - dashShape.rr; y: dashShape.inset }
                PathArc {
                    x: dashShape.inset + dashShape.w
                    y: dashShape.inset + dashShape.rr
                    radiusX: dashShape.rr
                    radiusY: dashShape.rr
                }
                PathLine { x: dashShape.inset + dashShape.w; y: dashShape.inset + dashShape.h - dashShape.rr }
                PathArc {
                    x: dashShape.inset + dashShape.w - dashShape.rr
                    y: dashShape.inset + dashShape.h
                    radiusX: dashShape.rr
                    radiusY: dashShape.rr
                }
                PathLine { x: dashShape.inset + dashShape.rr; y: dashShape.inset + dashShape.h }
                PathArc {
                    x: dashShape.inset
                    y: dashShape.inset + dashShape.h - dashShape.rr
                    radiusX: dashShape.rr
                    radiusY: dashShape.rr
                }
                PathLine { x: dashShape.inset; y: dashShape.inset + dashShape.rr }
                PathArc {
                    x: dashShape.inset + dashShape.rr
                    y: dashShape.inset
                    radiusX: dashShape.rr
                    radiusY: dashShape.rr
                }
            }
        }
    }

    contentItem: Item {
        Row {
            id: row
            x: Math.round((parent.width - width) / 2)
            y: Math.round((parent.height - height) / 2)
            spacing: root.hasIcon && root.hasLabel ? root.contentSpacing : 0

            MaterialSymbol {
                visible: root.hasIcon
                anchors.verticalCenter: parent.verticalCenter
                width: root.iconSize
                height: root.iconSize
                iconSize: root.iconSize
                text: root.symbol
                fill: root.iconFill ? 1 : 0
                horizontalAlignment: Text.AlignHCenter
                verticalAlignment: Text.AlignVCenter
                color: root.colContent
                rotation: root.iconRotation

                Behavior on rotation {
                    enabled: !TeStyle.reducedMotion
                    NumberAnimation { duration: 160; easing.type: Easing.OutCubic }
                }
            }

            StyledText {
                visible: root.hasLabel
                anchors.verticalCenter: parent.verticalCenter
                text: root.label
                font.family: TeStyle.fontMain
                font.pixelSize: root.labelSize
                font.weight: Font.DemiBold
                font.variableAxes: TeStyle.axesDemiBold
                color: root.colContent
            }
        }

        // Visual debug crosshair enabled via TE_DEBUG_CENTER=1 (§7.5)
        Loader {
            active: TeStyle.debugCenter
            anchors.fill: parent
            z: 99
            sourceComponent: Item {
                anchors.fill: parent
                Rectangle {
                    x: Math.round(parent.width / 2)
                    y: 0
                    width: 1
                    height: parent.height
                    color: TeStyle.colError
                    opacity: 0.6
                }
                Rectangle {
                    x: 0
                    y: Math.round(parent.height / 2)
                    width: parent.width
                    height: 1
                    color: TeStyle.colError
                    opacity: 0.6
                }
            }
        }
    }
}
