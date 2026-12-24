pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Layouts
import Quickshell
import Quickshell.Widgets
import qs.services
import qs.services.maintenance
import qs.modules.common
import qs.modules.common.functions
import qs.modules.common.widgets

Item {
    id: root

    required property string forkLabel
    required property bool onP3drovfx
    required property string repoUrl
    property real sideSpace: 22
    signal updateRequested()
    signal updateFeedbackFinished()
    signal featuresRequested()

    readonly property bool compact: width < 720
    readonly property int inset: compact ? 20 : 30
    readonly property int badgeSize: Math.round(compact ? Math.min(112, width * 0.22) : Math.min(194, width * 0.20))
    readonly property int textWidth: Math.max(1, mark.x - inset - 16)
    readonly property bool pressed: checkArea.down || update.down || check.down || github.down || features.down
    readonly property color base: Appearance.m3colors.darkmode
        ? ColorUtils.mix(Appearance.m3colors.m3surfaceContainerLowest, Appearance.m3colors.m3shadow, 0.42)
        : Appearance.m3colors.m3surfaceContainerLowest
    implicitHeight: actions.y + actions.implicitHeight + inset

    // Keep the phase moving through the fade. The stationary corner washes
    // stay in place, so there is no jump or reverse spin when a check ends.
    readonly property bool motionEnabled: artwork.visible && !Appearance.reducedMotion
    property real checkPhase: 0
    property real checkStrength: motionEnabled && ShellUpdates.checking ? 1 : 0
    Behavior on checkStrength {
        enabled: root.motionEnabled
        NumberAnimation {
            duration: ShellUpdates.checking ? Appearance.animation.elementMoveFast.duration : Appearance.animation.elementMoveEnter.duration
            easing.type: Easing.InOutQuad
        }
    }
    NumberAnimation on checkPhase {
        from: 0
        to: 1
        duration: Math.max(1, 6 * Appearance.animation.elementMoveEnter.duration)
        loops: Animation.Infinite
        running: root.motionEnabled && root.checkStrength > 0
    }

    // The installer runs in a detached terminal. Only its launch has a
    // visible lifetime here. Never delay the terminal or imply progress.
    property real launchPhase: 0
    readonly property bool launching: launchSweep.running
    NumberAnimation {
        id: launchSweep
        target: root
        property: "launchPhase"
        from: 0
        to: 1
        duration: Appearance.animation.elementMoveEnter.duration
        easing.type: Easing.InOutSine
        onFinished: root.updateFeedbackFinished()
    }

    HoverHandler { id: hover }

    Rectangle {
        anchors.fill: parent
        visible: !artwork.visible
        radius: artwork.radius
        color: root.base
    }

    NeuralSurface {
        id: artwork
        phase: root.launching ? root.launchPhase : root.checkPhase
        strength: root.launching ? Math.sin(Math.PI * root.launchPhase) : root.checkStrength
        sideFade: root.sideSpace
        radius: Appearance.rounding.verylarge
        surface: root.base
        accent: Appearance.m3colors.darkmode
            ? ColorUtils.mix(Appearance.m3colors.m3inversePrimary, Appearance.colors.colPrimary, 0.78)
            : Appearance.colors.colPrimary
        ink: Appearance.m3colors.darkmode ? Appearance.colors.colPrimary : Appearance.colors.colOnPrimary
        pointer: Appearance.reducedMotion || !hover.hovered
            ? Qt.vector2d(mark.x + mark.width / 2, mark.y + mark.height / 2)
            : Qt.vector2d(hover.point.position.x, hover.point.position.y)
        heat: root.pressed ? 1.5 : hover.hovered || checkArea.visualFocus ? 0.82 : 0
    }

    // The background is a shortcut to check, never to start an install.
    RippleButton {
        id: checkArea
        anchors.fill: parent
        // A second click on a disabled action would otherwise hit this layer.
        enabled: !ShellUpdates.checking && !root.launching
        Accessible.name: Translation.tr("Check now")
        interactionScale: 1
        animationsEnabled: !Appearance.reducedMotion
        buttonRadius: artwork.radius
        colBackground: "transparent"
        // With shaders, the hover tint fades out with the blurred silhouette.
        colBackgroundHover: artwork.visible ? "transparent" : ColorUtils.applyAlpha(Appearance.colors.colPrimary, 0.035)
        colBackgroundActive: artwork.visible ? "transparent" : ColorUtils.applyAlpha(Appearance.colors.colPrimary, 0.07)
        colRipple: ColorUtils.applyAlpha(Appearance.colors.colPrimary, 0.15)
        onClicked: ShellUpdates.refresh()
    }

    Item {
        id: mark
        width: root.badgeSize
        height: width
        x: root.width - width - root.inset - (root.compact ? 0 : 10)
        y: root.compact ? root.inset : Math.round((root.height - height) / 2)

        MaterialShape {
            visible: !root.onP3drovfx
            anchors.fill: parent
            color: Appearance.colors.colPrimary
            shape: visible && !Appearance.reducedMotion && hover.hovered ? MaterialShape.Cookie12Sided : MaterialShape.Cookie9Sided
        }

        Item {
            anchors.centerIn: parent
            width: Math.round(mark.width * (root.onP3drovfx ? 0.85 : 0.72))
            height: width

            Image {
                anchors.fill: parent
                visible: root.onP3drovfx
                source: visible ? "file://" + Quickshell.shellPath("assets/icons/ii-p3drovfx.png") : ""
                sourceSize: Qt.size(384, 384)
                fillMode: Image.PreserveAspectFit
                mipmap: true
            }
            IconImage {
                anchors.fill: parent
                visible: ShellUpdates.activeFork === "end4"
                source: visible ? Quickshell.iconPath("illogical-impulse") : ""
            }
            CustomIcon {
                anchors.fill: parent
                visible: ShellUpdates.activeFork === "vynx" || ShellUpdates.activeFork === "upstream"
                source: "ii-vynx"
            }
            MaterialSymbol {
                anchors.centerIn: parent
                visible: !root.onP3drovfx && !["end4", "vynx", "upstream"].includes(ShellUpdates.activeFork)
                iconSize: Math.round(parent.width * 0.8)
                text: "hub"
                color: Appearance.colors.colOnPrimary
            }
        }
    }

    component InfoPill: Rectangle {
        id: pill
        required property string icon
        required property string label
        required property color foreground
        property string tip: ""
        implicitWidth: caption.implicitWidth + glyph.width + 26
        implicitHeight: 28
        radius: Appearance.rounding.full

        MaterialSymbol {
            id: glyph
            x: 10
            anchors.verticalCenter: parent.verticalCenter
            text: pill.icon
            iconSize: 16
            color: pill.foreground
        }
        StyledText {
            id: caption
            x: glyph.x + glyph.width + 5
            width: Math.max(0, pill.width - x - 11)
            anchors.verticalCenter: parent.verticalCenter
            text: pill.label
            textFormat: Text.PlainText
            font.pixelSize: Appearance.font.pixelSize.smallie
            font.variableAxes: Object.assign({}, Appearance.font.variableAxes.main, { wght: 550 })
            color: pill.foreground
            elide: Text.ElideRight
            Accessible.name: pill.tip || pill.label
        }
        HoverHandler { id: pillHover }
        StyledToolTip {
            text: pill.tip || pill.label
            extraVisibleCondition: pillHover.hovered && (pill.tip !== "" || caption.truncated)
        }
    }

    StyledText {
        id: title
        x: root.inset
        y: root.inset - 5
        width: Math.min(implicitWidth, root.textWidth)
        text: root.forkLabel
        textFormat: Text.PlainText
        font.family: Appearance.font.family.title
        font.pixelSize: Appearance.font.pixelSize.huge + (root.compact ? 10 : 22)
        font.variableAxes: Object.assign({}, Appearance.font.variableAxes.titleRounded, { wght: 880, wdth: 118 })
        color: Appearance.colors.colOnSurface
        elide: Text.ElideRight
        HoverHandler { id: titleHover }
        StyledToolTip { text: title.text; extraVisibleCondition: title.truncated && titleHover.hovered }
    }

    InfoPill {
        id: branch
        readonly property bool belowTitle: visible && title.width + 12 + width > root.textWidth
        visible: label !== ""
        width: Math.min(implicitWidth, root.textWidth)
        x: belowTitle ? root.inset : title.x + title.width + 12
        y: belowTitle ? title.y + title.height + 6 : title.y + Math.round((title.height - height) / 2)
        icon: "call_split"
        label: ShellUpdates.activeBranch
        color: ColorUtils.applyAlpha(Appearance.colors.colPrimary, 0.16)
        foreground: Appearance.colors.colPrimary
    }

    Flow {
        id: status
        x: root.inset
        y: (branch.belowTitle ? branch.y + branch.height : title.y + title.height) + 10
        width: root.textWidth
        spacing: 10

        Row {
            spacing: 6
            height: 28

            MaterialLoadingIndicator {
                anchors.verticalCenter: parent.verticalCenter
                visible: ShellUpdates.checking
                loading: visible && !Appearance.reducedMotion
                implicitSize: 18
            }
            MaterialSymbol {
                anchors.verticalCenter: parent.verticalCenter
                visible: !ShellUpdates.checking
                text: ShellUpdates.hasUpdate ? "deployed_code_update" : ShellUpdates.remoteCommit !== "" ? "check_circle" : ShellUpdates.probed ? "cloud_off" : "help"
                fill: 1
                iconSize: 20
                color: Appearance.colors.colPrimary
            }
            StyledText {
                height: 28
                text: {
                    if (ShellUpdates.checking)
                        return Translation.tr("Checking…");
                    if (ShellUpdates.remoteCommit === "")
                        return ShellUpdates.probed ? Translation.tr("Remote unreachable") : Translation.tr("Not checked yet");
                    if (!ShellUpdates.hasUpdate)
                        return Translation.tr("Up to date");
                    return ShellUpdates.commitsBehind > 0 ? Translation.tr("%1 commits behind").arg(ShellUpdates.commitsBehind) : Translation.tr("Update available");
                }
                font.weight: Font.DemiBold
                color: Appearance.colors.colOnSurface
            }
        }
        InfoPill {
            visible: ShellUpdates.lastCheck > 0
            width: Math.min(implicitWidth, status.width)
            icon: "history"
            readonly property date checked: new Date(ShellUpdates.lastCheck)
            readonly property var locale: Qt.locale(Translation.languageCode)
            readonly property string time: checked.toLocaleTimeString(locale, Config.options.time.format)
            label: checked.toLocaleDateString(locale, "d MMM") + " · " + time
            tip: Translation.tr("Last checked %1").arg(checked.toLocaleDateString(locale, Config.options.time.dateWithYearFormat) + " · " + time)
            color: ColorUtils.applyAlpha(Appearance.colors.colOnSurface, 0.08)
            foreground: Appearance.colors.colOnSurfaceVariant
        }
    }

    component HeroAction: RippleButtonWithIcon {
        id: action
        property real phase: 0
        property real strength: 0
        // Two normalized points along the silhouette, one per lit arc.
        required property vector4d lights
        property color edgeColor: Appearance.colors.colPrimary
        Layout.preferredHeight: 50
        Layout.fillWidth: true
        horizontalPadding: 19
        mainTextVariableAxes: Object.assign({}, Appearance.font.variableAxes.main, { wght: 630 })
        centerContent: true
        Accessible.name: mainText
        animationsEnabled: !Appearance.reducedMotion
        buttonRadius: Math.min(height / 2, Appearance.rounding.large)
        buttonRadiusPressed: Appearance.rounding.small
        colBackground: Appearance.colors.colSecondaryContainer
        colBackgroundHover: Appearance.colors.colSecondaryContainerHover
        colBackgroundActive: ColorUtils.mix(colBackground, colText, 0.84)
        colText: Appearance.colors.colOnSecondaryContainer
        colRipple: ColorUtils.applyAlpha(colText, 0.16)

        // Leave RippleButton's ripple above the shader and use its solid
        // fill on renderers without shader support.
        readonly property color fillColor: down ? colBackgroundActive : hovered || visualFocus ? colBackgroundHover : colBackground
        buttonColor: finish.visible ? "transparent" : fillColor

        HoverHandler {
            id: tracking
            enabled: action.animationsEnabled
        }
        property point lightPosition: tracking.hovered ? tracking.point.position : Qt.point(width / 2, height / 2)
        Behavior on lightPosition {
            enabled: action.animationsEnabled
            PropertyAnimation {
                duration: Appearance.animation.elementMoveSnap.duration
                easing.type: Easing.OutCubic
            }
        }
        // Trigger on press so even actions that close Settings get feedback.
        onDownChanged: if (down && animationsEnabled) flashAnimation.restart()
        NumberAnimation {
            id: flashAnimation
            target: finish
            property: "flash"
            from: 1
            to: 0
            duration: Appearance.animation.elementMoveEnter.duration
            easing.type: Easing.OutQuad
        }
        NeuralSurface {
            id: finish
            phase: action.phase
            strength: action.strength
            z: -2
            isButton: 1
            lights: action.lights
            pointer: Qt.vector2d(action.lightPosition.x, action.lightPosition.y)
            radius: action.buttonEffectiveRadius
            heat: action.down ? 1 : action.hovered || action.visualFocus ? 0.65 : 0
            surface: action.fillColor
            accent: action.edgeColor
            ink: action.colText
            Behavior on surface {
                enabled: !Appearance.reducedMotion
                animation: Appearance.animation.elementMoveFast.colorAnimation.createObject(this)
            }
        }
    }

    GridLayout {
        id: actions
        enabled: !root.launching
        x: root.inset
        y: Math.max(status.y + status.height + 22, root.compact ? mark.y + mark.height + 12 : 0)
        readonly property real available: root.compact ? root.width - 2 * root.inset : root.textWidth
        readonly property int count: root.repoUrl !== "" ? 4 : 3
        readonly property real rowWidth: update.implicitWidth + check.implicitWidth + features.implicitWidth
            + (root.repoUrl !== "" ? github.implicitWidth : 0) + (count - 1) * columnSpacing
        readonly property real pairedWidth: count === 4
            ? Math.max(update.implicitWidth, github.implicitWidth) + Math.max(check.implicitWidth, features.implicitWidth) + columnSpacing
            : Math.max(check.implicitWidth + features.implicitWidth + columnSpacing, update.implicitWidth)
        columns: rowWidth <= available ? count : pairedWidth <= available ? 2 : 1
        columnSpacing: 8
        rowSpacing: 8
        width: Math.min(available, implicitWidth)

        HeroAction {
            id: update
            opacity: 1
            phase: root.launchPhase
            strength: root.launching ? Math.sin(Math.PI * phase) : 0
            lights: Qt.vector4d(0.07, 0.14, 0.86, 0.94)
            Layout.columnSpan: actions.columns === 2 && actions.count === 3 ? 2 : 1
            horizontalPadding: 15
            implicitWidth: Math.max(192, updateLabel.implicitWidth + 2 * horizontalPadding)
            colBackground: Appearance.m3colors.darkmode
                ? ColorUtils.colorWithLightness(Appearance.m3colors.m3inverseSurface, 0.98)
                : Appearance.m3colors.m3inverseSurface
            colBackgroundHover: ColorUtils.mix(colBackground, colText, 0.90)
            colBackgroundActive: ColorUtils.mix(colBackground, colText, 0.80)
            colText: Appearance.m3colors.m3inversePrimary
            contentItem: StyledText {
                id: updateLabel
                horizontalAlignment: Text.AlignHCenter
                text: update.mainText
                font.pixelSize: Appearance.font.pixelSize.larger
                font.variableAxes: Object.assign({}, Appearance.font.variableAxes.titleRounded, { wght: 810, wdth: 145 })
                color: update.colText
            }
            mainText: ShellUpdates.hasUpdate ? Translation.tr("Update now") : Translation.tr("Update")
            onClicked: {
                if (root.motionEnabled)
                    launchSweep.start()
                root.updateRequested()
                if (!root.launching)
                    root.updateFeedbackFinished()
            }
            StyledToolTip {
                font.pixelSize: Appearance.font.pixelSize.smaller - 1
                maxTextWidth: 240
                text: Translation.tr("Confirm the update in the terminal.")
            }
        }
        HeroAction {
            id: check
            phase: root.checkPhase
            strength: root.checkStrength
            opacity: enabled ? 1 : 0.84
            lights: Qt.vector4d(0.06, 0.20, 0.35, 1.00)
            materialIcon: "refresh"
            mainText: Translation.tr("Check now")
            enabled: !ShellUpdates.checking
            onClicked: ShellUpdates.refresh()
        }
        HeroAction {
            id: github
            lights: Qt.vector4d(0.56, 0.02, 0.93, 0.19)
            visible: root.repoUrl !== ""
            materialIcon: "open_in_new"
            readonly property bool compare: ShellUpdates.hasUpdate && ShellUpdates.compareUrl !== ""
            mainText: compare ? Translation.tr("Compare on GitHub") : Translation.tr("GitHub")
            onClicked: Qt.openUrlExternally(compare ? ShellUpdates.compareUrl : root.repoUrl)
        }
        HeroAction {
            id: features
            lights: Qt.vector4d(0.94, 0.80, 0.98, 0.57)
            readonly property bool coreMissing: FeatureDeps.requiredMissing.length > 0
            edgeColor: coreMissing ? Appearance.colors.colOnErrorContainer : Appearance.colors.colPrimary
            colBackground: coreMissing ? Appearance.colors.colErrorContainer : Appearance.colors.colSecondaryContainer
            colBackgroundHover: coreMissing ? Appearance.colors.colErrorContainerHover : Appearance.colors.colSecondaryContainerHover
            colBackgroundActive: coreMissing ? Appearance.colors.colErrorContainerActive : ColorUtils.mix(colBackground, colText, 0.84)
            colText: coreMissing ? Appearance.colors.colOnErrorContainer : Appearance.colors.colOnSecondaryContainer
            materialIcon: coreMissing ? "warning" : "extension"
            mainText: Translation.tr("Optional features")
            onClicked: root.featuresRequested()
            StyledToolTip {
                text: features.coreMissing ? Translation.tr("Core packages are missing") : Translation.tr("Packages some features need on top of the base install")
            }
        }
    }
}
