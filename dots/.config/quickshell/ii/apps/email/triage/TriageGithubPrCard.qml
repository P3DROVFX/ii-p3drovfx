import QtQuick
import QtQuick.Layouts
import qs.modules.common
import qs.modules.common.widgets
import qs.services

ColumnLayout {
    id: root

    property var card: null
    property bool showDetails: false
    property bool enriching: false
    signal actionTriggered(var action, string extraText)

    readonly property var payload: (card && card.payload) ? card.payload : ({})
    readonly property bool hasDiffStats: payload.additions !== null && payload.additions !== undefined && payload.deletions !== null && payload.deletions !== undefined
    readonly property int additions: hasDiffStats ? Number(payload.additions || 0) : 0
    readonly property int deletions: hasDiffStats ? Number(payload.deletions || 0) : 0
    readonly property real addRatio: (additions + deletions) > 0 ? (additions / (additions + deletions)) : 0.5

    property bool showInlineComment: false

    spacing: 18

    // Header row with title + author + M3E SoftBurst ornament
    RowLayout {
        Layout.fillWidth: true
        spacing: 16

        ColumnLayout {
            Layout.fillWidth: true
            spacing: 8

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

            RowLayout {
                spacing: 8

                Rectangle {
                    Layout.preferredWidth: 26
                    Layout.preferredHeight: 26
                    radius: 13
                    color: Appearance.m3colors.m3successContainer

                    StyledText {
                        anchors.centerIn: parent
                        text: root.payload.authorInitials || "PR"
                        font.pixelSize: Appearance.font.pixelSize.smaller
                        font.weight: Font.Bold
                        color: Appearance.m3colors.m3onSuccessContainer
                    }
                }

                StyledText {
                    text: root.payload.author || ""
                    font.pixelSize: Appearance.font.pixelSize.normal
                    font.weight: Font.DemiBold
                    color: Appearance.colors.colOnSurface
                }

                StyledText {
                    text: root.card ? (root.card.subtitle || "") : ""
                    font.pixelSize: Appearance.font.pixelSize.normal
                    color: Appearance.colors.colOnSurfaceVariant
                }
            }
        }

        // Right-side M3E SoftBurst ornament
        Item {
            Layout.preferredWidth: 74
            Layout.preferredHeight: 74
            Layout.alignment: Qt.AlignTop

            MaterialShape {
                anchors.fill: parent
                shape: MaterialShape.Shape.SoftBurst
                color: Appearance.m3colors.m3surfaceContainerHighest

                MaterialSymbol {
                    anchors.centerIn: parent
                    text: "description"
                    iconSize: 32
                    color: Appearance.colors.colOnSurfaceVariant
                }
            }

            Rectangle {
                width: 28
                height: 28
                radius: 14
                anchors.right: parent.right
                anchors.bottom: parent.bottom
                color: Appearance.colors.colPrimary

                MaterialSymbol {
                    anchors.centerIn: parent
                    text: "merge_type"
                    iconSize: 16
                    color: Appearance.colors.colOnPrimary
                }
            }
        }
    }

    // Diff & Branch & CI card (surface elevation, no borders)
    Rectangle {
        Layout.fillWidth: true
        implicitHeight: diffCol.implicitHeight + 32
        radius: Appearance.rounding.large
        color: Appearance.m3colors.m3surfaceContainerHigh

        ColumnLayout {
            id: diffCol
            anchors.fill: parent
            anchors.margins: 16
            spacing: 12

            RowLayout {
                Layout.fillWidth: true
                spacing: 10

                StyledText {
                    visible: root.hasDiffStats
                    text: "+" + root.additions
                    font.pixelSize: 22
                    font.weight: Font.Bold
                    font.family: Appearance.font.family.monospace
                    color: Appearance.m3colors.m3success
                }

                StyledText {
                    visible: root.hasDiffStats
                    text: "−" + root.deletions
                    font.pixelSize: 22
                    font.weight: Font.Bold
                    font.family: Appearance.font.family.monospace
                    color: Appearance.m3colors.m3error
                }

                StyledText {
                    visible: !root.hasDiffStats
                    text: root.enriching ? Translation.tr("Loading PR stats via GitHub CLI...") : (root.payload.summary || Translation.tr("Pull request review requested"))
                    Layout.fillWidth: true
                    font.pixelSize: Appearance.font.pixelSize.normal
                    color: Appearance.colors.colOnSurfaceVariant
                    wrapMode: Text.WordWrap
                    maximumLineCount: 3
                    elide: Text.ElideRight
                }

                Item { Layout.fillWidth: true; visible: root.hasDiffStats }

                StyledText {
                    visible: root.hasDiffStats
                    text: (root.payload.changedFiles || 0) + " " + Translation.tr("files") + " · " + (root.payload.commits || 0) + " " + Translation.tr("commits")
                    font.pixelSize: Appearance.font.pixelSize.small
                    color: Appearance.colors.colOnSurfaceVariant
                }
            }

            // Proportional additions/deletions bar
            Item {
                visible: root.hasDiffStats && (root.additions + root.deletions) > 0
                Layout.fillWidth: true
                Layout.preferredHeight: 8

                Rectangle {
                    id: addBar
                    anchors.left: parent.left
                    anchors.top: parent.top
                    anchors.bottom: parent.bottom
                    width: root.deletions > 0
                        ? Math.max(12, Math.min(parent.width - 16, (parent.width - 4) * root.addRatio))
                        : parent.width
                    radius: 4
                    color: Appearance.m3colors.m3success
                }

                Rectangle {
                    visible: root.deletions > 0
                    anchors.left: addBar.right
                    anchors.leftMargin: 4
                    anchors.right: parent.right
                    anchors.top: parent.top
                    anchors.bottom: parent.bottom
                    radius: 4
                    color: Appearance.m3colors.m3error
                }
            }

            // Branches + CI status pill
            RowLayout {
                visible: Boolean(root.payload.baseBranch) || Boolean(root.payload.ciState)
                Layout.fillWidth: true
                spacing: 8

                Rectangle {
                    visible: Boolean(root.payload.baseBranch)
                    implicitWidth: baseText.implicitWidth + 16
                    implicitHeight: 26
                    radius: Appearance.rounding.verysmall
                    color: Appearance.m3colors.m3surfaceContainerHighest

                    StyledText {
                        id: baseText
                        anchors.centerIn: parent
                        text: root.payload.baseBranch || ""
                        font.family: Appearance.font.family.monospace
                        font.pixelSize: Appearance.font.pixelSize.smaller
                        color: Appearance.colors.colOnSurface
                    }
                }

                StyledText {
                    visible: Boolean(root.payload.baseBranch) && Boolean(root.payload.headBranch)
                    text: "←"
                    color: Appearance.colors.colOnSurfaceVariant
                }

                Rectangle {
                    visible: Boolean(root.payload.headBranch)
                    implicitWidth: headText.implicitWidth + 16
                    implicitHeight: 26
                    radius: Appearance.rounding.verysmall
                    color: Appearance.m3colors.m3surfaceContainerHighest

                    StyledText {
                        id: headText
                        anchors.centerIn: parent
                        text: root.payload.headBranch || ""
                        font.family: Appearance.font.family.monospace
                        font.pixelSize: Appearance.font.pixelSize.smaller
                        color: Appearance.colors.colOnSurface
                    }
                }

                Item { Layout.fillWidth: true }

                Rectangle {
                    visible: Boolean(root.payload.ciState)
                    implicitWidth: ciRow.implicitWidth + 18
                    implicitHeight: 28
                    radius: 14
                    color: root.payload.ciState === "passing"
                        ? Appearance.m3colors.m3successContainer
                        : (root.payload.ciState === "failing" ? Appearance.m3colors.m3errorContainer : Appearance.colors.colSecondaryContainer)

                    RowLayout {
                        id: ciRow
                        anchors.centerIn: parent
                        spacing: 6

                        MaterialSymbol {
                            text: root.payload.ciState === "passing" ? "check_circle" : (root.payload.ciState === "failing" ? "cancel" : "schedule")
                            iconSize: 15
                            color: root.payload.ciState === "passing"
                                ? Appearance.m3colors.m3onSuccessContainer
                                : (root.payload.ciState === "failing" ? Appearance.m3colors.m3onErrorContainer : Appearance.colors.colOnSecondaryContainer)
                        }

                        StyledText {
                            text: root.payload.ciState === "passing" ? Translation.tr("CI passing")
                                : (root.payload.ciState === "failing" ? Translation.tr("CI failing") : Translation.tr("CI pending"))
                            font.pixelSize: Appearance.font.pixelSize.smaller
                            font.weight: Font.DemiBold
                            color: root.payload.ciState === "passing"
                                ? Appearance.m3colors.m3onSuccessContainer
                                : (root.payload.ciState === "failing" ? Appearance.m3colors.m3onErrorContainer : Appearance.colors.colOnSecondaryContainer)
                        }
                    }
                }
            }
        }
    }

    // Optional inline comment box when user clicks "Comment" (no borders)
    RowLayout {
        visible: root.showInlineComment
        Layout.fillWidth: true
        spacing: 8

        Rectangle {
            Layout.fillWidth: true
            Layout.preferredHeight: 42
            radius: Math.min(height / 2, Appearance.rounding.large)
            color: prCommentInput.activeFocus ? Appearance.m3colors.m3surfaceContainerHighest : Appearance.m3colors.m3surfaceContainerHigh

            TextInput {
                id: prCommentInput
                anchors.fill: parent
                anchors.leftMargin: 16
                anchors.rightMargin: 16
                verticalAlignment: TextInput.AlignVCenter
                color: Appearance.colors.colOnSurface
                font.pixelSize: Appearance.font.pixelSize.normal
                clip: true

                StyledText {
                    anchors.verticalCenter: parent.verticalCenter
                    visible: !prCommentInput.text && !prCommentInput.activeFocus
                    text: Translation.tr("Write a comment on this PR...")
                    color: Appearance.colors.colOnSurfaceVariant
                    opacity: 0.75
                }

                Keys.onReturnPressed: submitPrComment()
            }
        }

        TriageActionButton {
            label: Translation.tr("Send")
            iconName: "send"
            style: "primary"
            onClicked: submitPrComment()
        }
    }

    // Action buttons: Approve | Open PR (dashed) | Comment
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
                onClicked: {
                    if (modelData.handler === "toggle_reply") {
                        root.showInlineComment = !root.showInlineComment;
                        if (root.showInlineComment) prCommentInput.forceActiveFocus();
                    } else {
                        root.actionTriggered(modelData, "");
                    }
                }
            }
        }
    }

    function submitPrComment() {
        const txt = prCommentInput.text.trim();
        if (!txt) return;
        root.actionTriggered({
            id: "gh_comment",
            handler: "gh_comment",
            repo: root.payload.repo || "",
            prNumber: root.payload.prNumber || 0
        }, txt);
        prCommentInput.text = "";
        root.showInlineComment = false;
    }
}
