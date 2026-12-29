pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Controls
import QtQuick.Layouts
import qs
import qs.services
import qs.modules.common
import qs.modules.common.functions
import qs.modules.common.widgets
import qs.modules.common.quickToggles.androidStyle.neural

// The session, password editor and filtered list belong to LockSurface. The
// card supplies their new positions and never creates a second auth context.
Item {
    id: root
    objectName: "neuralLock"
    required property Item surface
    readonly property int notificationCount: surface.notifications?.filtered.length ?? 0
    readonly property bool countOnly: Config.options.lock.notifications.privacy === "countOnly"
        && !surface.notifications?.fullyShown.length
    readonly property alias fieldSlot: fieldSlot
    readonly property alias notificationSlot: inbox.contentItem
    readonly property alias layoutButton: layoutButton
    readonly property var auth: surface.context
    readonly property bool live: surface.interactive && !surface.aodActive
    readonly property bool hasWeather: Config.options.lock.showWeather && Weather.data?.wCode != null
        && (Weather.forecastData?.length > 0 || !!Weather.data?.wDesc)
    readonly property bool hasMedia: Config.options.lock.nowPlaying && MprisController.hasRecognizedTrack(MprisController.activePlayer)
    readonly property bool hasInbox: notificationCount > 0
    readonly property bool hasSide: hasWeather || hasInbox
    readonly property bool stacked: card.width < 674
    readonly property bool shortView: height < 365
    readonly property bool spacious: card.width >= 924 && height >= 640
    readonly property int pad: stacked || shortView ? 16 : spacious ? 32 : 24
    readonly property int gap: stacked || shortView ? 10 : spacious ? 18 : 14
    readonly property int outside: width < 480 || height < 420 ? 12 : 28
    readonly property int bodyHeight: stacked
        ? 144 + (hasWeather ? 88 + gap : 0) + (hasMedia ? 86 + gap : 0) + (hasInbox ? (countOnly ? 74 : 154) + gap : 0)
        : spacious ? (hasMedia ? 364 : 328) : hasMedia ? 294 : 260
    readonly property bool splitControls: header.width < 420 && surface.touchKeyboardAvailable && layoutButton.visible
    readonly property int fixedHeight: 2 * (pad + gap) + header.height + authRow.height
        + (splitControls ? keyboards.height + gap : 0)
    readonly property real fit: Math.max(0, Math.min(1, (width - outside * 2) / card.width, (height - outside * 2) / card.height))

    // The same edge clock that drains the Wayland surface drives both directions.
    // Leave the field mounted even at zero opacity: the first AOD wake key counts.
    readonly property real reveal: {
        const t = Math.max(0, Math.min(1, (surface.edgeProgress - 0.24) / 0.76));
        return t * t * (3 - 2 * t) * (1 - surface.aodProgress);
    }

    NeuralCard {
        id: card
        objectName: "lockCard"
        anchors.centerIn: parent
        width: Math.max(356, Math.min(1032, root.width - 2 * root.outside))
        height: root.fixedHeight + body.height
        scale: root.fit * (0.9 + root.reveal * 0.1)
        opacity: root.reveal
        radius: Appearance.rounding.verylarge
        busy: root.auth.unlockInProgress
        outcome: root.auth.showFailure ? NeuralCard.Outcome.Failed : NeuralCard.Outcome.Settled

        NeuralLockHeader {
            id: header
            x: root.pad
            y: root.pad
            width: parent.width - root.pad * 2
            height: root.stacked || root.shortView ? 44 : root.spacious ? 66 : 52
            surface: root.surface
        }

        // Narrow or keyboard-constrained displays scroll only the informational
        // cells. The profile, password, keyboard toggle and submit stay in reach.
        Flickable {
            id: body
            objectName: "lockCells"
            x: root.pad
            y: header.y + header.height + root.gap
            width: header.width
            height: root.height < root.fixedHeight + 2 * root.outside + 96 ? 0
                : Math.min(root.bodyHeight, root.height - root.fixedHeight - 2 * root.outside)
            visible: height > 0
            contentWidth: width
            contentHeight: root.bodyHeight
            clip: contentHeight > height
            interactive: clip && root.live
            boundsBehavior: Flickable.StopAtBounds
            flickableDirection: Flickable.VerticalFlick
            readonly property int leadWidth: root.stacked || !root.hasSide ? width : Math.round((width - root.gap) * 0.55)
            readonly property int sideX: root.stacked ? 0 : leadWidth + root.gap

            NeuralLockClock {
                id: clock
                objectName: "lockClock"
                showBattery: !root.surface.islandHidden("battery")
                width: body.leadWidth
                height: root.stacked ? 144 : body.contentHeight - (root.hasMedia ? media.height + root.gap : 0)
            }

            Loader {
                id: media
                active: root.hasMedia
                y: clock.height + root.gap
                width: body.leadWidth
                height: root.stacked ? 86 : root.spacious ? 126 : 100
                sourceComponent: NeuralLockMedia {
                    canControl: root.live
                }
            }

            Loader {
                id: sky
                active: root.hasWeather
                x: body.sideX
                y: !root.stacked ? 0 : root.hasMedia ? media.y + media.height + root.gap : clock.height + root.gap
                width: Math.max(0, body.width - x)
                height: root.stacked ? 88 : !root.hasInbox ? body.contentHeight
                    : root.countOnly ? body.contentHeight - 72 - root.gap
                    : Math.max(root.spacious ? 120 : 94, body.contentHeight - root.gap
                        - Math.max(110, (root.surface.notifications?.height ?? 0) + 58))
                sourceComponent: NeuralLockWeather {}
            }

            NeuralLockTile {
                id: notices
                light: Appearance.colors.colSecondary
                visible: root.hasInbox
                x: body.sideX
                y: sky.y + (root.hasWeather ? sky.height + root.gap : 0)
                width: Math.max(0, body.width - x)
                height: Math.max(0, body.contentHeight - y)

                RowLayout {
                    id: heading
                    visible: !root.countOnly
                    x: root.spacious ? 20 : 16
                    y: root.spacious ? 15 : 9
                    width: parent.width - 2 * x
                    height: 24
                    spacing: 7
                    MaterialSymbol {
                        iconSize: root.spacious ? 22 : 18
                        text: "notifications"
                        fill: 1
                        rotation: notices.lifted ? -14 : 0
                        color: Appearance.colors.colPrimary
                        Behavior on rotation {
                            enabled: !Appearance.reducedMotion
                            animation: Appearance.animation.elementMoveFast.numberAnimation.createObject(this)
                        }
                    }
                    TileLabel {
                        Layout.fillWidth: true
                        text: Translation.tr("Notifications")
                        font.pixelSize: root.spacious ? Appearance.font.pixelSize.normal : Appearance.font.pixelSize.smallie
                        color: Appearance.colors.colOnSurface
                        weight: 700
                    }
                    TileLabel {
                        text: root.notificationCount
                        color: Appearance.colors.colPrimary
                        weight: 810
                    }
                }
                // The same read-only list as the classic layout, including
                // exception rules and the limit. Scrolling never marks it read.
                Flickable {
                    id: inbox
                    objectName: "lockInbox"
                    x: root.spacious ? 14 : 10
                    y: root.countOnly ? 6 : heading.y + heading.height + 4
                    width: Math.max(1, parent.width - x * 2)
                    height: Math.max(1, parent.height - y - 8)
                    clip: true
                    contentWidth: width
                    contentHeight: Math.max(height, root.surface.notifications?.height ?? 0)
                    interactive: root.live && contentHeight > height
                    boundsBehavior: Flickable.StopAtBounds
                    flickableDirection: Flickable.VerticalFlick
                    ScrollBar.vertical: StyledScrollBar {
                        barWidth: 3
                        topPadding: 2
                        bottomPadding: 2
                    }
                }
            }
        }

        RowLayout {
            id: keyboards
            x: root.pad
            y: body.y + body.height + root.gap
            width: root.splitControls ? header.width : implicitWidth
            height: root.splitControls ? 44 : authRow.height
            spacing: root.stacked ? 6 : 10

            NeuralLockAction {
                id: layoutButton
                objectName: "keyboardLayout"
                horizontalPadding: root.stacked ? 15 : root.spacious ? 24 : 20
                visible: HyprlandXkb.layoutCodes.length > 1 && !root.surface.islandHidden("keyboardLayout")
                Layout.fillHeight: true
                label: Translation.tr("Keyboard layout")
                Layout.fillWidth: root.splitControls
                materialIcon: root.stacked && !root.splitControls ? "" : "keyboard"
                mainText: (HyprlandXkb.currentLayoutCode || "").toUpperCase()
                onClicked: if (root.live) root.surface.toggleLayoutDialog()
            }
            NeuralLockAction {
                objectName: "toggleKeyboard"
                visible: root.surface.touchKeyboardAvailable
                Layout.fillHeight: true
                materialIcon: root.surface.touchKeyboardShown ? "keyboard_hide" : "keyboard"
                Layout.fillWidth: root.splitControls
                label: Translation.tr("Touch keyboard")
                onClicked: if (root.live) root.surface.touchKeyboardOpen = !root.surface.touchKeyboardOpen
            }
        }

        RowLayout {
            id: authRow
            x: root.pad + (root.splitControls || !keyboards.width ? 0 : keyboards.width + spacing)
            y: keyboards.y + (root.splitControls ? keyboards.height + root.gap : 0)
            width: header.width - (x - root.pad)
            height: root.stacked || root.shortView ? 50 : root.spacious ? 68 : 58
            spacing: keyboards.spacing

            NeuralInset {
                id: well
                Layout.fillWidth: true
                Layout.minimumWidth: 0
                Layout.fillHeight: true
                radius: Math.min(height / 2, Appearance.rounding.large)
                fill: ColorUtils.mix(Appearance.m3colors.m3surfaceContainerLow, light, root.auth.showFailure ? 0.86 : 0.95)
                ink: Appearance.colors.colOnSurface
                light: root.auth.showFailure ? Appearance.colors.colError : Appearance.colors.colPrimary
                highlighted: root.auth.currentText.length > 0 || root.auth.showFailure
                Item {
                    id: fieldSlot
                    anchors.fill: parent
                    anchors.leftMargin: 6
                    anchors.rightMargin: caps.visible ? caps.width + 12 : 6
                }
                NeuralPill {
                    id: caps
                    objectName: "capsLock"
                    visible: GlobalStates.capsLockActive
                    anchors.right: parent.right
                    anchors.rightMargin: 9
                    anchors.verticalCenter: parent.verticalCenter
                    icon: "keyboard_capslock"
                    label: well.width >= 358 ? Translation.tr("Caps Lock") : ""
                    accented: true
                    Accessible.name: Translation.tr("Caps Lock")
                }
            }

            NeuralLockAction {
                objectName: "submitLock"
                Layout.fillHeight: true
                Layout.preferredWidth: root.stacked ? authRow.height : root.spacious ? 116 : 94
                label: header.actionName
                materialIcon: root.surface.submitIcon
                iconMotion: NeuralButton.IconMotion.Lean
                tone: NeuralButton.Tone.Primary
                emphasized: true
                busy: root.auth.unlockInProgress
                onClicked: if (root.live && !busy) root.auth.tryUnlock(root.surface.ctrlHeld)
            }
        }
    }
}
