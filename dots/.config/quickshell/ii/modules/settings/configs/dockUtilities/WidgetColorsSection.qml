pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Layouts
import qs.services
import qs.modules.common
import qs.modules.common.widgets
import qs.modules.ii.dock.utilities

ContentSection {
    id: section

    required property string kind
    title: kind ? Translation.tr("Color scheme") : Translation.tr("Dock widget colors")
    icon: "palette"
    tooltip: kind ? Translation.tr("Change the colors for this widget or restore the dock defaults.")
                  : Translation.tr("Applies to all widgets that follow the dock colors.")

    DockWidgetColors { id: colors; kind: section.kind }

    RowLayout {
        Layout.fillWidth: true
        StyledText {
            Layout.fillWidth: true
            text: WidgetColorScheme.schemeNames[colors.scheme] ?? Translation.tr("Original colors")
            color: Appearance.colors.colOnLayer1
            elide: Text.ElideRight
        }
        RippleButton {
            id: inherit
            visible: section.kind.length > 0
            implicitWidth: inheritLabel.implicitWidth + 24
            implicitHeight: 34
            buttonRadius: height / 2
            colBackground: colors.custom ? Appearance.colors.colLayer2 : Appearance.colors.colSecondaryContainer
            colBackgroundHover: Appearance.colors.colSecondaryContainerHover
            colRipple: Appearance.colors.colSecondaryContainerActive
            onClicked: colors.inheritDefaults()
            StyledText {
                id: inheritLabel
                anchors.centerIn: parent
                text: colors.custom ? Translation.tr("Use dock colors") : Translation.tr("Following dock colors")
                font.pixelSize: Appearance.font.pixelSize.smaller
                color: colors.custom ? Appearance.colors.colOnLayer1 : Appearance.colors.colOnSecondaryContainer
            }
        }
    }

    Flow {
        Layout.fillWidth: true
        spacing: 6
        Repeater {
            model: [""].concat(Array.from(WidgetColorScheme.availableSchemes))
            delegate: RippleButton {
                id: swatch
                required property string modelData
                readonly property bool selected: colors.scheme === modelData
                readonly property DockWidgetColors sample: DockWidgetColors {
                    kind: ""
                    scheme: swatch.modelData
                    glass: false
                }
                implicitWidth: 48
                implicitHeight: 42
                buttonRadius: 14
                colBackground: selected ? Appearance.colors.colPrimary : Appearance.colors.colLayer2
                colBackgroundHover: selected ? Appearance.colors.colPrimary : Appearance.colors.colLayer2Hover
                colRipple: Appearance.colors.colLayer2Active
                Accessible.name: WidgetColorScheme.schemeNames[modelData] ?? Translation.tr("Original colors")
                Accessible.checkable: true
                Accessible.checked: selected
                onClicked: colors.save(modelData, colors.backgroundOpacity)
                Rectangle {
                    anchors.fill: parent
                    anchors.margins: 3
                    radius: 11
                    color: swatch.modelData ? swatch.sample.cardBackdrop : Appearance.colors.colLayer1Base
                    Rectangle {
                        anchors.centerIn: parent
                        width: 23
                        height: 23
                        radius: 12
                        color: swatch.sample.tint(swatch.sample.highlight)
                        MaterialSymbol {
                            anchors.centerIn: parent
                            text: !swatch.modelData ? "restore" : swatch.selected ? "check" : ""
                            iconSize: 17
                            color: swatch.modelData ? swatch.sample.highlightText : Appearance.colors.colOnSurface
                        }
                    }
                }
                StyledToolTip { text: swatch.Accessible.name }
            }
        }
    }
    ConfigSlider {
        buttonIcon: "opacity"
        text: Translation.tr("Background opacity")
        textWidth: 140
        badgeText: Math.round(colors.backgroundOpacity * 100) + "%"
        from: 0
        to: 1
        stepSize: 0.01
        value: colors.backgroundOpacity
        onMoved: colors.save(colors.scheme, value)
    }
}
