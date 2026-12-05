import qs.modules.common
import qs.modules.common.widgets
import QtQuick
import QtQuick.Layouts
import Quickshell

Rectangle {
    id: rootBox
    property string title: ""
    property string text: ""
    property string codeSnippet: ""
    property string icon: "code"
    /// Snippets that are shell commands rather than data want `Text.Wrap`: breaking
    /// anywhere splits a path mid-token and the reader has to reassemble it.
    property int snippetWrapMode: Text.WrapAnywhere

    // ── Running it here instead ─────────────────────────────────────────────
    /**
     * An optional button that performs what the snippet describes.
     *
     * A command in a copyable box assumes a terminal and a keyboard to paste it into.
     * That assumption holds on a desktop and fails completely on the device this shell's
     * tablet family is for — and the commands that end up in these boxes are exactly the
     * ones standing between that device and a working keyboard. So the snippet stays,
     * for the people who want to read what will run, and it gets a button beside it.
     *
     * Left empty the box behaves exactly as it always did.
     */
    property string actionText: ""
    property string actionIcon: "play_arrow"
    /// While true the button shows `busyText` and cannot be pressed again.
    property bool actionBusy: false
    property string busyText: ""
    /// Shown under the snippet once something has been attempted: what happened.
    property string statusText: ""
    property bool statusIsError: false

    /// A second, quieter way to the same end — the download is the button above, and
    /// compiling here is this one. Shares `actionBusy`: both write the same binary.
    /// Left empty, only the one button shows.
    property string secondaryActionText: ""
    property string secondaryActionIcon: "construction"

    signal actionClicked()
    signal secondaryActionClicked()

    readonly property GroupPosition groupPosition: GroupPosition {
        item: rootBox
    }
    readonly property int itemIndex: groupPosition.index

    readonly property int totalItems: groupPosition.count

    property bool isFirst: itemIndex === 0
    property bool isLast: itemIndex === totalItems - 1

    readonly property bool isPressed: {
        for (var i = 0; i < snippetRow.children.length; ++i) {
            var child = snippetRow.children[i];
            if (child.isPressed === true || (child.down !== undefined && child.down === true))
                return true;
        }
        return false;
    }

    readonly property bool prevIsPressed: groupPosition.previousPressed

    readonly property bool nextIsPressed: groupPosition.nextPressed

    readonly property real rFull: Appearance.rounding.scale === 0 ? 0 : Math.min(height / 2, Appearance.rounding.large)

    topLeftRadius: (isPressed || prevIsPressed) ? rFull : (isFirst ? Appearance.rounding.large : Appearance.rounding.verysmall)
    topRightRadius: (isPressed || prevIsPressed) ? rFull : (isFirst ? Appearance.rounding.large : Appearance.rounding.verysmall)
    bottomLeftRadius: (isPressed || nextIsPressed) ? rFull : (isLast ? Appearance.rounding.large : Appearance.rounding.verysmall)
    bottomRightRadius: (isPressed || nextIsPressed) ? rFull : (isLast ? Appearance.rounding.large : Appearance.rounding.verysmall)

    Behavior on topLeftRadius {
        enabled: rootBox.groupPosition.settled
        NumberAnimation {
            duration: Appearance.animation.elementMoveFast.duration
            easing.type: Appearance.animation.elementMoveFast.type
            easing.bezierCurve: Appearance.animation.elementMoveFast.bezierCurve
        }
    }
    Behavior on topRightRadius {
        enabled: rootBox.groupPosition.settled
        NumberAnimation {
            duration: Appearance.animation.elementMoveFast.duration
            easing.type: Appearance.animation.elementMoveFast.type
            easing.bezierCurve: Appearance.animation.elementMoveFast.bezierCurve
        }
    }
    Behavior on bottomLeftRadius {
        enabled: rootBox.groupPosition.settled
        NumberAnimation {
            duration: Appearance.animation.elementMoveFast.duration
            easing.type: Appearance.animation.elementMoveFast.type
            easing.bezierCurve: Appearance.animation.elementMoveFast.bezierCurve
        }
    }
    Behavior on bottomRightRadius {
        enabled: rootBox.groupPosition.settled
        NumberAnimation {
            duration: Appearance.animation.elementMoveFast.duration
            easing.type: Appearance.animation.elementMoveFast.type
            easing.bezierCurve: Appearance.animation.elementMoveFast.bezierCurve
        }
    }

    color: Appearance.colors.colTertiaryContainer
    implicitWidth: mainColumn.implicitWidth
    implicitHeight: mainColumn.implicitHeight + 24

    ColumnLayout {
        id: mainColumn
        anchors.left: parent.left
        anchors.right: parent.right
        anchors.top: parent.top
        anchors.margins: 12
        spacing: 8

        RowLayout {
            spacing: 12
            Layout.fillWidth: true

            MaterialShapeWrappedMaterialSymbol {
                id: icon
                Layout.fillWidth: false
                Layout.alignment: Qt.AlignTop
                text: rootBox.icon
                shape: MaterialShape.Shape.Cookie4Sided
                iconSize: 18
                padding: 6
                color: Appearance.colors.colTertiary
                colSymbol: Appearance.colors.colOnTertiary
            }

            ColumnLayout {
                Layout.fillWidth: true
                spacing: 4

                StyledText {
                    Layout.fillWidth: true
                    text: rootBox.title
                    font.bold: true
                    color: Appearance.colors.colOnTertiaryContainer
                }

                StyledText {
                    Layout.fillWidth: true
                    text: rootBox.text
                    color: Appearance.colors.colOnTertiaryContainer
                    wrapMode: Text.WordWrap
                    font.pixelSize: Appearance.font.pixelSize.small
                    visible: rootBox.text !== ""
                }
            }
        }

        // Snippet container with copy button
        Rectangle {
            Layout.fillWidth: true
            implicitHeight: snippetRow.implicitHeight + 12
            radius: Appearance.rounding.small
            color: Appearance.colors.colSurfaceContainerHigh
            visible: rootBox.codeSnippet !== ""

            RowLayout {
                id: snippetRow
                anchors.fill: parent
                anchors.margins: 8
                spacing: 8

                StyledText {
                    Layout.fillWidth: true
                    text: rootBox.codeSnippet
                    font.family: Appearance.font.family.monospace || "monospace"
                    font.pixelSize: Appearance.font.pixelSize.smallest
                    color: Appearance.colors.colOnSurface
                    wrapMode: rootBox.snippetWrapMode
                }

                RippleButton {
                    Layout.preferredWidth: 32
                    Layout.preferredHeight: 32
                    Layout.alignment: Qt.AlignTop
                    buttonRadius: Appearance.rounding.full
                    colBackground: Appearance.colors.colSurfaceContainerHighest
                    colBackgroundHover: Appearance.colors.colSurfaceContainerHighestHover
                    property bool copied: false

                    contentItem: MaterialSymbol {
                        anchors.centerIn: parent
                        text: parent.copied ? "check" : "content_copy"
                        iconSize: 16
                        color: parent.copied ? Appearance.colors.colPrimary : Appearance.colors.colOnSurface
                    }

                    onClicked: {
                        Quickshell.execDetached(["bash", "-c", "wl-copy '" + rootBox.codeSnippet.replace(/'/g, "'\\''") + "'"]);
                        copied = true;
                        copyResetTimer.restart();
                    }

                    Timer {
                        id: copyResetTimer
                        interval: 1500
                        repeat: false
                        onTriggered: parent.copied = false;
                    }
                }
            }
        }

        RowLayout {
            Layout.fillWidth: true
            spacing: 8
            visible: rootBox.actionText !== "" || rootBox.statusText !== ""

            RippleButtonWithIcon {
                visible: rootBox.actionText !== ""
                buttonRadius: Appearance.rounding.small
                materialIcon: rootBox.actionBusy ? "hourglass_top" : rootBox.actionIcon
                mainText: rootBox.actionBusy && rootBox.busyText !== ""
                    ? rootBox.busyText : rootBox.actionText
                enabled: !rootBox.actionBusy
                colBackground: Appearance.colors.colTertiary
                colText: Appearance.colors.colOnTertiary
                onClicked: rootBox.actionClicked()
            }

            // Same hue family as the box, one step quieter than the filled button beside it.
            RippleButtonWithIcon {
                visible: rootBox.actionText !== "" && rootBox.secondaryActionText !== ""
                buttonRadius: Appearance.rounding.small
                materialIcon: rootBox.secondaryActionIcon
                mainText: rootBox.secondaryActionText
                enabled: !rootBox.actionBusy
                colBackground: Appearance.colors.colTertiaryContainer
                colBackgroundHover: Appearance.colors.colTertiaryContainerHover
                colRipple: Appearance.colors.colTertiaryContainerActive
                colText: Appearance.colors.colOnTertiaryContainer
                onClicked: rootBox.secondaryActionClicked()
            }

            StyledText {
                Layout.fillWidth: true
                visible: rootBox.statusText !== ""
                text: rootBox.statusText
                wrapMode: Text.WordWrap
                font.pixelSize: Appearance.font.pixelSize.smaller
                color: rootBox.statusIsError
                    ? Appearance.colors.colError : Appearance.colors.colOnTertiaryContainer
            }
        }
    }
}
