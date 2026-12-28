pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Layouts
import QtQuick.Effects
import qs
import qs.services
import qs.modules.common
import qs.modules.common.widgets
import qs.modules.common.widgets.widgetCanvas
import qs.modules.ii.background.widgets

AbstractBackgroundWidget {
    id: root

    configEntryName: "clock_ios"

    // The box hugs the rendered text instead of a fixed 240x240 slot — the
    // grip still scales the whole item, but there is no dead space around it.
    resizeMaxScale: 5

    implicitWidth: Math.max(clockRow.implicitWidth, dateText.visible ? dateText.implicitWidth : 0) + root.padding * 2
    implicitHeight: root.padding * 2 + clockRow.implicitHeight
        + (dateText.visible ? Math.max(0, dateText.implicitHeight + root.dateSpacing) : 0)

    visibleWhenLocked: root.lockBehavior === "keep" || root.lockBehavior === "custom" || root.lockBehavior === "center" || root.lockBehavior === "lockOnly"
    opacity: {
        if (root.lockBehavior === "lockOnly") return root.lockLookHere ? 1 : 0;
        if (root.lockLookHere && !visibleWhenLocked) return 0;
        return 1;
    }

    // ── Config ────────────────────────────────────────────────────────────────
    readonly property var opts: Config.options.background.widgets.clock_ios
    readonly property bool showDate: opts?.showDate ?? true
    readonly property real dateSpacing: opts?.dateSpacing ?? 0
    readonly property string clockVariant: opts?.clockFontVariant ?? "bold"
    readonly property string dateVariant: opts?.dateFontVariant ?? "medium"

    // Only three upright SF Pro cuts ship with the shell. Use a variable
    // upright face for the other weights, for both measurement and drawing.
    readonly property var weights: ({
        ultralight: 100, thin: 200, light: 300, regular: 400, medium: 500,
        semibold: 600, bold: 700, heavy: 800, black: 900
    })
    component UprightFace: Loader {
        id: parentFace
        required property string variant
        active: ["regular", "medium", "bold"].includes(variant)
        readonly property string family: item?.status === FontLoader.Ready ? item.name : "Google Sans Flex"
        sourceComponent: FontLoader {
            source: "file://" + Directories.assetsPath + "/fonts/sf-pro-display/SFPRODISPLAY" + parentFace.variant.toUpperCase() + ".OTF"
        }
    }

    UprightFace { id: clockLoader; variant: root.clockVariant }
    UprightFace { id: dateLoader; variant: root.dateVariant }
    readonly property int clockWeight: weights[clockVariant] ?? 700
    readonly property int dateWeight: weights[dateVariant] ?? 500
    readonly property string clockFamily: clockLoader.family
    readonly property string dateFamily: dateLoader.family

    // ── Time & date (respect the user's shell-wide format flags) ─────────────
    readonly property bool use12h: DateTime.use12HourClock
    readonly property string timeString: DateTime.hours + ":" + DateTime.minutes
    readonly property string meridiemString: use12h ? DateTime.meridiem : ""
    readonly property string dateString: DateTime.longDate

    // Fit: measure at a fixed reference size and shrink only when the current
    // text would overflow the design width, so "9:41" and "10:24" render at
    // the same size. Font sizes are design constants, never derived from the
    // widget box — that would make the implicit sizes a binding loop.
    readonly property real referencePixelSize: 100
    readonly property real clockBasePixelSize: 72
    readonly property real designContentWidth: 208
    readonly property real fittedPixelSize: {
        const target = Math.max(1, designContentWidth * (meridiemString !== "" ? 0.86 : 1));
        const refWidth = Math.max(1, sfProMetrics.advanceWidth);
        return Math.min(clockBasePixelSize, referencePixelSize * target / refWidth);
    }
    readonly property real datePixelSize: 20
    readonly property int padding: 12

    TextMetrics {
        id: sfProMetrics
        font.family: root.clockFamily
        font.pixelSize: root.referencePixelSize
        font.letterSpacing: -0.02 * root.referencePixelSize
        font.weight: root.clockWeight
        font.variableAxes: ({ wght: root.clockWeight })
        text: root.timeString
    }

    // ── Colors (widget color scheme, not the shell theme) ────────────────────
    // The widget transparency system (tintOpacityEnabled / tintOpacity) only
    // multiplies surface alpha, so the text applies the same factor itself —
    // otherwise the clock stays fully opaque on translucent setups.
    function tintedText(c) {
        const t = WidgetColorScheme.backgroundTintOpacity;
        return t === 1 ? c : Qt.rgba(c.r, c.g, c.b, c.a * t);
    }
    readonly property color colMainText: root.tintedText(WidgetColorScheme.textColorOnBg)
    readonly property color colSubText: root.tintedText(WidgetColorScheme.subtextColorOnBg)

    // ── Content ───────────────────────────────────────────────────────────────
    Column {
        anchors.centerIn: parent
        spacing: root.dateSpacing

        StyledText {
            id: dateText
            renderType: Text.CurveRendering
            visible: root.showDate && root.dateString.length > 0
            anchors.horizontalCenter: parent.horizontalCenter
            text: root.dateString
            color: root.colSubText
            font.family: root.dateFamily
            font.pixelSize: root.datePixelSize
            font.weight: root.dateWeight
            font.variableAxes: ({ wght: root.dateWeight })
        }

        Item {
            id: clockRow
            anchors.horizontalCenter: parent.horizontalCenter
            readonly property real meridiemGap: Math.round(root.fittedPixelSize * 0.12)
            implicitWidth: timeText.implicitWidth + (meridiemText.visible ? meridiemGap + meridiemText.implicitWidth : 0)
            implicitHeight: timeText.implicitHeight
            width: implicitWidth
            height: implicitHeight

            // Only the shadow is rasterized. Keep the curved glyphs in the
            // scene so a resize never magnifies a small texture of the time.
            Loader {
                anchors.fill: parent
                transform: Translate { y: 2 }
                active: Config.options.background.widgets.enableShadows ?? false
                sourceComponent: MultiEffect {
                    source: glyphs
                    brightness: -1
                    blurEnabled: true
                    blur: 0.35
                    opacity: Appearance.colors.colShadow.a
                }
            }

            Item {
                id: glyphs
                anchors.fill: parent
                Text {
                    id: timeText
                    anchors.left: parent.left
                    anchors.verticalCenter: parent.verticalCenter
                    text: root.timeString
                    color: root.colMainText
                    font.family: root.clockFamily
                    font.pixelSize: root.fittedPixelSize
                    font.weight: root.clockWeight
                    font.variableAxes: ({ wght: root.clockWeight })
                    font.letterSpacing: -0.02 * root.fittedPixelSize
                    renderType: Text.CurveRendering
                }

                Text {
                    id: meridiemText
                    visible: root.meridiemString !== ""
                    anchors.left: timeText.right
                    anchors.leftMargin: clockRow.meridiemGap
                    anchors.baseline: timeText.baseline
                    text: root.meridiemString
                    color: root.colSubText
                    font.family: root.clockFamily
                    font.pixelSize: root.fittedPixelSize * 0.38
                    font.weight: root.clockWeight
                    font.variableAxes: ({ wght: root.clockWeight })
                    font.letterSpacing: 0.06 * root.fittedPixelSize
                    renderType: Text.CurveRendering
                }
            }
        }
    }
}
