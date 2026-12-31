import QtQuick
import QtQuick.Layouts
import qs.modules.common
import qs.modules.common.widgets

/** A row of the panel: name and value over a horizontal slider, its icon at the far end. */
ColumnLayout {
    id: root

    required property string label
    property string icon: ""
    /** An application's own icon, drawn instead of `icon`. */
    property string iconSource: ""
    property real value: 0
    property string valueText: `${Math.round(root.value * 100)}%`
    property string iconTooltip: ""
    property bool iconClickable: false
    /** Boosted past 100%; the slider only goes to 100, so the colour and the number tell. */
    readonly property bool over: value > 1.001

    signal moved(real value)
    signal iconClicked()

    spacing: 2

    RowLayout {
        Layout.fillWidth: true
        spacing: AndroidOsdStyle.gap

        StyledText {
            Layout.fillWidth: true
            text: root.label
            elide: Text.ElideRight
            font.pixelSize: Appearance.font.pixelSize.small
            font.weight: Font.Medium
            color: Appearance.colors.colOnSurface
        }

        StyledText {
            visible: Config.options.osd.showValues
            text: root.valueText
            font.family: Appearance.font.family.numbers
            font.pixelSize: Appearance.font.pixelSize.smallie
            color: Appearance.colors.colOnSurfaceVariant
        }
    }

    StyledSlider {
        id: slider
        Layout.fillWidth: true
        implicitHeight: AndroidOsdStyle.thumbLength
        configuration: AndroidOsdStyle.trackWidth
        trackRadius: Appearance.rounding.small
        handleHeight: AndroidOsdStyle.thumbLength
        handleDefaultWidth: 4
        handlePressedWidth: 2
        handleMargins: 6
        stopIndicatorValues: []
        trackColor: AndroidOsdStyle.track
        highlightColor: root.over ? Appearance.colors.colErrorContainer : Appearance.colors.colPrimary
        handleColor: root.over ? Appearance.colors.colError : Appearance.colors.colPrimary
        value: Math.min(1, root.value)
        tooltipContent: root.valueText
        onMoved: root.moved(value)

        // The icon sits on the free half while it fits there, as in the pill.
        readonly property real iconRoom: AndroidOsdStyle.trackWidth
        readonly property bool iconOnRest: (1 - visualPosition) * effectiveDraggingWidth > iconRoom

        RippleButton {
            id: iconButton
            readonly property real restX: slider.width - slider.iconRoom
            readonly property real fillX: slider.visualPosition * slider.effectiveDraggingWidth - slider.iconRoom
            anchors.verticalCenter: parent.verticalCenter
            x: slider.iconOnRest ? restX : fillX
            width: slider.iconRoom
            height: slider.iconRoom
            enabled: root.iconClickable
            opacity: 1 // not faded when the icon is only an icon
            buttonRadius: Appearance.rounding.small
            colBackground: "transparent"
            colBackgroundHover: "transparent"
            colBackgroundActive: "transparent"
            rippleEnabled: false
            onClicked: root.iconClicked()

            contentItem: Item {
                MaterialSymbol {
                    anchors.centerIn: parent
                    visible: root.iconSource === ""
                    text: root.icon
                    iconSize: AndroidOsdStyle.iconSize
                    fill: 1
                    color: slider.iconOnRest ? AndroidOsdStyle.trackContent
                        : root.over ? Appearance.colors.colOnErrorContainer : Appearance.colors.colOnPrimary
                }
                StyledImage {
                    anchors.centerIn: parent
                    visible: root.iconSource !== ""
                    width: AndroidOsdStyle.iconSize
                    height: AndroidOsdStyle.iconSize
                    source: root.iconSource
                    fillMode: Image.PreserveAspectFit
                    asynchronous: !root.iconSource.startsWith("image://icon/")
                }
            }

            StyledToolTip {
                text: root.iconTooltip
                extraVisibleCondition: root.iconTooltip !== "" && iconButton.hovered
            }
        }
    }
}
