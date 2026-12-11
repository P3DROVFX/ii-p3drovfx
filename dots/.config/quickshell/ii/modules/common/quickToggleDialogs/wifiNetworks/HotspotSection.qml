import qs
import qs.services
import qs.modules.common
import qs.modules.common.widgets
import QtQuick
import QtQuick.Layouts

/**
 * The running hotspot, at the top of the Wi-Fi dialog: what it is called, what
 * it shares and who joined, with a stop button and the way to its settings.
 * Starting one stays in Settings, where the name and password are set.
 */
ColumnLayout {
    id: root

    readonly property int stationCount: Hotspot.stations.length
    readonly property string sharedName: Hotspot.clientNetwork.length > 0 ? Hotspot.clientNetwork
        : Network.ethernet ? Translation.tr("Ethernet") : ""

    readonly property string statusText: {
        const parts = [];
        if (root.sharedName.length > 0)
            parts.push(Translation.tr("Sharing %1").arg(root.sharedName));
        if (Hotspot.activeBand.length > 0)
            parts.push(Hotspot.bandLabel(Hotspot.activeBand));
        parts.push(root.stationCount === 0 ? Translation.tr("No devices")
            : root.stationCount === 1 ? Translation.tr("1 device")
            : Translation.tr("%1 devices").arg(root.stationCount));
        return parts.join(" · ");
    }

    Layout.fillWidth: true
    spacing: 6
    visible: Hotspot.running

    StyledText {
        Layout.fillWidth: true
        font.pixelSize: Appearance.font.pixelSize.normal
        font.bold: true
        color: Appearance.colors.colSubtext
        text: Translation.tr("Hotspot")
    }

    Rectangle {
        Layout.fillWidth: true
        implicitHeight: cardColumn.implicitHeight + 24
        radius: Appearance.rounding.large
        color: Appearance.colors.colSecondaryContainer
        clip: true

        Behavior on implicitHeight {
            animation: Appearance.animation.elementMove.numberAnimation.createObject(this)
        }

        ColumnLayout {
            id: cardColumn

            anchors {
                left: parent.left
                right: parent.right
                top: parent.top
                margins: 12
            }
            spacing: 12

            RowLayout {
                Layout.fillWidth: true
                spacing: 12

                MaterialShapeWrappedMaterialSymbol {
                    text: "wifi_tethering"
                    fill: 1
                    iconSize: 24
                    padding: 10
                    shape: MaterialShape.Shape.Clover4Leaf
                    color: Appearance.colors.colSecondary
                    colSymbol: Appearance.colors.colOnSecondary
                }

                ColumnLayout {
                    Layout.fillWidth: true
                    spacing: 2

                    StyledText {
                        Layout.fillWidth: true
                        elide: Text.ElideRight
                        text: Hotspot.profile?.ssid || Translation.tr("Hotspot")
                        font.pixelSize: Appearance.font.pixelSize.normal
                        font.bold: true
                        color: Appearance.colors.colOnSecondaryContainer
                    }

                    StyledText {
                        Layout.fillWidth: true
                        elide: Text.ElideRight
                        text: root.statusText
                        font.pixelSize: Appearance.font.pixelSize.smaller
                        color: Appearance.colors.colOnSecondaryContainer
                        opacity: 0.8
                    }
                }
            }

            StyledText {
                Layout.fillWidth: true
                visible: Hotspot.lastError.length > 0
                wrapMode: Text.Wrap
                text: Hotspot.lastError
                font.pixelSize: Appearance.font.pixelSize.smaller
                color: Appearance.colors.colError
            }

            RowLayout {
                Layout.fillWidth: true
                spacing: 8

                RippleButton {
                    id: stopButton

                    Layout.fillWidth: true
                    implicitHeight: 40
                    enabled: !Hotspot.busy && Hotspot.profile !== null
                    buttonRadius: Appearance.rounding.full
                    colBackground: Appearance.colors.colSecondary
                    colBackgroundHover: Appearance.colors.colSecondaryHover
                    colRipple: Appearance.colors.colSecondaryActive
                    onClicked: Hotspot.stop()

                    contentItem: Item {
                        RowLayout {
                            anchors.centerIn: parent
                            spacing: 6

                            MaterialLoadingIndicator {
                                visible: Hotspot.busy
                                loading: Hotspot.busy
                                implicitSize: 18
                            Layout.alignment: Qt.AlignVCenter
                            }

                            MaterialSymbol {
                                visible: !Hotspot.busy
                                text: "portable_wifi_off"
                                iconSize: 18
                            Layout.alignment: Qt.AlignVCenter
                                color: Appearance.colors.colOnSecondary
                            }

                            StyledText {
                                text: Hotspot.busy ? Translation.tr("Stopping…") : Translation.tr("Stop")
                                font.pixelSize: Appearance.font.pixelSize.small
                                font.bold: true
                            Layout.alignment: Qt.AlignVCenter
                                color: Appearance.colors.colOnSecondary
                            }
                        }
                    }

                    StyledToolTip {
                        text: Translation.tr("Turn the hotspot off")
                    }
                }

                RippleButton {
                    Layout.fillWidth: true
                    implicitHeight: 40
                    buttonRadius: Appearance.rounding.full
                    colBackground: Appearance.colors.colLayer2
                    colBackgroundHover: Appearance.colors.colLayer2Hover
                    onClicked: {
                        GlobalStates.openSettingsPage("network", "", "Hotspot");
                        GlobalStates.sidebarRightOpen = false;
                    }

                    contentItem: Item {
                        RowLayout {
                            anchors.centerIn: parent
                            spacing: 6

                            MaterialSymbol {
                                text: "settings"
                                iconSize: 18
                            Layout.alignment: Qt.AlignVCenter
                                color: Appearance.colors.colOnLayer2
                            }

                            StyledText {
                                text: Translation.tr("Settings")
                                font.pixelSize: Appearance.font.pixelSize.small
                                font.bold: true
                            Layout.alignment: Qt.AlignVCenter
                                color: Appearance.colors.colOnLayer2
                            }
                        }
                    }

                    StyledToolTip {
                        text: Translation.tr("Name, password and connected devices")
                    }
                }
            }
        }
    }
}
