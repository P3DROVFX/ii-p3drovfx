import QtQuick
import QtQuick.Layouts
import qs.modules.common
import qs.modules.common.widgets
import qs.services

ColumnLayout {
    id: root

    property var card: null
    property bool showDetails: false
    property bool paid: false
    signal actionTriggered(var action, string extraText)

    readonly property var payload: (card && card.payload) ? card.payload : ({})

    spacing: 20

    // Hero amount (expressive big digits) + Clover4Leaf ornament
    RowLayout {
        Layout.fillWidth: true
        spacing: 16

        ColumnLayout {
            Layout.fillWidth: true
            spacing: 4

            RowLayout {
                spacing: 10

                StyledText {
                    text: root.payload.amount || (root.card ? root.card.title : "")
                    font.family: Appearance.font.family.title
                    font.pixelSize: 38
                    font.weight: Font.Bold
                    color: Appearance.colors.colOnSurface
                }

                Rectangle {
                    visible: root.paid
                    implicitWidth: paidLabel.implicitWidth + 16
                    implicitHeight: 26
                    radius: 13
                    color: Appearance.m3colors.m3successContainer

                    StyledText {
                        id: paidLabel
                        anchors.centerIn: parent
                        text: Translation.tr("Paid")
                        font.pixelSize: Appearance.font.pixelSize.smaller
                        font.weight: Font.Bold
                        color: Appearance.m3colors.m3onSuccessContainer
                    }
                }
            }

            StyledText {
                text: root.payload.amountLabel || Translation.tr("Amount due")
                font.pixelSize: Appearance.font.pixelSize.normal
                color: Appearance.colors.colOnSurfaceVariant
            }
        }

        Item { Layout.fillWidth: true }

        // Credit card M3E Clover4Leaf ornament
        Item {
            Layout.preferredWidth: 74
            Layout.preferredHeight: 74
            Layout.alignment: Qt.AlignRight | Qt.AlignTop

            MaterialShape {
                anchors.fill: parent
                shape: MaterialShape.Shape.Clover4Leaf
                color: Appearance.m3colors.m3surfaceContainerHighest

                MaterialSymbol {
                    anchors.centerIn: parent
                    text: "credit_card"
                    iconSize: 32
                    color: Appearance.colors.colOnSurfaceVariant
                }
            }

            Rectangle {
                width: 26
                height: 26
                radius: 13
                anchors.right: parent.right
                anchors.bottom: parent.bottom
                color: Appearance.colors.colPrimary

                MaterialSymbol {
                    anchors.centerIn: parent
                    text: "receipt_long"
                    iconSize: 14
                    color: Appearance.colors.colOnPrimary
                }
            }
        }
    }

    // Grouped M3E rows (surfaces + gaps, ZERO divider lines)
    ColumnLayout {
        Layout.fillWidth: true
        spacing: 4
        visible: (root.payload.rows || []).length > 0

        Repeater {
            model: root.payload.rows || []
            delegate: Rectangle {
                required property var modelData
                required property int index
                readonly property int totalCount: (root.payload.rows || []).length

                Layout.fillWidth: true
                Layout.preferredHeight: 48
                color: Appearance.m3colors.m3surfaceContainerHigh
                topLeftRadius: index === 0 ? Appearance.rounding.large : Appearance.rounding.verysmall
                topRightRadius: index === 0 ? Appearance.rounding.large : Appearance.rounding.verysmall
                bottomLeftRadius: index === totalCount - 1 ? Appearance.rounding.large : Appearance.rounding.verysmall
                bottomRightRadius: index === totalCount - 1 ? Appearance.rounding.large : Appearance.rounding.verysmall

                RowLayout {
                    anchors.fill: parent
                    anchors.leftMargin: 16
                    anchors.rightMargin: 16

                    StyledText {
                        text: modelData.label || ""
                        font.pixelSize: Appearance.font.pixelSize.normal
                        color: Appearance.colors.colOnSurfaceVariant
                    }

                    Item { Layout.fillWidth: true }

                    StyledText {
                        text: modelData.value || ""
                        font.pixelSize: Appearance.font.pixelSize.normal
                        font.weight: Font.Bold
                        color: Appearance.colors.colOnSurface
                    }
                }
            }
        }
    }

    // Barcode detail if present and Details toggled
    Rectangle {
        visible: root.showDetails && Boolean(root.payload.barcode)
        Layout.fillWidth: true
        implicitHeight: barcodeTxt.implicitHeight + 16
        radius: Appearance.rounding.normal
        color: Appearance.m3colors.m3surfaceContainerHighest

        StyledText {
            id: barcodeTxt
            anchors.fill: parent
            anchors.margins: 8
            text: root.payload.barcode || ""
            font.family: Appearance.font.family.monospace
            font.pixelSize: Appearance.font.pixelSize.smaller
            color: Appearance.colors.colOnSurfaceVariant
            wrapMode: Text.WrapAnywhere
        }
    }

    // Action buttons: Pay now (filled) | Mark paid (dashed)
    Flow {
        Layout.fillWidth: true
        spacing: 10

        Repeater {
            model: (root.card && root.card.actions) ? root.card.actions : []
            delegate: TriageActionButton {
                required property var modelData
                label: (modelData.id === "mark_paid" && root.paid) ? Translation.tr("Paid") : (modelData.label || "")
                iconName: modelData.icon || ""
                style: modelData.style || "outlined"
                onClicked: root.actionTriggered(modelData, "")
            }
        }
    }
}
