import QtQuick
import QtQuick.Layouts
import qs.modules.common
import qs.modules.common.widgets
import qs.services

ColumnLayout {
    id: root

    property var card: null
    property bool showDetails: false
    signal actionTriggered(var action, string extraText)

    readonly property var payload: (card && card.payload) ? card.payload : ({})

    spacing: 20

    // Hero row: Expressive Cookie12Sided shape + Title + Provider
    RowLayout {
        Layout.fillWidth: true
        spacing: 16

        MaterialShape {
            Layout.preferredWidth: 54
            Layout.preferredHeight: 54
            shape: MaterialShape.Shape.Cookie12Sided
            color: Appearance.colors.colPrimaryContainer

            MaterialSymbol {
                anchors.centerIn: parent
                text: "shield"
                iconSize: 26
                color: Appearance.colors.colOnPrimaryContainer
            }
        }

        ColumnLayout {
            Layout.fillWidth: true
            spacing: 2

            StyledText {
                Layout.fillWidth: true
                text: root.card ? (root.card.title || "") : ""
                font.family: Appearance.font.family.title
                font.pixelSize: Math.round(Appearance.font.pixelSize.huge)
                font.weight: Font.Bold
                color: Appearance.colors.colOnSurface
                wrapMode: Text.WordWrap
                maximumLineCount: 2
                elide: Text.ElideRight
            }

            StyledText {
                Layout.fillWidth: true
                text: root.card ? (root.card.subtitle || "") : ""
                font.pixelSize: Appearance.font.pixelSize.normal
                color: Appearance.colors.colOnSurfaceVariant
            }
        }
    }

    // Structured metadata strip (Surface elevation, no borders)
    Rectangle {
        Layout.fillWidth: true
        implicitHeight: metaGrid.implicitHeight + 28
        radius: Appearance.rounding.large
        color: Appearance.m3colors.m3surfaceContainerHigh

        GridLayout {
            id: metaGrid
            anchors.fill: parent
            anchors.margins: 14
            columns: width < 520 ? 2 : 4
            columnSpacing: 16
            rowSpacing: 12

            Repeater {
                model: [
                    { icon: "computer", label: Translation.tr("Device"), value: root.payload.device || "—", note: "" },
                    { icon: "schedule", label: Translation.tr("When"), value: root.payload.when || "—", note: "" },
                    { icon: "location_on", label: Translation.tr("Where"), value: root.payload.where || "—", note: root.payload.whereNote || "" },
                    { icon: "account_circle", label: Translation.tr("Account"), value: root.payload.account || "—", note: "" }
                ]
                delegate: RowLayout {
                    required property var modelData
                    Layout.fillWidth: true
                    Layout.alignment: Qt.AlignTop
                    spacing: 8

                    MaterialSymbol {
                        Layout.alignment: Qt.AlignTop
                        Layout.topMargin: 2
                        text: modelData.icon
                        iconSize: 16
                        color: Appearance.colors.colOnSurfaceVariant
                    }

                    ColumnLayout {
                        Layout.fillWidth: true
                        spacing: 2

                        StyledText {
                            text: modelData.label
                            font.pixelSize: Appearance.font.pixelSize.smallest
                            font.weight: Font.Bold
                            color: Appearance.colors.colOnSurfaceVariant
                        }

                        StyledText {
                            Layout.fillWidth: true
                            text: modelData.value
                            font.pixelSize: Appearance.font.pixelSize.normal
                            font.weight: Font.Bold
                            color: Appearance.colors.colOnSurface
                            elide: Text.ElideRight
                        }

                        StyledText {
                            visible: modelData.note !== ""
                            text: modelData.note
                            font.pixelSize: Appearance.font.pixelSize.smaller
                            color: Appearance.colors.colOnSurfaceVariant
                            opacity: 0.8
                        }
                    }
                }
            }
        }
    }

    // Excerpt from email
    ColumnLayout {
        Layout.fillWidth: true
        spacing: 4
        visible: Boolean(root.payload.excerpt)

        StyledText {
            text: Translation.tr("From the email")
            font.pixelSize: Appearance.font.pixelSize.smallest
            font.weight: Font.Bold
            color: Appearance.colors.colOnSurfaceVariant
        }

        StyledText {
            Layout.fillWidth: true
            text: root.payload.excerpt || ""
            font.pixelSize: Appearance.font.pixelSize.normal
            color: Appearance.colors.colOnSurface
            wrapMode: Text.WordWrap
        }
    }

    // Extra technical details (toggled via "Details")
    Rectangle {
        visible: root.showDetails && Boolean(root.payload.ip)
        Layout.fillWidth: true
        implicitHeight: ipRow.implicitHeight + 16
        radius: Appearance.rounding.normal
        color: Appearance.m3colors.m3surfaceContainerHighest

        RowLayout {
            id: ipRow
            anchors.fill: parent
            anchors.margins: 8
            spacing: 8
            MaterialSymbol {
                text: "lan"
                iconSize: 16
                color: Appearance.colors.colOnSurfaceVariant
            }
            StyledText {
                text: "IP: " + (root.payload.ip || "")
                font.family: Appearance.font.family.monospace
                font.pixelSize: Appearance.font.pixelSize.small
                color: Appearance.colors.colOnSurfaceVariant
            }
        }
    }

    // Prompt + Action buttons
    ColumnLayout {
        Layout.fillWidth: true
        spacing: 6

        StyledText {
            text: root.payload.question || Translation.tr("Was this you?")
            font.family: Appearance.font.family.title
            font.pixelSize: Appearance.font.pixelSize.large
            font.weight: Font.Bold
            color: Appearance.colors.colOnSurface
        }

        StyledText {
            Layout.fillWidth: true
            text: root.payload.questionDetail || ""
            font.pixelSize: Appearance.font.pixelSize.normal
            color: Appearance.colors.colOnSurfaceVariant
            wrapMode: Text.WordWrap
        }
    }

    Flow {
        Layout.fillWidth: true
        spacing: 10

        Repeater {
            model: (root.card && root.card.actions) ? root.card.actions : []
            delegate: TriageActionButton {
                required property var modelData
                label: modelData.label || ""
                iconName: modelData.icon || ""
                style: modelData.style || "outlined"
                onClicked: root.actionTriggered(modelData, "")
            }
        }
    }
}
