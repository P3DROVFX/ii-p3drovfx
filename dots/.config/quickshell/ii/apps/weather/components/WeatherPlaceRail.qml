pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Layouts
import qs.clock.components
import qs.services
import qs.modules.common
import qs.modules.common.widgets
import "../logic/WeatherLogic.js" as WL

/**
 * Left places rail matching the prototype:
 * - "Places · N" header when expanded
 * - Connected list of places (my_location / location_on + name + plain right-aligned temp)
 *   with 23/6 joined radii and pill colPrimary selection
 * - Footer stacked buttons (Add place with add_location_alt, Settings) 60 px each, 3 px gap,
 *   centered icon+label group per section 7.
 */
Rectangle {
    id: root

    property var places: []
    property string selectedId: ""
    property string tempUnit: "C"
    property bool expanded: true
    property bool settingsOpen: false
    property bool canAddPlace: true

    signal placeSelected(string placeId)
    signal placeMenuRequested(string placeId)
    signal addPlaceRequested()
    signal settingsRequested()

    radius: WeatherStyle.radiusCard
    color: WeatherStyle.colLayer1

    ColumnLayout {
        anchors.fill: parent
        anchors.margins: ClockStyle.panePadding
        spacing: 0

        // "Places · N" header
        StyledText {
            visible: root.expanded && root.places.length > 0
            Layout.fillWidth: true
            Layout.leftMargin: 10
            Layout.topMargin: 4
            Layout.bottomMargin: 8
            text: Translation.tr("Places · %1").arg(root.places.length)
            font.family: WeatherStyle.fontMain
            font.pixelSize: 12
            font.weight: Font.Bold
            color: WeatherStyle.colSubtext
            elide: Text.ElideRight
        }

        // Scrollable list of places
        StyledFlickable {
            id: placesFlick
            Layout.fillWidth: true
            Layout.fillHeight: true
            clip: true
            contentWidth: width
            contentHeight: placesCol.implicitHeight

            ColumnLayout {
                id: placesCol
                width: placesFlick.width
                spacing: 3

                Repeater {
                    model: root.places

                    delegate: RippleButton {
                        id: placeRow
                        required property var modelData
                        required property int index

                        readonly property bool isCurrent: !root.settingsOpen && modelData.id === root.selectedId
                        readonly property bool isFirst: index === 0
                        readonly property bool isLast: index === (root.places.length - 1)
                        readonly property bool prevCurrent: !root.settingsOpen && index > 0
                            && (root.places[index - 1]?.id === root.selectedId)
                        readonly property bool nextCurrent: !root.settingsOpen && index < root.places.length - 1
                            && (root.places[index + 1]?.id === root.selectedId)
                        readonly property real pillR: WeatherStyle.pill(56)
                        readonly property bool topIsPill: isCurrent || down || prevCurrent
                        readonly property bool bottomIsPill: isCurrent || down || nextCurrent
                        readonly property color colText: isCurrent ? WeatherStyle.colOnPrimary : WeatherStyle.colOnSurface
                        readonly property string tempBadge: (modelData.light && modelData.light.temp !== null && modelData.light.temp !== undefined)
                            ? WL.fmtTemp(modelData.light.temp, root.tempUnit, false)
                            : ""
                        readonly property string displayName: modelData.name && modelData.name.length > 0
                            ? modelData.name
                            : (modelData.kind === "location" ? Translation.tr("My location") : Translation.tr("Place"))

                        Layout.fillWidth: true
                        implicitHeight: 56
                        padding: 0
                        toggled: isCurrent

                        colBackground: WeatherStyle.colLayer2
                        colBackgroundHover: WeatherStyle.colLayer2Hover
                        colBackgroundActive: ClockStyle.colRailRowActive
                        colBackgroundToggled: WeatherStyle.colPrimary
                        colBackgroundToggledHover: WeatherStyle.colPrimaryHover
                        colBackgroundToggledActive: WeatherStyle.colPrimaryActive

                        scale: down ? 0.95 : (hovered ? 1.02 : 1.0)
                        Behavior on scale {
                            enabled: !ClockStyle.reducedMotion
                            animation: ClockStyle.motionFast.numberAnimation.createObject(this)
                        }

                        topLeftRadius: topIsPill ? pillR : (isFirst ? WeatherStyle.radiusLarge : WeatherStyle.radiusJoin)
                        topRightRadius: topLeftRadius
                        bottomLeftRadius: bottomIsPill ? pillR : (isLast ? WeatherStyle.radiusLarge : WeatherStyle.radiusJoin)
                        bottomRightRadius: bottomLeftRadius

                        onClicked: root.placeSelected(modelData.id)
                        altAction: () => root.placeMenuRequested(modelData.id)

                        contentItem: Item {
                            anchors.fill: parent

                            RowLayout {
                                anchors.fill: parent
                                anchors.leftMargin: root.expanded ? 16 : 0
                                anchors.rightMargin: root.expanded ? 16 : 0
                                spacing: 10

                                MaterialSymbol {
                                    Layout.alignment: Qt.AlignVCenter
                                    Layout.fillWidth: !root.expanded
                                    horizontalAlignment: Text.AlignHCenter
                                    verticalAlignment: Text.AlignVCenter
                                    text: placeRow.modelData.kind === "location" ? "my_location" : "location_on"
                                    iconSize: 20
                                    fill: placeRow.isCurrent ? 1 : 0
                                    color: placeRow.colText
                                }

                                StyledText {
                                    Layout.fillWidth: true
                                    Layout.alignment: Qt.AlignVCenter
                                    visible: root.expanded
                                    text: placeRow.displayName
                                    elide: Text.ElideRight
                                    font.family: WeatherStyle.fontMain
                                    font.pixelSize: WeatherStyle.textBody
                                    font.weight: placeRow.isCurrent ? Font.Bold : Font.Medium
                                    color: placeRow.colText
                                }

                                StyledText {
                                    Layout.alignment: Qt.AlignVCenter
                                    visible: root.expanded && placeRow.tempBadge.length > 0
                                    text: placeRow.tempBadge
                                    font.family: WeatherStyle.fontNumbers
                                    font.variableAxes: WeatherStyle.axesDigitsBold
                                    font.pixelSize: 15
                                    font.weight: Font.Bold
                                    color: placeRow.colText
                                }
                            }
                        }

                        StyledToolTip {
                            text: placeRow.displayName + (placeRow.tempBadge.length > 0 ? (" · " + placeRow.tempBadge) : "")
                            extraVisibleCondition: !root.expanded
                        }
                    }
                }
            }
        }

        // Footer action buttons: Add place + Settings (60 px each, centered icon+label group, 3 px gap)
        ColumnLayout {
            Layout.fillWidth: true
            Layout.topMargin: 8
            spacing: 3

            RippleButton {
                id: addBtn
                Layout.fillWidth: true
                implicitHeight: WeatherStyle.railFooterButtonHeight
                padding: 0
                enabled: root.canAddPlace
                opacity: enabled ? 1.0 : 0.45

                colBackground: WeatherStyle.colLayer2
                colBackgroundHover: WeatherStyle.colLayer2Hover
                colBackgroundActive: ClockStyle.colRailRowActive
                colRipple: ClockStyle.colRailRowActive

                scale: down ? 0.95 : (hovered ? 1.02 : 1.0)
                Behavior on scale {
                    enabled: !ClockStyle.reducedMotion
                    animation: ClockStyle.motionFast.numberAnimation.createObject(this)
                }

                topLeftRadius: down ? WeatherStyle.radiusSmall : WeatherStyle.radiusLarge
                topRightRadius: topLeftRadius
                bottomLeftRadius: down ? WeatherStyle.radiusSmall : (root.settingsOpen ? WeatherStyle.radiusLarge : WeatherStyle.radiusJoin)
                bottomRightRadius: bottomLeftRadius

                onClicked: root.addPlaceRequested()

                contentItem: Item {
                    RowLayout {
                        anchors.centerIn: parent
                        spacing: ClockStyle.gapSmall

                        MaterialSymbol {
                            Layout.alignment: Qt.AlignVCenter
                            Layout.preferredWidth: 22
                            Layout.preferredHeight: 22
                            verticalAlignment: Text.AlignVCenter
                            horizontalAlignment: Text.AlignHCenter
                            iconSize: 22
                            text: "add_location_alt"
                            color: WeatherStyle.colOnSurface
                        }

                        StyledText {
                            visible: root.expanded
                            Layout.alignment: Qt.AlignVCenter
                            verticalAlignment: Text.AlignVCenter
                            text: Translation.tr("Add place")
                            font.family: WeatherStyle.fontMain
                            font.pixelSize: WeatherStyle.textBody
                            font.weight: Font.DemiBold
                            color: WeatherStyle.colOnSurface
                        }
                    }
                }

                StyledToolTip {
                    text: root.canAddPlace
                        ? Translation.tr("Add place (Ctrl+N)")
                        : Translation.tr("Limit of 10 places reached")
                    extraVisibleCondition: !root.expanded || !root.canAddPlace
                }
            }

            RippleButton {
                id: settingsBtn
                Layout.fillWidth: true
                implicitHeight: WeatherStyle.railFooterButtonHeight
                padding: 0
                toggled: root.settingsOpen

                colBackground: WeatherStyle.colLayer2
                colBackgroundHover: WeatherStyle.colLayer2Hover
                colBackgroundActive: ClockStyle.colRailRowActive
                colRipple: ClockStyle.colRailRowActive
                colBackgroundToggled: WeatherStyle.colPrimary
                colBackgroundToggledHover: WeatherStyle.colPrimaryHover
                colBackgroundToggledActive: WeatherStyle.colPrimaryActive

                scale: down ? 0.95 : (hovered ? 1.02 : 1.0)
                Behavior on scale {
                    enabled: !ClockStyle.reducedMotion
                    animation: ClockStyle.motionFast.numberAnimation.createObject(this)
                }

                readonly property real pillR: WeatherStyle.pill(implicitHeight)
                topLeftRadius: root.settingsOpen ? pillR : (down ? WeatherStyle.radiusSmall : WeatherStyle.radiusJoin)
                topRightRadius: topLeftRadius
                bottomLeftRadius: root.settingsOpen ? pillR : (down ? WeatherStyle.radiusSmall : WeatherStyle.radiusLarge)
                bottomRightRadius: bottomLeftRadius

                onClicked: root.settingsRequested()

                contentItem: Item {
                    RowLayout {
                        anchors.centerIn: parent
                        spacing: ClockStyle.gapSmall

                        MaterialSymbol {
                            Layout.alignment: Qt.AlignVCenter
                            Layout.preferredWidth: 22
                            Layout.preferredHeight: 22
                            verticalAlignment: Text.AlignVCenter
                            horizontalAlignment: Text.AlignHCenter
                            iconSize: 22
                            fill: root.settingsOpen ? 1 : 0
                            text: "settings"
                            color: root.settingsOpen ? WeatherStyle.colOnPrimary : WeatherStyle.colOnSurface
                        }

                        StyledText {
                            visible: root.expanded
                            Layout.alignment: Qt.AlignVCenter
                            verticalAlignment: Text.AlignVCenter
                            text: Translation.tr("Settings")
                            font.family: WeatherStyle.fontMain
                            font.pixelSize: WeatherStyle.textBody
                            font.weight: Font.DemiBold
                            color: root.settingsOpen ? WeatherStyle.colOnPrimary : WeatherStyle.colOnSurface
                        }
                    }
                }

                StyledToolTip {
                    text: Translation.tr("Settings (Ctrl+,)")
                    extraVisibleCondition: !root.expanded
                }
            }
        }
    }
}
