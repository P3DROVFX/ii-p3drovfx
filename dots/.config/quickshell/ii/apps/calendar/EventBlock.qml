import QtQuick
import qs.modules.common
import qs.modules.common.functions
import qs.modules.common.widgets
import qs.services
import "TimetableHelpers.js" as H

Rectangle {
    id: root

    property var eventData: null
    required property real startMinute
    required property real endMinute
    property bool draft: false
    property bool preview: false
    property bool highlighted: false
    property bool topGrip: false
    property bool bottomGrip: false
    signal activated
    signal deleteRequested

    readonly property string title: eventData?.content || Translation.tr("New event")
    readonly property string times: H.minutesToTimeStr(startMinute, Config.options?.time?.format)
        + " – " + H.minutesToTimeStr(endMinute, Config.options?.time?.format)
    readonly property color accent: eventData
        ? H.chipColor(eventData, Appearance.colors, GoogleCalendarService.colorForEvent(eventData))
        : Appearance.colors.colPrimary
    readonly property color backing: Appearance.m3colors.m3surfaceContainerHighest
    readonly property color fill: draft ? Appearance.colors.colPrimaryContainer
        : ColorUtils.mix(accent, backing, preview ? 0.38 : 0.22)
    readonly property color ink: ColorUtils.mostReadable(color, [
        draft ? Appearance.colors.colOnPrimaryContainer : Appearance.colors.colOnSurface,
        Appearance.colors.colOnPrimaryContainer,
        Appearance.m3colors.m3inverseOnSurface
    ])
    readonly property color mutedInk: {
        const toned = ColorUtils.mix(ink, color, 0.82);
        return ColorUtils.contrastRatio(toned, color) >= 4.5 ? toned : ink;
    }
    readonly property bool compact: height < 41
    readonly property bool veryNarrow: width < 65
    readonly property int inset: veryNarrow ? 5 : 9
    readonly property bool showDraftIcon: draft && width >= 105 && height >= 50
    readonly property real textInset: inset + (showDraftIcon ? draftIcon.width + 7 : 0)

    radius: Math.min(draft ? Appearance.rounding.normal : Appearance.rounding.small, width / 5, height / 3)
    color: !draft && (highlighted || activeFocus) ? ColorUtils.mix(fill, Appearance.colors.colOnSurface, 0.93) : fill
    border.width: activeFocus ? 1 : 0
    border.color: ink
    clip: true
    activeFocusOnTab: !preview && visible && opacity > 0
    Accessible.role: Accessible.Button
    Accessible.name: title + ", " + times
    Accessible.onPressAction: root.activated()
    Keys.onReturnPressed: root.activated()
    Keys.onEnterPressed: root.activated()
    Keys.onDeletePressed: root.deleteRequested()

    MaterialShapeWrappedMaterialSymbol {
        id: draftIcon
        visible: root.showDraftIcon
        x: root.inset
        y: 10
        iconSize: 15
        padding: 5
        shape: MaterialShape.Shape.Cookie6Sided
        text: "add"
        color: root.ink
        colSymbol: root.fill
    }

    StyledText {
        id: eventTitle
        x: root.textInset
        width: Math.max(0, parent.width - x - root.inset)
        y: root.compact ? Math.max(1, (parent.height - implicitHeight) / 2) : root.height > 60 ? 9 : 5
        text: root.title
        color: root.ink
        font.pixelSize: root.veryNarrow || root.compact ? Appearance.font.pixelSize.smallie : Appearance.font.pixelSize.small
        font.weight: root.draft ? Font.Bold : Font.DemiBold
        wrapMode: root.height >= 70 ? Text.Wrap : Text.NoWrap
        maximumLineCount: root.height >= 70 ? 2 : 1
        elide: Text.ElideRight
    }

    Row {
        x: root.textInset
        y: eventTitle.y + eventTitle.implicitHeight + (root.height > 60 ? 4 : 2)
        width: Math.max(0, parent.width - x - root.inset)
        visible: !root.compact && root.height - y >= timeText.implicitHeight + 2
        spacing: 5

        Rectangle {
            visible: !root.veryNarrow && !root.draft
            anchors.verticalCenter: parent.verticalCenter
            width: visible ? 6 : 0
            height: 6
            radius: Math.min(width / 2, Appearance.rounding.full)
            color: ColorUtils.contrastRatio(root.accent, root.color) >= 2 ? root.accent : root.mutedInk
        }

        StyledText {
            id: timeText
            width: Math.max(0, parent.width - (root.veryNarrow || root.draft ? 0 : 11))
            text: root.times
            color: root.mutedInk
            font.family: Appearance.font.family.numbers
            font.pixelSize: Appearance.font.pixelSize.smallest
            font.weight: Font.Medium
            elide: Text.ElideRight
        }
    }

    Repeater {
        model: 2
        delegate: Rectangle {
            required property int index
            visible: index === 0 ? root.topGrip : root.bottomGrip
            width: Math.min(24, root.width / 2)
            height: 3
            x: (root.width - width) / 2
            y: index === 0 ? 1 : root.height - height - 1
            radius: Math.min(Appearance.rounding.full, height / 2)
            color: H.withOpacity(root.ink, root.draft ? 0.66 : 0.76)
        }
    }

    StyledToolTip {
        requireOverlay: false
        extraVisibleCondition: root.highlighted && !root.preview
        text: root.title + "\n" + root.times
    }
}
