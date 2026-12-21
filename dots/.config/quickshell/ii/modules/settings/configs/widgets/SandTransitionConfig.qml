import QtQuick
import QtQuick.Layouts
import Quickshell.Widgets
import qs.services
import qs.modules.common
import qs.modules.common.widgets
import qs.modules.settings.configs.background

Item {
    id: subPageRoot
    anchors.fill: parent

    property bool showBackButton: false
    signal goBack()

    readonly property var background: Config.options.background
    readonly property real progressWidth: 240

    SandTransitionSetup {
        id: setup
        active: true
    }

    ContentPage {
        id: root
        anchors.fill: parent
        forceWidth: false

        BackgroundSubPageHeader {
            visible: subPageRoot.showBackButton
            title: Translation.tr("Particle transitions (Sand)")
            onBackRequested: subPageRoot.goBack()
        }

        ContentSection {
            title: Translation.tr("Particle quality & timing")
            icon: "grain"

            ConfigSelectionArray {
                currentValue: subPageRoot.background.sandTransitionQuality ?? "auto"
                onSelected: newValue => {
                    subPageRoot.background.sandTransitionQuality = newValue;
                }
                options: [
                    { displayName: Translation.tr("Auto"), icon: "auto_awesome", value: "auto" },
                    { displayName: Translation.tr("Low (360p)"), icon: "speed", value: "low" },
                    { displayName: Translation.tr("Medium (540p)"), icon: "tune", value: "medium" },
                    { displayName: Translation.tr("High (720p)"), icon: "hd", value: "high" },
                    { displayName: Translation.tr("Full (1080p)"), icon: "high_quality", value: "full" }
                ]
            }

            ConfigSpinBox {
                icon: "schedule"
                text: Translation.tr("Transition duration (ms)")
                value: subPageRoot.background.sandTransitionDuration ?? 3600
                from: 1800
                to: 6000
                stepSize: 200
                onValueChanged: {
                    subPageRoot.background.sandTransitionDuration = value;
                }
                StyledToolTip {
                    text: Translation.tr("Particle transitions look best around 3200–4000 ms so the grains have time to form and settle.")
                }
            }
        }

        ContentSection {
            title: Translation.tr("Native particle plugin (SandTransition)")
            icon: "build"

            NoticeBox {
                Layout.fillWidth: true
                isFirst: true
                text: setup.pluginLoaded
                    ? Translation.tr("The SandTransition plugin is loaded. Hundreds of thousands of wallpaper grains animate natively on the GPU inside the shell.")
                    : Translation.tr("Sand particle transitions require compiling a small Qt 6 scene-graph plugin once. Until it is built, Sand transitions fall back cleanly to crossfade.")
            }

            SetupStep {
                dynamicRadius: true
                number: 1
                done: setup.depsReady
                title: Translation.tr("Install the build tools")
                body: {
                    if (setup.buildStatus === null)
                        return Translation.tr("Checking…");
                    if (setup.depsReady)
                        return Translation.tr("CMake, a C++ compiler and the Qt 6 development files are installed.");
                    const missing = setup.missingDeps.join(", ");
                    if ((setup.buildStatus.installCommand ?? "") === "")
                        return Translation.tr("Missing: %1. Install them with your package manager, then check again.").arg(missing);
                    if (setup.waitingForDeps)
                        return Translation.tr("Finish the install in the terminal; this step updates on its own.");
                    return Translation.tr("Missing: %1. Install them on %2:").arg(missing).arg(SystemInfo.distroName);
                }
                command: setup.depsReady ? "" : (setup.buildStatus?.installCommand ?? "")

                AppRowButton {
                    visible: !setup.depsReady && (setup.buildStatus?.installCommand ?? "") !== ""
                    filled: true
                    symbol: "download"
                    label: Translation.tr("Install")
                    onClicked: setup.installDependencies()
                }
                AppRowButton {
                    visible: !setup.depsReady
                    symbol: "refresh"
                    label: Translation.tr("Check again")
                    onClicked: setup.refreshStatus()
                }
            }

            SetupStep {
                dynamicRadius: true
                number: 2
                done: setup.pluginBuilt && !setup.building
                title: Translation.tr("Build the plugin")
                bodyColor: setup.buildFailed ? Appearance.colors.colError : Appearance.colors.colSubtext
                body: {
                    if (setup.building)
                        return setup.buildLine.length > 0 ? setup.buildLine : Translation.tr("Starting…");
                    if (setup.buildFailed)
                        return Translation.tr("The build failed: %1").arg(setup.buildLine);
                    if (setup.pluginBuilt)
                        return Translation.tr("Installed in %1. Build again after Qt updates.").arg(setup.buildStatus.installedDir);
                    return Translation.tr("Compiles plugins/sand-transition and installs it for your user. It takes a few seconds, or run it yourself:");
                }
                command: setup.pluginBuilt || setup.building ? "" : setup.buildScript

                StyledProgressBar {
                    visible: setup.building
                    Layout.fillWidth: true
                    Layout.preferredWidth: subPageRoot.progressWidth
                    value: setup.buildProgress
                }
                AppRowButton {
                    visible: !setup.building
                    enabled: setup.depsReady
                    filled: !setup.pluginBuilt
                    symbol: setup.pluginBuilt ? "refresh" : "build"
                    label: setup.pluginBuilt ? Translation.tr("Rebuild") : Translation.tr("Build")
                    onClicked: setup.build()
                }
                AppRowButton {
                    visible: setup.buildFailed
                    symbol: "terminal"
                    label: Translation.tr("Build in terminal")
                    tooltip: Translation.tr("Shows the full compiler output")
                    onClicked: setup.runInTerminal([])
                }
            }

            SetupStep {
                dynamicRadius: true
                number: 3
                done: setup.pluginLoaded
                title: Translation.tr("Load it in the shell")
                body: {
                    if (setup.pluginLoaded)
                        return Translation.tr("The shell is ready to render Sand particle transitions.");
                    if (!setup.importPathReady)
                        return Translation.tr("This session does not look for plugins in %1 yet. Restarting reloads Hyprland's environment first, then the shell.").arg(setup.buildStatus?.userQmlDir ?? "~/.local/lib/qt6/qml");
                    return Translation.tr("Restart the shell to load the plugin.");
                }

                AppRowButton {
                    visible: !setup.pluginLoaded
                    enabled: setup.pluginBuilt && !setup.building
                    filled: setup.pluginBuilt
                    symbol: "restart_alt"
                    label: Translation.tr("Restart shell")
                    onClicked: setup.restartShell()
                }
            }
        }
    }
}
