pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Layouts
import Quickshell
import qs.services
import qs.modules.common
import qs.modules.common.widgets
import qs.modules.ii.clock.components

/**
 * What the app shows before `health_watch` exists.
 *
 * The helper ships as source with a CI build of it to download, so a fresh install has
 * the window and nothing to fill it until that download lands. Opening the page starts
 * it (the same machinery as the keyboard and gesture helpers); "Build here" compiles it
 * instead, and without a download or a Rust toolchain it is the two commands. The page
 * swaps itself for the real ones the moment the binary appears — no restart.
 */
Item {
    id: root

    property bool compact: false
    readonly property string pageSubtitle: Translation.tr("One-time setup")
    readonly property var build: HealthService.helperBuild
    readonly property string commands: `yay -S --needed rust
${Directories.rustHelpersScriptPath} install health_watch`

    // The page is only up because the helper is missing, which is reason enough to fetch
    // it. Never over a helper compiled here: the download would undo that choice.
    readonly property bool wantsInstall: root.build.prebuilt && root.build.state === "missing"
        && !root.build.builtHere && !root.build.autoInstalled && !root.build.busy
    onWantsInstallChanged: root.autoInstall()
    Component.onCompleted: root.autoInstall()

    function autoInstall(): void {
        if (!root.wantsInstall)
            return;
        root.build.autoInstalled = true;
        root.build.install();
    }

    // A build finishing in a terminal beside the window is picked up without a click.
    Timer {
        interval: 4000
        repeat: true
        running: !HealthService.binaryPresent && !root.build.busy
        onTriggered: HealthService.checkBinary()
    }

    ColumnLayout {
        anchors.centerIn: parent
        width: Math.min(parent.width - ClockStyle.gapHuge * 2, 560)
        spacing: ClockStyle.gapLarge

        MaterialShapeWrappedMaterialSymbol {
            Layout.alignment: Qt.AlignHCenter
            text: root.build.building ? "construction" : root.build.fetching ? "download" : "monitor_heart"
            iconSize: 54
            padding: 34
            shape: root.build.busy ? MaterialShape.Shape.SoftBurst : MaterialShape.Shape.Cookie12Sided
            color: ClockStyle.colPrimaryContainer
            colSymbol: ClockStyle.colOnPrimaryContainer
        }

        StyledText {
            Layout.fillWidth: true
            horizontalAlignment: Text.AlignHCenter
            text: Translation.tr("Install the System Health helper")
            font.family: ClockStyle.fontTitle
            font.variableAxes: ClockStyle.axesTitle
            font.pixelSize: ClockStyle.textTitle
            color: ClockStyle.colOnSurface
        }

        StyledText {
            Layout.fillWidth: true
            horizontalAlignment: Text.AlignHCenter
            text: Translation.tr("A small program watches services, crashes, the journal, drives and firmware as you, without root. It is downloaded once, built for exactly this version of the shell; it can also be compiled here from its source.")
            wrapMode: Text.Wrap
            font.pixelSize: ClockStyle.textNormal + 1
            color: ClockStyle.colSubtext
        }

        RowLayout {
            Layout.alignment: Qt.AlignHCenter
            spacing: ClockStyle.gap

            ClockButton {
                visible: root.build.prebuilt
                enabled: !root.build.busy
                variant: "filled"
                symbol: "download"
                label: root.build.fetching ? Translation.tr("Downloading…") : Translation.tr("Download")
                onClicked: root.build.install()
            }

            // The main action when there is nothing to download.
            ClockButton {
                visible: root.build.cargoAvailable
                enabled: !root.build.busy
                variant: root.build.prebuilt ? "tonal" : "filled"
                symbol: "build"
                label: root.build.building ? Translation.tr("Building…") : Translation.tr("Build here")
                onClicked: root.build.build()
            }
        }

        StyledProgressBar {
            Layout.fillWidth: true
            visible: root.build.building
            value: root.build.progress
        }

        StyledText {
            id: statusLine
            Layout.fillWidth: true
            horizontalAlignment: Text.AlignHCenter
            readonly property bool failed: !root.build.busy && (root.build.buildResult === "failed" || root.build.fetchResult === "failed")
            visible: root.build.building || statusLine.failed
            text: root.build.building ? root.build.progressText
                : root.build.buildResult === "failed" ? Translation.tr("The build failed. The last lines cargo printed:")
                : Translation.tr("Download failed: %1").arg(root.build.fetchOutput || Translation.tr("no connection"))
            wrapMode: Text.Wrap
            font.pixelSize: ClockStyle.textSmall
            color: statusLine.failed ? ClockStyle.colError : ClockStyle.colSubtext
        }

        HealthLogBoxLite {
            visible: !root.build.busy && root.build.buildResult === "failed"
            text: root.build.buildOutput.split("\n").slice(-12).join("\n")
        }

        // No download to be had and no cargo: the commands, copyable. Hidden while the
        // download is still possible, so the page does not ask for Rust it may not need.
        ColumnLayout {
            Layout.fillWidth: true
            visible: !root.build.cargoAvailable && !root.build.busy
                && (!root.build.prebuilt || root.build.fetchResult === "failed")
            spacing: ClockStyle.gapSmall

            StyledText {
                Layout.fillWidth: true
                horizontalAlignment: Text.AlignHCenter
                text: Translation.tr("Without the download, the helper is compiled here, which needs Rust. Run these, then come back:")
                wrapMode: Text.Wrap
                font.pixelSize: ClockStyle.textNormal
                color: ClockStyle.colOnSurface
            }

            HealthLogBoxLite {
                text: root.commands
            }

            ClockButton {
                Layout.alignment: Qt.AlignHCenter
                symbol: "content_copy"
                label: Translation.tr("Copy the commands")
                onClicked: Quickshell.clipboardText = root.commands
            }
        }
    }

    component HealthLogBoxLite: Rectangle {
        property alias text: logText.text
        Layout.fillWidth: true
        implicitHeight: logText.implicitHeight + ClockStyle.gap * 2
        radius: ClockStyle.radiusNormal
        color: ClockStyle.colPane

        TextEdit {
            id: logText
            anchors {
                left: parent.left
                right: parent.right
                verticalCenter: parent.verticalCenter
                margins: ClockStyle.gap
            }
            readOnly: true
            selectByMouse: true
            wrapMode: TextEdit.WrapAnywhere
            font.family: Appearance.font.family.monospace
            font.pixelSize: ClockStyle.textSmall
            color: ClockStyle.colOnSurfaceVariant
        }
    }
}
