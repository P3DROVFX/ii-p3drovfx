pragma ComponentBehavior: Bound

import Qt5Compat.GraphicalEffects
import QtQuick
import QtQuick.Layouts
import Quickshell
import Quickshell.Widgets

import qs
import qs.services
import qs.modules.common
import qs.modules.common.functions
import qs.modules.common.models
import qs.modules.common.widgets

/**
 * The top result in the expressive results style: a hero card, not a row.
 *
 * Same contract as `SearchBestMatch` (activate, clicked, runSecondary, the
 * shared action list), different voice: the name is set big in condensed heavy
 * type, the primary action is a filled pill on the trailing edge, the result's
 * own actions are tinted chips on the card's content colour, and a scalloped
 * ornament ~1.9× the card's height sits clipped past the right edge. Selection
 * fills the card with primary container and morphs the ornament.
 */
RippleButton {
    id: root

    property var entry
    property string query
    property int listIndex: 0
    property int listCurrentIndex: -1
    property int secondaryLimit: 4
    // Room under the card before the next group; the hero has no caption of
    // its own to carry the gap.
    property real bottomGap: Appearance.sizes.elevationMargin * 1.4

    signal resultExecuted(string feedbackText)
    signal aliasRequested

    readonly property bool isSelected: root.listIndex === root.listCurrentIndex
    readonly property string itemName: entry?.name ?? ""
    readonly property string itemComment: entry?.comment ?? ""
    readonly property string itemType: entry?.type ?? ""
    readonly property string verb: entry?.verb ?? Translation.tr("Open")
    readonly property var iconType: entry?.iconType

    readonly property var actionItems: SearchResultActions.build(root.entry, {
        onDone: () => {
            if (root.actionMode) {
                root.actionMode = false;
                root.actionModeClosed();
            }
        },
        onExecuted: feedbackText => root.resultExecuted(feedbackText),
        onCaptureAlias: root.actionMode ? () => {
            root.actionMode = false;
            root.aliasRequested();
        } : null
    })
    readonly property var secondaryActions: root.actionItems.slice(1, 1 + Math.max(0, root.secondaryLimit))
    readonly property int hiddenActionCount: Math.max(0, root.actionItems.length - 1 - root.secondaryActions.length)

    readonly property bool animationsDisabled: Config.options.overview.animationStyle === "none"
    readonly property int cardPadding: 20
    /**
     * The card's height, settled the frame the hero is built.
     *
     * Deriving it from the layouts (`RowLayout.implicitHeight`, a wrapping
     * `Flow`) let it grow a frame later, once they polished and the chips
     * wrapped to a second line: the hero opened at one height and jumped to
     * another. Only text implicit heights and constants go in here — those are
     * right immediately — and the chips keep to one line of fixed height.
     */
    readonly property real chipHeight: 32
    readonly property real chipGap: 14
    readonly property bool hasChips: root.secondaryActions.length > 0 || root.hiddenActionCount > 0
    readonly property real textBlockHeight: overline.implicitHeight + 2 + nameText.implicitHeight
        + (root.itemComment.length > 0 ? 2 + commentText.implicitHeight : 0)
    readonly property real topBlockHeight: Math.max(72, root.textBlockHeight)
    readonly property real cardHeight: root.cardPadding * 2 + root.topBlockHeight
        + (root.hasChips ? root.chipGap + root.chipHeight : 0)

    // One hue family for the whole card: its content colour tints the chips.
    readonly property color colCard: root.isSelected ? Appearance.colors.colPrimaryContainer : Appearance.colors.colSurfaceContainerHigh
    readonly property color colContent: root.isSelected ? Appearance.colors.colOnPrimaryContainer : Appearance.m3colors.m3onSurface

    function activate(): bool {
        root.clicked();
        return true;
    }

    function runPrimary() {
        const primary = root.actionItems[0];
        if (primary && typeof primary.execute === "function")
            primary.execute();
    }

    function runSecondary(index: int) {
        const action = root.secondaryActions[index];
        if (action && typeof action.execute === "function")
            action.execute();
    }

    /**
     * Ctrl+K on the hero: the chip line becomes the action panel.
     *
     * It lists every action (not just the `secondaryLimit` shown at rest),
     * index 0 being the primary pill; ←/→ move, Enter runs, Esc/Ctrl+K/↑/↓
     * close. The line scrolls instead of wrapping, so the card keeps its height.
     */
    property bool actionMode: false
    property int actionIndex: 0
    readonly property var chipActions: root.actionMode ? root.actionItems.slice(1) : root.secondaryActions
    readonly property bool primaryHighlighted: !root.actionMode || root.actionIndex === 0

    function resetTransientState(): void {
        root.actionMode = false;
        root.actionIndex = 0;
    }

    function runAction(index: int) {
        const action = root.actionItems[index];
        if (action && typeof action.execute === "function")
            action.execute();
    }

    onActionModeChanged: root.actionIndex = 0
    onIsSelectedChanged: {
        if (!root.isSelected)
            root.actionMode = false;
    }
    onEntryChanged: root.resetTransientState()
    onActionIndexChanged: chipsBar.revealSelected()

    Keys.onPressed: event => {
        if (!root.actionMode)
            return;
        if (event.key === Qt.Key_Left) {
            root.actionIndex = Math.max(0, root.actionIndex - 1);
        } else if (event.key === Qt.Key_Right) {
            root.actionIndex = Math.min(root.actionItems.length - 1, root.actionIndex + 1);
        } else if (event.key === Qt.Key_Return || event.key === Qt.Key_Enter) {
            root.runAction(root.actionIndex);
        } else if (event.key === Qt.Key_Escape || event.key === Qt.Key_Up || event.key === Qt.Key_Down
                || (event.key === Qt.Key_K && (event.modifiers & Qt.ControlModifier))) {
            root.actionMode = false;
            root.actionModeClosed();
        } else {
            return;
        }
        event.accepted = true;
    }

    // The host hands focus back to the search field.
    signal actionModeClosed

    implicitHeight: root.cardHeight + root.bottomGap
    buttonRadius: Appearance.rounding.verylarge
    colBackground: "transparent"
    colBackgroundHover: "transparent"
    colRipple: "transparent"

    PointingHandInteraction {}
    onClicked: root.runPrimary()

    background: ClippingRectangle {
        id: card
        width: root.width
        height: root.cardHeight
        radius: Appearance.rounding.verylarge
        color: root.hovered && !root.isSelected ? Appearance.colors.colSurfaceContainerHighestHover : root.colCard

        Behavior on color {
            enabled: !root.animationsDisabled
            ColorAnimation {
                duration: Appearance.animation.elementMoveFast.duration
                easing.type: Appearance.animation.elementMoveFast.type
                easing.bezierCurve: Appearance.animation.elementMoveFast.bezierCurve
            }
        }

        // Ornament: big, clipped, quiet. It morphs with the selection
        // instead of moving.
        MaterialShape {
            readonly property real size: card.height * 1.9
            width: size
            height: size
            x: card.width - size * 0.42
            y: (card.height - size) / 2
            shape: root.isSelected ? MaterialShape.Shape.Cookie12Sided : MaterialShape.Shape.SoftBurst
            color: root.colContent
            opacity: root.isSelected ? 0.09 : 0.05
        }
    }

    RowLayout {
        id: content
        x: root.cardPadding
        y: root.cardPadding
        width: root.width - root.cardPadding * 2
        height: root.topBlockHeight
        spacing: 18

        // Apps carry their own silhouette; symbols and images get a rounded
        // square — the active shape — in primary.
        Item {
            Layout.preferredWidth: 72
            Layout.preferredHeight: 72
            Layout.alignment: Qt.AlignTop

            IconImage {
                anchors.centerIn: parent
                visible: root.iconType === LauncherSearchResult.IconType.System
                source: visible ? Quickshell.iconPath(root.entry?.iconName ?? "", "image-missing") : ""
                implicitSize: 64
                smooth: true
                asynchronous: true
            }

            Rectangle {
                anchors.fill: parent
                visible: root.iconType !== LauncherSearchResult.IconType.System
                radius: Appearance.rounding.large
                color: root.isSelected ? Appearance.colors.colPrimary : Appearance.colors.colSurfaceContainerHighest

                MaterialSymbol {
                    anchors.centerIn: parent
                    visible: root.iconType !== LauncherSearchResult.IconType.Text
                        && !(root.iconType === LauncherSearchResult.IconType.Image && heroImage.status === Image.Ready)
                    text: root.iconType === LauncherSearchResult.IconType.Material
                        ? (root.entry?.iconName ?? "")
                        : (root.entry?.fallbackIconName || "search")
                    iconSize: 38
                    fill: 1
                    color: root.isSelected ? Appearance.colors.colOnPrimary : Appearance.colors.colOnSurfaceVariant
                }

                StyledText {
                    anchors.centerIn: parent
                    visible: root.iconType === LauncherSearchResult.IconType.Text
                    text: visible ? (root.entry?.iconName ?? "") : ""
                    font.pixelSize: 34
                    color: root.isSelected ? Appearance.colors.colOnPrimary : Appearance.colors.colOnSurface
                }

                ClippingRectangle {
                    id: heroImageFrame
                    readonly property string iconSource: String(root.entry?.iconName ?? "")
                    readonly property bool isShellLogoImage: root.iconType === LauncherSearchResult.IconType.Image
                        && (String(root.entry?.id ?? "").startsWith("shell:")
                            || String(root.entry?.key ?? "").startsWith("shell:")
                            || iconSource.includes("/generated/apps/ii-")
                            || iconSource.includes("/assets/icons/ii-"))
                    readonly property bool isShellMonoLogo: isShellLogoImage
                        && (iconSource.includes("-mono.") || iconSource.includes("-symbolic."))
                    anchors.fill: parent
                    anchors.margins: heroImageFrame.isShellLogoImage ? 14 : 0
                    visible: root.iconType === LauncherSearchResult.IconType.Image && heroImage.status === Image.Ready
                    radius: heroImageFrame.isShellLogoImage ? 0 : parent.radius
                    color: "transparent"

                    StyledImage {
                        id: heroImage
                        anchors.fill: parent
                        sourceSize.width: 144
                        sourceSize.height: 144
                        source: root.iconType === LauncherSearchResult.IconType.Image ? heroImageFrame.iconSource : ""
                        fillMode: heroImageFrame.isShellLogoImage ? Image.PreserveAspectFit : Image.PreserveAspectCrop
                        asynchronous: true
                        cache: !heroImageFrame.isShellLogoImage
                        layer.enabled: heroImageFrame.isShellMonoLogo && root.isSelected
                        layer.effect: ColorOverlay {
                            color: Appearance.colors.colOnPrimary
                        }
                    }
                }
            }
        }

        ColumnLayout {
            Layout.fillWidth: true
            Layout.alignment: Qt.AlignVCenter
            spacing: 2

            // Overline: small, bold, spaced — paired with a tonal category pill.
            RowLayout {
                id: overline
                Layout.fillWidth: true
                spacing: 8

                StyledText {
                    text: Translation.tr("Top result").toUpperCase()
                    color: root.isSelected ? root.colContent : Appearance.colors.colPrimary
                    font.pixelSize: Appearance.font.pixelSize.smallest
                    font.weight: Font.Bold
                    font.letterSpacing: 1.2
                }

                Rectangle {
                    visible: root.itemType.length > 0
                    Layout.alignment: Qt.AlignVCenter
                    radius: Appearance.rounding.full
                    color: ColorUtils.transparentize(root.isSelected ? root.colContent : Appearance.colors.colPrimary, 0.86)
                    implicitWidth: heroTypePillText.implicitWidth + 12
                    implicitHeight: heroTypePillText.implicitHeight + 4

                    StyledText {
                        id: heroTypePillText
                        anchors.centerIn: parent
                        text: root.itemType.toUpperCase()
                        color: root.isSelected ? root.colContent : Appearance.colors.colPrimary
                        font.pixelSize: Appearance.font.pixelSize.smallest
                        font.weight: Font.Bold
                        font.letterSpacing: 0.8
                    }
                }

                Item { Layout.fillWidth: true }
            }

            StyledText {
                id: nameText
                Layout.fillWidth: true
                text: root.itemName
                color: root.colContent
                font.family: Appearance.font.family.main
                font.pixelSize: 30
                font.variableAxes: ({ "wght": 760, "wdth": 62, "ROND": 100 })
                elide: Text.ElideRight
                maximumLineCount: 1
            }

            StyledText {
                id: commentText
                Layout.fillWidth: true
                visible: root.itemComment.length > 0
                text: root.itemComment
                color: root.colContent
                opacity: 0.75
                font.pixelSize: Appearance.font.pixelSize.small
                elide: Text.ElideRight
            }
        }

        // The primary action as a filled pill — the card's one loud control.
        RippleButton {
            id: primaryButton
            Layout.alignment: Qt.AlignVCenter
            implicitHeight: 52
            implicitWidth: primaryRow.implicitWidth + 36
            readonly property bool lit: root.isSelected && root.primaryHighlighted
            // Loses its fill and pill to whichever chip the action mode selects.
            buttonRadius: lit ? Appearance.rounding.full : Appearance.rounding.large
            colBackground: lit ? Appearance.colors.colPrimary
                : root.actionMode ? ColorUtils.applyAlpha(root.colContent, 0.08)
                : Appearance.colors.colSurfaceContainerHighest
            colBackgroundHover: lit ? Appearance.colors.colPrimaryHover
                : root.actionMode ? ColorUtils.applyAlpha(root.colContent, 0.16)
                : Appearance.colors.colSurfaceContainerHighestHover
            colRipple: lit ? Appearance.colors.colPrimaryActive : Appearance.colors.colSurfaceContainerHighestActive

            PointingHandInteraction {}
            onClicked: root.runPrimary()

            RowLayout {
                id: primaryRow
                anchors.centerIn: parent
                spacing: 8

                StyledText {
                    Layout.maximumWidth: 120
                    text: root.verb
                    elide: Text.ElideRight
                    color: primaryButton.lit ? Appearance.colors.colOnPrimary : root.colContent
                    font.pixelSize: Appearance.font.pixelSize.normal
                    font.family: Appearance.font.family.title
                    font.variableAxes: Appearance.font.variableAxes.titleRounded
                }

                MaterialSymbol {
                    text: "keyboard_return"
                    iconSize: Appearance.font.pixelSize.larger
                    color: primaryButton.lit ? Appearance.colors.colOnPrimary : root.colContent
                }
            }
        }
    }

    // One line of the result's own actions under the whole card width.
    Item {
        id: chipsBar
        x: root.cardPadding
        y: root.cardPadding + root.topBlockHeight + root.chipGap
        width: root.width - root.cardPadding * 2
        height: root.chipHeight
        visible: root.hasChips

        readonly property real chipsWidth: {
            let w = 0;
            for (let i = 0; i < chipRepeater.count; i++) {
                const c = chipRepeater.itemAt(i);
                if (c)
                    w += c.width + (i > 0 ? chipRow.spacing : 0);
            }
            return w;
        }
        readonly property int fittingCount: {
            let n = 0;
            for (let i = 0; i < chipRepeater.count; i++) {
                const c = chipRepeater.itemAt(i);
                if (c && c.fits)
                    n++;
            }
            return n;
        }
        // Decided on the full width, so reserving room for the hint can never
        // feed back into whether the hint is needed.
        readonly property bool overflows: !root.actionMode && (root.hiddenActionCount > 0 || chipsWidth > width)
        readonly property int moreCount: root.hiddenActionCount + root.secondaryActions.length - fittingCount

        // Action mode: scroll the line so the selected chip is in view.
        function revealSelected(): void {
            if (!root.actionMode || root.actionIndex < 1) {
                chipScroller.contentX = 0;
                return;
            }
            const c = chipRepeater.itemAt(root.actionIndex - 1);
            if (!c)
                return;
            const maxX = Math.max(0, chipRow.width - chipScroller.width);
            if (c.x + c.width > chipScroller.contentX + chipScroller.width)
                chipScroller.contentX = Math.min(maxX, c.x + c.width - chipScroller.width);
            else if (c.x < chipScroller.contentX)
                chipScroller.contentX = Math.max(0, c.x);
        }

        Flickable {
            id: chipScroller
            width: chipsBar.width - (chipsBar.overflows ? hintReserve.width + 10 : 0)
            height: parent.height
            contentWidth: chipRow.width
            contentHeight: height
            interactive: false
            clip: root.actionMode
            Behavior on contentX {
                enabled: !root.animationsDisabled
                NumberAnimation {
                    duration: Appearance.animation.elementMoveFast.duration
                    easing.type: Appearance.animation.elementMoveFast.type
                    easing.bezierCurve: Appearance.animation.elementMoveFast.bezierCurve
                }
            }

            Row {
                id: chipRow
                height: chipScroller.height
                spacing: 6
                // The full action list arrives with the mode, and the row only
                // places those chips in its next polish: reveal after it.
                onPositioningComplete: chipsBar.revealSelected()

                Repeater {
                    id: chipRepeater
                    model: root.chipActions

                    delegate: RippleButton {
                        id: chip
                        required property var modelData
                        required property int index

                        implicitHeight: root.chipHeight
                        // Chips past the bar's width hide instead of wrapping;
                        // they stay one Ctrl+K away and the hint counts them.
                        readonly property bool fits: root.actionMode || chip.x + chip.width <= chipScroller.width
                        readonly property bool picked: root.actionMode && root.actionIndex === chip.index + 1
                        readonly property color colChipContent: picked ? Appearance.colors.colOnPrimary : root.colContent
                        opacity: fits ? 1 : 0
                        enabled: fits
                        implicitWidth: chipContent.implicitWidth + 22
                        buttonRadius: Appearance.rounding.full
                        // Tinted with the card's content colour (§2.3); the action
                        // mode's pick takes the primary fill the big pill gave up.
                        colBackground: picked ? Appearance.colors.colPrimary : ColorUtils.applyAlpha(root.colContent, 0.08)
                        colBackgroundHover: picked ? Appearance.colors.colPrimaryHover : ColorUtils.applyAlpha(root.colContent, 0.16)
                        colRipple: picked ? Appearance.colors.colPrimaryActive : ColorUtils.applyAlpha(root.colContent, 0.24)

                        PointingHandInteraction {}
                        onClicked: root.runAction(chip.index + 1)
                        onHoveredChanged: {
                            if (hovered && root.actionMode)
                                root.actionIndex = chip.index + 1;
                        }

                        RowLayout {
                            id: chipContent
                            anchors.centerIn: parent
                            spacing: 6

                            Loader {
                                active: chip.modelData?.nativeIcon === true
                                visible: active
                                Layout.preferredWidth: active ? 16 : 0
                                Layout.preferredHeight: active ? 16 : 0
                                sourceComponent: IconImage {
                                    source: Quickshell.iconPath(chip.modelData?.icon ?? "", "image-missing")
                                    implicitSize: 16
                                    smooth: true
                                }
                            }

                            MaterialSymbol {
                                visible: chip.modelData?.nativeIcon !== true && text.length > 0
                                text: chip.modelData?.icon ?? ""
                                iconSize: Appearance.font.pixelSize.normal
                                color: chip.colChipContent
                            }

                            StyledText {
                                Layout.maximumWidth: 140
                                elide: Text.ElideRight
                                text: chip.modelData?.name ?? ""
                                color: chip.colChipContent
                                font.pixelSize: Appearance.font.pixelSize.smaller
                                font.weight: Font.DemiBold
                            }

                            StyledText {
                                visible: !root.actionMode && Config.options.search.appearance.showKeyHints
                                text: "Alt " + String(chip.index + 1)
                                color: chip.colChipContent
                                opacity: 0.55
                                font.pixelSize: Appearance.font.pixelSize.smallest
                                font.weight: Font.Bold
                            }
                        }
                    }
                }
            }
        }

        // Room for the hint at its widest count: the real count depends on
        // which chips fit, so measuring the live text would feed back here.
        TextMetrics {
            id: hintReserve
            font: moreHint.font
            text: `+${root.hiddenActionCount + root.secondaryActions.length}  Ctrl K`
        }

        StyledText {
            id: moreHint
            anchors.right: parent.right
            anchors.verticalCenter: parent.verticalCenter
            visible: chipsBar.overflows && chipsBar.moreCount > 0
            text: `+${chipsBar.moreCount}  Ctrl K`
            color: root.colContent
            opacity: 0.6
            font.pixelSize: Appearance.font.pixelSize.smaller
            font.weight: Font.DemiBold
        }
    }
}
