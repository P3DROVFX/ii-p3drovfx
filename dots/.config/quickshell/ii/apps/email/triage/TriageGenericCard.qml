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
    readonly property string kind: card ? (card.kind || "generic") : "generic"

    readonly property bool hasCode: kind === "otp" && Boolean(payload.code)
    readonly property var blocks: payload.blocks || (payload.summary ? [{ role: "paragraph", text: payload.summary }] : [])

    spacing: 18

    // OTP Hero variant (Sunny shape + expressive big digits, no borders)
    ColumnLayout {
        visible: root.hasCode
        Layout.fillWidth: true
        spacing: 12

        RowLayout {
            spacing: 12

            MaterialShape {
                Layout.preferredWidth: 44
                Layout.preferredHeight: 44
                shape: MaterialShape.Shape.Sunny
                color: Appearance.colors.colPrimaryContainer

                MaterialSymbol {
                    anchors.centerIn: parent
                    text: "pin"
                    iconSize: 22
                    color: Appearance.colors.colOnPrimaryContainer
                }
            }

            StyledText {
                text: root.card ? (root.card.subtitle || "") : ""
                font.family: Appearance.font.family.title
                font.pixelSize: Appearance.font.pixelSize.large
                font.weight: Font.Bold
                color: Appearance.colors.colOnSurface
            }
        }

        Rectangle {
            Layout.fillWidth: true
            implicitHeight: 88
            radius: Appearance.rounding.large
            color: Appearance.m3colors.m3surfaceContainerHigh

            StyledText {
                anchors.centerIn: parent
                text: root.payload.code || ""
                font.pixelSize: 40
                font.weight: Font.Bold
                font.family: Appearance.font.family.monospace
                font.letterSpacing: 6
                color: Appearance.colors.colPrimary
            }
        }

        StyledText {
            visible: Boolean(root.payload.expires)
            text: Translation.tr("Expires in ") + (root.payload.expires || "")
            font.pixelSize: Appearance.font.pixelSize.small
            color: Appearance.colors.colOnSurfaceVariant
        }
    }

    ColumnLayout {
        visible: !root.hasCode
        Layout.fillWidth: true
        spacing: 14

        RowLayout {
            Layout.fillWidth: true
            spacing: 14

            MaterialShape {
                visible: root.kind === "github_ci"
                Layout.preferredWidth: 48
                Layout.preferredHeight: 48
                shape: MaterialShape.Shape.Cookie9Sided
                color: root.kind === "github_ci" && root.payload.status === "failing"
                    ? Appearance.m3colors.m3errorContainer
                    : Appearance.colors.colSecondaryContainer

                MaterialSymbol {
                    anchors.centerIn: parent
                    text: root.payload.status === "failing" ? "error" : "check_circle"
                    iconSize: 24
                    color: root.kind === "github_ci" && root.payload.status === "failing"
                        ? Appearance.m3colors.m3onErrorContainer
                        : Appearance.colors.colOnSecondaryContainer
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
                    textFormat: Text.PlainText
                    wrapMode: Text.Wrap
                }

                StyledText {
                    Layout.fillWidth: true
                    visible: root.showDetails && text !== ""
                    text: root.payload.sender || root.card?.subtitle || ""
                    textFormat: Text.PlainText
                    wrapMode: Text.Wrap
                    font.pixelSize: Appearance.font.pixelSize.normal
                    color: Appearance.colors.colOnSurfaceVariant
                }
            }
        }

        // Structured rows from CI notifications
        ColumnLayout {
            visible: (root.payload.rows || []).length > 0
            Layout.fillWidth: true
            spacing: 4

            Repeater {
                model: root.payload.rows || []
                delegate: Rectangle {
                    required property var modelData
                    required property int index
                    readonly property int totalCount: (root.payload.rows || []).length

                    Layout.fillWidth: true
                    Layout.preferredHeight: 46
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

    }

    Rectangle {
        Layout.fillWidth: true
        visible: Boolean(root.payload.highlight)
        implicitHeight: highlightRow.implicitHeight + 24
        radius: Appearance.rounding.large
        color: root.kind === "offer" ? Appearance.colors.colTertiaryContainer : Appearance.colors.colSecondaryContainer

        RowLayout {
            id: highlightRow
            width: parent.width - 32
            anchors.centerIn: parent
            spacing: 12

            MaterialSymbol {
                text: root.kind === "offer" ? "local_offer" : "pause_circle"
                iconSize: 24
                color: highlightText.color
            }

            StyledText {
                id: highlightText
                Layout.fillWidth: true
                text: Translation.tr(root.payload.highlight || "")
                textFormat: Text.PlainText
                wrapMode: Text.Wrap
                color: root.kind === "offer" ? Appearance.colors.colOnTertiaryContainer : Appearance.colors.colOnSecondaryContainer
                font.pixelSize: Appearance.font.pixelSize.large
                font.weight: Font.DemiBold
            }
        }
    }

    Flow {
        Layout.fillWidth: true
        visible: (root.payload.facts || []).length > 0
        spacing: 6

        Repeater {
            model: root.payload.facts || []

            Rectangle {
                id: fact
                required property string modelData

                width: Math.min(parent.width, factText.implicitWidth + 24)
                height: factText.implicitHeight + 16
                radius: Appearance.rounding.normal
                color: Appearance.colors.colSecondaryContainer

                StyledText {
                    id: factText
                    width: fact.width - 24
                    anchors.centerIn: parent
                    text: fact.modelData
                    textFormat: Text.PlainText
                    wrapMode: Text.Wrap
                    color: Appearance.colors.colOnSecondaryContainer
                    font.weight: Font.DemiBold
                }
            }
        }
    }

    // Actions
    Flow {
        id: actions
        Layout.fillWidth: true
        visible: (root.card?.actions || []).length > 0
        spacing: 8

        Repeater {
            model: root.card?.actions || []
            delegate: TriageActionButton {
                required property var modelData
                width: Math.min(implicitWidth, actions.width)
                maximumLabelWidth: Math.max(0, actions.width - (iconName ? 58 : 32))
                label: Translation.tr(modelData.label || "")
                iconName: modelData.icon || ""
                style: modelData.style || "outlined"
                onClicked: root.actionTriggered(modelData, "")
            }
        }
    }

    Rectangle {
        Layout.fillWidth: true
        visible: !root.hasCode && root.blocks.length > 0
        implicitHeight: body.implicitHeight + 32
        radius: Appearance.rounding.large
        color: Appearance.m3colors.m3surfaceContainerHigh

        ColumnLayout {
            id: body
            x: 16
            y: 16
            width: Math.min(parent.width - 32, 640)
            spacing: 8

            Repeater {
                model: root.blocks
                delegate: RowLayout {
                    id: block
                    required property var modelData
                    required property int index

                    Layout.fillWidth: true
                    Layout.topMargin: index > 0 && modelData.role === "heading" ? 8 : 0
                    spacing: 10

                    Rectangle {
                        visible: block.modelData.role === "item"
                        Layout.preferredWidth: 5
                        Layout.preferredHeight: 5
                        Layout.alignment: Qt.AlignTop
                        Layout.topMargin: 7
                        radius: width / 2
                        color: Appearance.colors.colOnSurfaceVariant
                    }

                    StyledText {
                        Layout.fillWidth: true
                        text: block.modelData.text
                        textFormat: Text.PlainText
                        wrapMode: Text.Wrap
                        font.pixelSize: block.modelData.role === "heading"
                            ? Appearance.font.pixelSize.large : Appearance.font.pixelSize.normal
                        font.weight: block.modelData.role === "heading" ? Font.DemiBold : Font.Normal
                        color: Appearance.colors.colOnSurface
                        lineHeight: 1.35
                    }
                }
            }
        }
    }
}
