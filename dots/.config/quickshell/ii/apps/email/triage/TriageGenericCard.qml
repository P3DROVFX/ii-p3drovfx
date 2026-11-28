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

    spacing: 18

    // OTP Hero variant (Sunny shape + expressive big digits, no borders)
    ColumnLayout {
        visible: root.kind === "otp" && Boolean(root.payload.code)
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

    // Standard / Order / CI Hero
    ColumnLayout {
        visible: !(root.kind === "otp" && Boolean(root.payload.code))
        Layout.fillWidth: true
        spacing: 14

        RowLayout {
            Layout.fillWidth: true
            spacing: 14

            MaterialShape {
                visible: root.kind === "github_ci" || root.kind === "order"
                Layout.preferredWidth: 48
                Layout.preferredHeight: 48
                shape: root.kind === "github_ci" ? MaterialShape.Shape.Cookie9Sided : MaterialShape.Shape.Cookie6Sided
                color: root.kind === "github_ci" && root.payload.status === "failing"
                    ? Appearance.m3colors.m3errorContainer
                    : Appearance.colors.colSecondaryContainer

                MaterialSymbol {
                    anchors.centerIn: parent
                    text: root.kind === "github_ci"
                        ? (root.payload.status === "failing" ? "error" : "check_circle")
                        : "local_shipping"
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

        // Order key-value grouped rows (surfaces + gaps, no divider lines)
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

        // Clean summary box (surface fill, no borders)
        Rectangle {
            visible: Boolean(root.payload.summary)
            Layout.fillWidth: true
            implicitHeight: Math.min(260, summaryTxt.implicitHeight + 28)
            radius: Appearance.rounding.large
            color: Appearance.m3colors.m3surfaceContainerHigh

            StyledFlickable {
                anchors.fill: parent
                anchors.margins: 14
                contentHeight: summaryTxt.implicitHeight
                clip: true

                StyledText {
                    id: summaryTxt
                    width: parent.width
                    text: root.payload.summary || ""
                    font.pixelSize: Appearance.font.pixelSize.normal
                    color: Appearance.colors.colOnSurface
                    wrapMode: Text.WordWrap
                    lineHeight: 1.4
                }
            }
        }
    }

    // Actions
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
