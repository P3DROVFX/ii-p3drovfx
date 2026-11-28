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

    spacing: 16

    // Author header
    RowLayout {
        Layout.fillWidth: true
        spacing: 12

        MaterialShape {
            Layout.preferredWidth: 44
            Layout.preferredHeight: 44
            shape: MaterialShape.Shape.Cookie7Sided
            color: Appearance.colors.colSecondaryContainer

            StyledText {
                anchors.centerIn: parent
                text: root.payload.authorInitials || "GH"
                font.pixelSize: Appearance.font.pixelSize.normal
                font.weight: Font.Bold
                color: Appearance.colors.colOnSecondaryContainer
            }
        }

        ColumnLayout {
            Layout.fillWidth: true
            spacing: 2

            StyledText {
                Layout.fillWidth: true
                text: root.payload.author || (root.card ? root.card.title : "")
                font.family: Appearance.font.family.title
                font.pixelSize: Appearance.font.pixelSize.large
                font.weight: Font.Bold
                color: Appearance.colors.colOnSurface
                elide: Text.ElideRight
            }

            StyledText {
                Layout.fillWidth: true
                text: root.card ? (root.card.subtitle || "") : ""
                font.pixelSize: Appearance.font.pixelSize.small
                color: Appearance.colors.colOnSurfaceVariant
            }
        }
    }

    // Comment body container (Surface elevation, no borders)
    Rectangle {
        Layout.fillWidth: true
        implicitHeight: Math.min(300, commentBodyText.implicitHeight + 32)
        radius: Appearance.rounding.large
        color: Appearance.m3colors.m3surfaceContainerHigh

        StyledFlickable {
            anchors.fill: parent
            anchors.margins: 16
            contentHeight: commentBodyText.implicitHeight
            clip: true

            StyledText {
                id: commentBodyText
                width: parent.width
                text: root.payload.commentBody || ""
                font.pixelSize: Appearance.font.pixelSize.normal
                color: Appearance.colors.colOnSurface
                wrapMode: Text.WordWrap
                lineHeight: 1.4
            }
        }
    }

    // Extra details when toggled
    StyledText {
        visible: root.showDetails && Boolean(root.payload.prUrl)
        Layout.fillWidth: true
        text: root.payload.prUrl || ""
        font.family: Appearance.font.family.monospace
        font.pixelSize: Appearance.font.pixelSize.smaller
        color: Appearance.colors.colOnSurfaceVariant
        elide: Text.ElideMiddle
    }

    // Inline reply bar + quick reactions (surface fill, no solid borders)
    RowLayout {
        Layout.fillWidth: true
        spacing: 10

        Rectangle {
            Layout.fillWidth: true
            Layout.preferredHeight: 44
            radius: Math.min(height / 2, Appearance.rounding.large)
            color: replyInput.activeFocus ? Appearance.m3colors.m3surfaceContainerHighest : Appearance.m3colors.m3surfaceContainerHigh

            Behavior on color {
                enabled: !Appearance.reducedMotion
                animation: Appearance.animation.elementMoveFast.colorAnimation.createObject(parent)
            }

            RowLayout {
                anchors.fill: parent
                anchors.leftMargin: 16
                anchors.rightMargin: 6
                spacing: 8

                TextInput {
                    id: replyInput
                    Layout.fillWidth: true
                    color: Appearance.colors.colOnSurface
                    font.pixelSize: Appearance.font.pixelSize.normal
                    font.family: Appearance.font.family.main
                    clip: true
                    selectByMouse: true

                    StyledText {
                        anchors.verticalCenter: parent.verticalCenter
                        visible: !replyInput.text && !replyInput.activeFocus
                        text: root.payload.replyPlaceholder || Translation.tr("Reply...")
                        font.pixelSize: Appearance.font.pixelSize.normal
                        color: Appearance.colors.colOnSurfaceVariant
                        opacity: 0.75
                    }

                    Keys.onReturnPressed: {
                        if (replyInput.text.trim().length > 0) {
                            sendReply();
                        }
                    }
                }

                RippleButton {
                    Layout.preferredWidth: 32
                    Layout.preferredHeight: 32
                    buttonRadius: 16
                    enabled: replyInput.text.trim().length > 0
                    colBackground: enabled ? Appearance.colors.colPrimary : Appearance.colors.colLayer2
                    colBackgroundHover: enabled ? Appearance.colors.colPrimaryHover : Appearance.colors.colLayer2
                    colRipple: Appearance.colors.colPrimaryActive
                    onClicked: sendReply()

                    contentItem: MaterialSymbol {
                        anchors.centerIn: parent
                        text: "send"
                        iconSize: 16
                        color: parent.enabled ? Appearance.colors.colOnPrimary : Appearance.colors.colOnSurfaceVariant
                    }
                }
            }
        }

        Repeater {
            model: (root.card && root.card.actions) ? root.card.actions : []
            delegate: TriageActionButton {
                required property var modelData
                label: modelData.style === "icon" ? "" : (modelData.label || "")
                iconName: modelData.icon || ""
                style: modelData.style || "icon"
                onClicked: root.actionTriggered(modelData, "")
            }
        }
    }

    function sendReply() {
        const msg = replyInput.text.trim();
        if (!msg) return;
        root.actionTriggered({
            id: "gh_comment",
            handler: "gh_comment",
            repo: root.payload.repo || "",
            prNumber: root.payload.prNumber || 0
        }, msg);
        replyInput.text = "";
    }
}
