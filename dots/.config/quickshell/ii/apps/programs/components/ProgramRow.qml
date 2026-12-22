import QtQuick
import QtQuick.Layouts
import qs.services
import qs.clock.components
import qs.modules.common
import qs.modules.common.functions
import qs.modules.common.widgets

/** One program: what it is, where it lives, how it was installed, and the way out. */
RippleButton {
    id: root

    required property var program
    property bool selected: false
    /// The row the arrow keys are on.
    property bool underCursor: false
    property bool isFirst: false
    property bool isLast: false
    property bool narrow: false
    property bool removing: false

    signal opened()

    readonly property var kind: ProgramsStyle.kindOf(root.program)
    readonly property color colContent: root.selected ? ClockStyle.colOnSecondaryContainer : ClockStyle.colOnSurface
    readonly property color colQuiet: root.selected ? ClockStyle.colOnSecondaryContainer : ClockStyle.colSubtext
    readonly property bool round: root.selected || root.down

    implicitHeight: ProgramsStyle.rowHeight
    padding: 0
    toggled: root.selected
    colBackground: root.underCursor ? ClockStyle.colIdleCardHover : ClockStyle.colIdleCard
    colBackgroundHover: ClockStyle.colIdleCardHover
    colBackgroundActive: Appearance.colors.colLayer1Active
    colBackgroundToggled: ClockStyle.colSecondaryContainer
    colBackgroundToggledHover: ClockStyle.colSecondaryContainerHover
    colBackgroundToggledActive: ClockStyle.colSecondaryContainerActive

    topLeftRadius: root.round || root.isFirst ? ClockStyle.radiusLarge : Appearance.rounding.verysmall
    topRightRadius: root.topLeftRadius
    bottomLeftRadius: root.round || root.isLast ? ClockStyle.radiusLarge : Appearance.rounding.verysmall
    bottomRightRadius: root.bottomLeftRadius
    Behavior on topLeftRadius {
        animation: ClockStyle.motionFast.numberAnimation.createObject(this)
    }
    Behavior on bottomLeftRadius {
        animation: ClockStyle.motionFast.numberAnimation.createObject(this)
    }

    Accessible.name: root.program.name
    onClicked: root.opened()

    contentItem: Item {
        RowLayout {
            anchors.fill: parent
            anchors.leftMargin: ClockStyle.gapLarge
            anchors.rightMargin: ClockStyle.gapLarge
            spacing: ClockStyle.gapLarge

            ProgramIcon {
                program: root.program
            }

            ColumnLayout {
                Layout.fillWidth: true
                spacing: 1

                StyledText {
                    Layout.fillWidth: true
                    text: root.program.name
                    textFormat: Text.PlainText
                    elide: Text.ElideRight
                    font.pixelSize: Appearance.font.pixelSize.normal
                    font.variableAxes: ProgramsStyle.axesBold
                    color: root.colContent
                }

                StyledText {
                    Layout.fillWidth: true
                    text: ProgramsStyle.shortPath(root.program.path)
                    textFormat: Text.PlainText
                    elide: Text.ElideMiddle
                    font.pixelSize: ClockStyle.textSmall
                    color: root.colQuiet
                }
            }

            StyledText {
                visible: !root.narrow
                Layout.preferredWidth: 72
                horizontalAlignment: Text.AlignRight
                text: ProgramsStyle.bytes(root.program.size)
                font.family: ClockStyle.fontMain
                font.pixelSize: ClockStyle.textNormal
                font.variableAxes: ProgramsStyle.axesMedium
                color: root.colQuiet
            }

            Rectangle {
                visible: !root.narrow
                Layout.preferredWidth: 136
                implicitHeight: 32
                radius: ClockStyle.pill(height)
                color: root.selected ? ColorUtils.applyAlpha(ClockStyle.colOnSecondaryContainer, 0.1) : ClockStyle.colSurfaceHigh

                RowLayout {
                    anchors.centerIn: parent
                    width: Math.min(implicitWidth, parent.width - 20)
                    spacing: 6

                    MaterialSymbol {
                        text: root.kind.icon
                        iconSize: ClockStyle.iconSmall
                        fill: 1
                        color: root.colContent
                    }

                    StyledText {
                        Layout.fillWidth: true
                        text: root.kind.label
                        elide: Text.ElideRight
                        font.pixelSize: ClockStyle.textSmall
                        font.variableAxes: ProgramsStyle.axesMedium
                        color: root.colContent
                    }
                }
            }

            RippleButton {
                id: removeButton
                enabled: !root.removing
                implicitHeight: 40
                implicitWidth: root.narrow ? 40 : removeRow.implicitWidth + 32
                buttonRadius: ClockStyle.pill(40)
                buttonRadiusPressed: ClockStyle.radiusSmall
                colBackground: ColorUtils.applyAlpha(root.colContent, 0.08)
                colBackgroundHover: ClockStyle.colErrorContainer
                colBackgroundActive: Appearance.colors.colErrorContainerActive
                colRipple: colBackgroundActive
                Accessible.name: Translation.tr("Uninstall %1").arg(root.program.name)
                onClicked: root.opened()

                readonly property color colText: removeButton.hovered ? ClockStyle.colOnErrorContainer : root.colContent

                contentItem: Item {
                    RowLayout {
                        id: removeRow
                        anchors.centerIn: parent
                        spacing: 6

                        MaterialSymbol {
                            text: root.removing ? "hourglass_top" : "delete"
                            iconSize: ClockStyle.iconNormal
                            fill: removeButton.hovered ? 1 : 0
                            color: removeButton.colText
                        }

                        StyledText {
                            visible: !root.narrow
                            text: root.removing ? Translation.tr("Uninstalling…") : Translation.tr("Uninstall")
                            font.pixelSize: ClockStyle.textNormal
                            font.variableAxes: ProgramsStyle.axesMedium
                            color: removeButton.colText
                        }
                    }
                }

                StyledToolTip {
                    text: Translation.tr("Uninstall")
                    extraVisibleCondition: root.narrow
                }
            }
        }
    }
}
