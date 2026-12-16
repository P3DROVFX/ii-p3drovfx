pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Layouts
import Quickshell
import qs.services
import qs.modules.common
import qs.modules.common.functions
import qs.modules.common.widgets
import ".."

/**
 * First-run welcome popup card and interactive guided tour for File Manager.
 *
 * Mounted lazily via Loader in `apps/filemanager.qml` ONLY while
 * `store.onboardingMode !== ""` (0 RAM retained once dismissed).
 *
 * - `"welcome"`: One-time M3E popup card with two actions: "Guide me" and "Dismiss".
 * - `"tour"`: Non-blocking callout popup modelled after the shell's `EditModeGuide`,
 *   opening Sidebar Edit Mode and walking through Smart Folders, Workspaces,
 *   Automation Rules, Games, GitHub/Repositories, and ii-tools Phone SFTP.
 */
Item {
    id: root

    required property var store
    required property Item sidebarTarget
    required property Item contentTarget

    anchors.fill: parent
    z: 8500

    readonly property bool isWelcome: (root.store?.onboardingMode ?? "") === "welcome"
    readonly property bool isTour: (root.store?.onboardingMode ?? "") === "tour"

    property int step: 0
    property bool entered: false

    readonly property string generatedLogoPath: `${FileUtils.trimFileProtocol(Directories.state)}/user/generated/apps/ii-filemanager.png`
    readonly property string fallbackLogoPath: Quickshell.shellPath("assets/icons/ii-filemanager.svg")

    readonly property var tourSteps: [
        {
            "id": "sidebar",
            "anchor": "sidebar",
            "icon": "tune",
            "title": Translation.tr("Customize your sidebar"),
            "body": Translation.tr("Sidebar Edit Mode is open right now. Drag groups to reorder, hide modes or sections you don't need, pin favorite folders, or create your own custom groups.")
        },
        {
            "id": "smart",
            "anchor": "content",
            "icon": "auto_awesome",
            "title": Translation.tr("Smart Folders"),
            "body": Translation.tr("Dynamic folders powered by live rules. Filter files across your drives by type, size, age, or tags without moving them from their real folders.")
        },
        {
            "id": "workspaces",
            "anchor": "content",
            "icon": "workspaces",
            "title": Translation.tr("Workspaces"),
            "body": Translation.tr("Bring files from different folders together into a single project context with a drag-and-drop Kanban board, linked files, and notes.")
        },
        {
            "id": "rules",
            "anchor": "content",
            "icon": "automation",
            "title": Translation.tr("Automation Rules"),
            "body": Translation.tr("Build visual When → If → Then rules to sort downloads, organize media, or clean up old files automatically on demand or on schedule.")
        },
        {
            "id": "games",
            "anchor": "content",
            "icon": "sports_esports",
            "title": Translation.tr("Games Hub"),
            "body": Translation.tr("Browse and launch your real Steam library, standalone executables, and emulator ROMs directly from File Manager.")
        },
        {
            "id": "repos",
            "anchor": "content",
            "icon": "commit",
            "title": Translation.tr("GitHub & Repositories"),
            "body": Translation.tr("Track local Git repositories and GitHub (via gh CLI): inspect commit graphs, branches, staged changes, pull requests, and your contribution heatmap.")
        },
        {
            "id": "phone-sftp",
            "anchor": "sidebar",
            "icon": "smartphone",
            "title": Translation.tr("Phone SFTP via ii-tools"),
            "body": Translation.tr("Phones connected with ii-tools automatically expose an SFTP mount in File Manager, letting you browse and transfer directories on your phone just like a local drive.")
        }
    ]

    readonly property var currentStep: root.tourSteps[Math.max(0, Math.min(root.step, root.tourSteps.length - 1))]
    readonly property bool onLastStep: root.step >= root.tourSteps.length - 1

    function applyTourStep(index: int): void {
        if (!root.store || !root.isTour)
            return;
        const idx = Math.max(0, Math.min(index, root.tourSteps.length - 1));
        const st = root.tourSteps[idx];
        if (!st)
            return;
        if (st.id === "sidebar") {
            root.store.setSideEdit(true);
            return;
        }
        if (root.store.sideEdit)
            root.store.setSideEdit(false);

        if (st.id === "smart") {
            const list = root.store.smartFolders ?? [];
            const firstId = (list.length > 0 && list[0]?.id) ? String(list[0].id) : "smart:recent-downloads";
            root.store.navigate(firstId);
        } else if (st.id === "workspaces") {
            root.store.navigate("workspaces");
        } else if (st.id === "rules") {
            root.store.navigate("rules");
        } else if (st.id === "games") {
            root.store.navigate("games");
        } else if (st.id === "repos") {
            root.store.repoSel = "";
            root.store.navigate("repos");
        } else if (st.id === "phone-sftp") {
            root.store.navigate("home");
        }
    }

    function nextStep(): void {
        if (root.onLastStep) {
            root.store.dismissOnboarding(true);
            return;
        }
        root.step += 1;
    }

    function prevStep(): void {
        if (root.step > 0)
            root.step -= 1;
    }

    onStepChanged: {
        if (root.isTour)
            root.applyTourStep(root.step);
    }

    onIsTourChanged: {
        if (root.isTour) {
            root.step = 0;
            root.applyTourStep(0);
        }
    }

    Component.onCompleted: {
        Qt.callLater(() => {
            root.entered = true;
            if (root.isTour)
                root.applyTourStep(root.step);
        });
    }

    // ── Phase 1: One-time Welcome Popup Card ──────────────────────────────
    Item {
        id: welcomeOverlay
        anchors.fill: parent
        visible: root.isWelcome
        opacity: (root.isWelcome && root.entered) ? 1 : 0

        Behavior on opacity {
            enabled: !FileManagerStyle.reducedMotion
            animation: FileManagerStyle.motionFast.numberAnimation.createObject(this)
        }

        // Scrim blocks background clicks only during the initial decision card
        Rectangle {
            anchors.fill: parent
            color: ColorUtils.applyAlpha(FileManagerStyle.colSurface, 0.56)

            MouseArea {
                anchors.fill: parent
                onClicked: {}
            }
        }

        Rectangle {
            id: welcomeCard
            anchors.centerIn: parent
            width: Math.min(parent.width - 48, 468)
            implicitHeight: welcomeBody.implicitHeight + 48
            radius: Appearance.rounding.verylarge
            color: FileManagerStyle.colSurfaceHigh
            scale: (root.isWelcome && root.entered) ? 1 : 0.94

            Behavior on scale {
                enabled: !FileManagerStyle.reducedMotion
                animation: FileManagerStyle.motionEnter.numberAnimation.createObject(this)
            }

            StyledRectangularShadow {
                target: welcomeCard
            }

            ColumnLayout {
                id: welcomeBody
                anchors {
                    left: parent.left
                    right: parent.right
                    top: parent.top
                    margins: 24
                }
                spacing: 16

                RowLayout {
                    Layout.fillWidth: true
                    spacing: 16

                    Rectangle {
                        Layout.preferredWidth: 64
                        Layout.preferredHeight: 64
                        radius: Appearance.rounding.large
                        color: FileManagerStyle.colPrimaryContainer

                        Image {
                            id: welcomeLogo
                            anchors.centerIn: parent
                            width: 48
                            height: 48
                            source: (Config.options?.fileManagerApp?.iconName ?? "")
                                ? Quickshell.iconPath(Config.options?.fileManagerApp?.iconName ?? "", true) || `file://${root.generatedLogoPath}`
                                : `file://${root.generatedLogoPath}`
                            sourceSize: Qt.size(96, 96)
                            fillMode: Image.PreserveAspectFit
                            asynchronous: true
                            cache: false
                            smooth: true
                            mipmap: true
                            onStatusChanged: {
                                if (status === Image.Error && source.toString().indexOf(root.fallbackLogoPath) < 0)
                                    source = `file://${root.fallbackLogoPath}`;
                            }
                        }
                    }

                    ColumnLayout {
                        Layout.fillWidth: true
                        spacing: 3

                        StyledText {
                            Layout.fillWidth: true
                            text: Translation.tr("Welcome to File Manager")
                            font.family: Appearance.font.family.title
                            font.variableAxes: Appearance.font.variableAxes.titleRounded
                            font.pixelSize: Appearance.font.pixelSize.huge
                            font.weight: Font.Bold
                            color: FileManagerStyle.colOnSurface
                            wrapMode: Text.WordWrap
                        }

                        StyledText {
                            Layout.fillWidth: true
                            text: Translation.tr("First-time setup")
                            font.pixelSize: Appearance.font.pixelSize.smaller
                            font.weight: Font.DemiBold
                            color: FileManagerStyle.colPrimary
                        }
                    }
                }

                StyledText {
                    Layout.fillWidth: true
                    text: Translation.tr("Adjust File Manager to fit how you work. A quick interactive guide will open Sidebar Edit Mode and walk you through Smart Folders, Workspaces, Rules, Games, GitHub, and ii-tools phone SFTP.")
                    font.pixelSize: Appearance.font.pixelSize.small
                    color: FileManagerStyle.colOnSurfaceVariant
                    wrapMode: Text.WordWrap
                    lineHeight: 1.3
                }

                RowLayout {
                    Layout.fillWidth: true
                    Layout.topMargin: 4
                    spacing: 10

                    Item { Layout.fillWidth: true }

                    RippleButton {
                        implicitHeight: 42
                        implicitWidth: dismissLabel.implicitWidth + 36
                        padding: 0
                        buttonRadius: Appearance.rounding.full
                        colBackground: FileManagerStyle.colSecondaryContainer
                        colBackgroundHover: Appearance.colors.colSecondaryContainerHover
                        colRipple: Appearance.colors.colSecondaryContainerActive
                        onClicked: root.store.dismissOnboarding(false)

                        contentItem: Item {
                            StyledText {
                                id: dismissLabel
                                anchors.centerIn: parent
                                text: Translation.tr("Dismiss")
                                horizontalAlignment: Text.AlignHCenter
                                verticalAlignment: Text.AlignVCenter
                                font.pixelSize: Appearance.font.pixelSize.small
                                font.weight: Font.DemiBold
                                color: FileManagerStyle.colOnSecondaryContainer
                            }
                        }
                    }

                    RippleButton {
                        implicitHeight: 42
                        implicitWidth: guideRow.implicitWidth + 36
                        padding: 0
                        buttonRadius: Appearance.rounding.full
                        colBackground: FileManagerStyle.colPrimary
                        colBackgroundHover: Appearance.colors.colPrimaryHover
                        colBackgroundActive: Appearance.colors.colPrimaryActive
                        colRipple: Appearance.colors.colPrimaryActive
                        onClicked: root.store.startOnboardingTour()

                        contentItem: Item {
                            RowLayout {
                                id: guideRow
                                anchors.centerIn: parent
                                spacing: 7

                                MaterialSymbol {
                                    Layout.alignment: Qt.AlignVCenter
                                    text: "explore"
                                    iconSize: Appearance.font.pixelSize.normal
                                    color: FileManagerStyle.colOnPrimary
                                }

                                StyledText {
                                    Layout.alignment: Qt.AlignVCenter
                                    text: Translation.tr("Guide me")
                                    font.pixelSize: Appearance.font.pixelSize.small
                                    font.weight: Font.DemiBold
                                    color: FileManagerStyle.colOnPrimary
                                }
                            }
                        }
                    }
                }
            }
        }
    }

    // ── Phase 2: Interactive Guided Tour Callout (EditModeGuide pattern) ──
    Item {
        id: tourLayer
        anchors.fill: parent
        visible: root.isTour
        opacity: (root.isTour && root.entered) ? 1 : 0

        Behavior on opacity {
            enabled: !FileManagerStyle.reducedMotion
            animation: FileManagerStyle.motionFast.numberAnimation.createObject(this)
        }

        readonly property bool pointsLeft: (root.currentStep?.anchor ?? "content") === "sidebar"

        readonly property point anchorPoint: {
            if (!root.isTour)
                return Qt.point(root.width / 2, 120);
            if (tourLayer.pointsLeft && root.sidebarTarget) {
                void root.sidebarTarget.width;
                void root.sidebarTarget.height;
                const mapped = root.sidebarTarget.mapToItem(tourLayer, root.sidebarTarget.width, Math.min(260, root.sidebarTarget.height * 0.36));
                return Qt.point(mapped.x, mapped.y);
            }
            if (root.contentTarget) {
                void root.contentTarget.x;
                void root.contentTarget.y;
                void root.contentTarget.width;
                const mapped = root.contentTarget.mapToItem(tourLayer, root.contentTarget.width - 208, 22);
                return Qt.point(mapped.x, mapped.y);
            }
            return Qt.point(root.width - 220, 96);
        }

        Item {
            id: callout

            readonly property real pointerReach: Appearance.rounding.verysmall
            readonly property real preferredWidth: 384
            readonly property real bodyPadding: Appearance.rounding.normal
            readonly property real bodyHeight: calloutBody.implicitHeight + callout.bodyPadding * 2

            width: Math.min(tourLayer.width - 36, callout.preferredWidth) + (tourLayer.pointsLeft ? callout.pointerReach : 0)
            height: callout.bodyHeight + (tourLayer.pointsLeft ? 0 : callout.pointerReach)

            x: {
                if (tourLayer.pointsLeft) {
                    return Math.max(18, Math.min(tourLayer.width - width - 18, tourLayer.anchorPoint.x + 12));
                }
                return Math.max(18, Math.min(tourLayer.width - width - 18, tourLayer.anchorPoint.x - width / 2));
            }
            y: {
                if (tourLayer.pointsLeft) {
                    return Math.max(18, Math.min(tourLayer.height - height - 18, tourLayer.anchorPoint.y - height / 2));
                }
                return Math.max(18, Math.min(tourLayer.height - height - 18, tourLayer.anchorPoint.y + 10));
            }

            Behavior on x {
                enabled: !FileManagerStyle.reducedMotion
                animation: FileManagerStyle.motionDefault.numberAnimation.createObject(this)
            }
            Behavior on y {
                enabled: !FileManagerStyle.reducedMotion
                animation: FileManagerStyle.motionDefault.numberAnimation.createObject(this)
            }

            // Left-pointing triangle when anchored to the Sidebar
            Rectangle {
                visible: tourLayer.pointsLeft
                width: callout.pointerReach * 1.7
                height: width
                rotation: 45
                radius: Appearance.rounding.unsharpen
                color: FileManagerStyle.colPrimaryContainer
                x: callout.pointerReach - width / 2
                y: Math.max(24, Math.min(callout.height - 24, tourLayer.anchorPoint.y - callout.y)) - height / 2
            }

            // Top-pointing triangle when anchored to the active view header
            Rectangle {
                visible: !tourLayer.pointsLeft
                width: callout.pointerReach * 1.7
                height: width
                rotation: 45
                radius: Appearance.rounding.unsharpen
                color: FileManagerStyle.colPrimaryContainer
                x: Math.max(28, Math.min(callout.width - 28, tourLayer.anchorPoint.x - callout.x)) - width / 2
                y: callout.pointerReach - height / 2
            }

            Rectangle {
                id: calloutSurface
                anchors.top: parent.top
                anchors.topMargin: tourLayer.pointsLeft ? 0 : callout.pointerReach
                anchors.left: parent.left
                anchors.leftMargin: tourLayer.pointsLeft ? callout.pointerReach : 0
                anchors.right: parent.right
                implicitHeight: callout.bodyHeight
                radius: Appearance.rounding.large
                color: FileManagerStyle.colPrimaryContainer

                StyledRectangularShadow {
                    target: calloutSurface
                }

                ColumnLayout {
                    id: calloutBody
                    anchors {
                        left: parent.left
                        right: parent.right
                        top: parent.top
                        margins: callout.bodyPadding
                    }
                    spacing: Appearance.rounding.verysmall + 2

                    RowLayout {
                        Layout.fillWidth: true
                        spacing: Appearance.rounding.small

                        MaterialSymbol {
                            text: root.currentStep?.icon ?? "explore"
                            fill: 1
                            iconSize: 20
                            color: FileManagerStyle.colOnPrimaryContainer
                        }

                        StyledText {
                            Layout.fillWidth: true
                            text: root.currentStep?.title ?? ""
                            color: FileManagerStyle.colOnPrimaryContainer
                            font.family: Appearance.font.family.title
                            font.variableAxes: Appearance.font.variableAxes.titleRounded
                            font.pixelSize: Appearance.font.pixelSize.large
                            font.weight: Font.Bold
                            wrapMode: Text.WordWrap
                        }

                        StyledText {
                            text: Translation.tr("%1 of %2")
                                .arg(String(root.step + 1))
                                .arg(String(root.tourSteps.length))
                            color: FileManagerStyle.colOnPrimaryContainer
                            opacity: 0.72
                            font.pixelSize: Appearance.font.pixelSize.smaller
                            font.weight: Font.DemiBold
                        }
                    }

                    StyledText {
                        Layout.fillWidth: true
                        text: root.currentStep?.body ?? ""
                        color: FileManagerStyle.colOnPrimaryContainer
                        font.pixelSize: Appearance.font.pixelSize.small
                        wrapMode: Text.WordWrap
                        lineHeight: 1.28
                    }

                    RowLayout {
                        Layout.fillWidth: true
                        Layout.topMargin: Appearance.rounding.verysmall
                        spacing: 6

                        RippleButton {
                            implicitHeight: 36
                            implicitWidth: skipTourLabel.implicitWidth + 28
                            padding: 0
                            buttonRadius: Appearance.rounding.full
                            colBackground: ColorUtils.transparentize(FileManagerStyle.colPrimaryContainer, 1)
                            colBackgroundHover: Appearance.colors.colPrimaryContainerHover
                            colBackgroundActive: Appearance.colors.colPrimaryContainerActive
                            colRipple: Appearance.colors.colPrimaryContainerActive
                            onClicked: root.store.dismissOnboarding(true)

                            contentItem: Item {
                                StyledText {
                                    id: skipTourLabel
                                    anchors.centerIn: parent
                                    text: Translation.tr("Skip tour")
                                    horizontalAlignment: Text.AlignHCenter
                                    verticalAlignment: Text.AlignVCenter
                                    color: FileManagerStyle.colOnPrimaryContainer
                                    font.pixelSize: Appearance.font.pixelSize.small
                                    font.weight: Font.DemiBold
                                }
                            }
                        }

                        Item { Layout.fillWidth: true }

                        RippleButton {
                            visible: root.step > 0
                            implicitHeight: 36
                            implicitWidth: backTourLabel.implicitWidth + 28
                            padding: 0
                            buttonRadius: Appearance.rounding.full
                            colBackground: ColorUtils.applyAlpha(FileManagerStyle.colOnPrimaryContainer, 0.10)
                            colBackgroundHover: ColorUtils.applyAlpha(FileManagerStyle.colOnPrimaryContainer, 0.18)
                            colRipple: ColorUtils.applyAlpha(FileManagerStyle.colOnPrimaryContainer, 0.24)
                            onClicked: root.prevStep()

                            contentItem: Item {
                                StyledText {
                                    id: backTourLabel
                                    anchors.centerIn: parent
                                    text: Translation.tr("Back")
                                    horizontalAlignment: Text.AlignHCenter
                                    verticalAlignment: Text.AlignVCenter
                                    color: FileManagerStyle.colOnPrimaryContainer
                                    font.pixelSize: Appearance.font.pixelSize.small
                                    font.weight: Font.DemiBold
                                }
                            }
                        }

                        RippleButton {
                            implicitHeight: 36
                            implicitWidth: nextTourRow.implicitWidth + 28
                            padding: 0
                            buttonRadius: Appearance.rounding.full
                            colBackground: FileManagerStyle.colPrimary
                            colBackgroundHover: Appearance.colors.colPrimaryHover
                            colBackgroundActive: Appearance.colors.colPrimaryActive
                            colRipple: Appearance.colors.colPrimaryActive
                            onClicked: root.nextStep()

                            contentItem: Item {
                                RowLayout {
                                    id: nextTourRow
                                    anchors.centerIn: parent
                                    spacing: 6

                                    MaterialSymbol {
                                        visible: root.onLastStep
                                        Layout.alignment: Qt.AlignVCenter
                                        text: "check"
                                        iconSize: Appearance.font.pixelSize.normal
                                        color: FileManagerStyle.colOnPrimary
                                    }

                                    StyledText {
                                        Layout.alignment: Qt.AlignVCenter
                                        text: root.onLastStep ? Translation.tr("Got it") : Translation.tr("Next")
                                        font.pixelSize: Appearance.font.pixelSize.small
                                        font.weight: Font.DemiBold
                                        color: FileManagerStyle.colOnPrimary
                                    }

                                    MaterialSymbol {
                                        visible: !root.onLastStep
                                        Layout.alignment: Qt.AlignVCenter
                                        text: "arrow_forward"
                                        iconSize: Appearance.font.pixelSize.normal
                                        color: FileManagerStyle.colOnPrimary
                                    }
                                }
                            }
                        }
                    }
                }
            }
        }
    }
}
