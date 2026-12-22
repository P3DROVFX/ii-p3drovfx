import QtQuick
import QtQuick.Controls
import QtQuick.Layouts
import Quickshell
import qs.services
import qs.modules.common
import qs.modules.common.widgets

ColumnLayout {
    id: sectionRoot
    spacing: 12
    Layout.fillWidth: true

    readonly property var liquidGlass: Config.options.appearance.liquidGlass
    readonly property var savedClasses: sectionRoot.liquidGlass?.windowClasses ?? []

    function normalizeClassInput(raw) {
        return String(raw || "").trim();
    }

    function isValidClassPattern(text) {
        return text.length > 0 && text.length <= 96 && /^[A-Za-z0-9._:*+-]+$/.test(text);
    }

    function hasClass(cls) {
        const lower = cls.toLowerCase();
        for (let i = 0; i < sectionRoot.savedClasses.length; i++) {
            if (String(sectionRoot.savedClasses[i]).toLowerCase() === lower)
                return true;
        }
        return false;
    }

    function addClass(raw) {
        const cleaned = sectionRoot.normalizeClassInput(raw);
        if (!sectionRoot.isValidClassPattern(cleaned) || sectionRoot.hasClass(cleaned))
            return false;
        const next = [];
        for (let i = 0; i < sectionRoot.savedClasses.length; i++)
            next.push(String(sectionRoot.savedClasses[i]));
        next.push(cleaned);
        sectionRoot.liquidGlass.windowClasses = next;
        return true;
    }

    function removeClass(cls) {
        const lower = String(cls).toLowerCase();
        const next = [];
        for (let i = 0; i < sectionRoot.savedClasses.length; i++) {
            const item = String(sectionRoot.savedClasses[i]);
            if (item.toLowerCase() !== lower)
                next.push(item);
        }
        sectionRoot.liquidGlass.windowClasses = next;
    }

    // Open client window classes not yet in the user's list (excluding org.quickshell).
    readonly property var openWindowSuggestions: {
        void sectionRoot.savedClasses;
        const list = HyprlandData.windowList ?? [];
        const seen = { "org.quickshell": true };
        const out = [];
        for (let i = 0; i < list.length; i++) {
            const cls = sectionRoot.normalizeClassInput(list[i]?.class ?? "");
            if (!sectionRoot.isValidClassPattern(cls))
                continue;
            const low = cls.toLowerCase();
            if (seen[low] || sectionRoot.hasClass(cls))
                continue;
            seen[low] = true;
            out.push(cls);
        }
        return out;
    }

    LiquidGlassSetup {
        id: setup
        active: true
    }

    // ── Plugin Status & Build Card ──────────────────────────────────────────
    Rectangle {
        Layout.fillWidth: true
        radius: Appearance.rounding.normal
        color: Appearance.colors.colLayer1
        implicitHeight: statusCol.implicitHeight + 24

        ColumnLayout {
            id: statusCol
            anchors {
                fill: parent
                margins: 12
            }
            spacing: 10

            RowLayout {
                Layout.fillWidth: true
                spacing: 10

                Rectangle {
                    implicitWidth: 34
                    implicitHeight: 34
                    radius: Appearance.rounding.small
                    color: setup.loadedIsIi && !setup.iiUpdateAvailable
                        ? Appearance.colors.colPrimaryContainer
                        : Appearance.colors.colSecondaryContainer

                    MaterialSymbol {
                        anchors.centerIn: parent
                        iconSize: 19
                        text: setup.busy ? "progress_activity"
                            : (setup.loadedIsIi ? (setup.working ? "check_circle" : (setup.settling ? "pending" : "error"))
                                : (setup.loadedIsUpstream ? "swap_horiz" : "build"))
                        color: setup.loadedIsIi && !setup.iiUpdateAvailable
                            ? Appearance.colors.colOnPrimaryContainer
                            : Appearance.colors.colOnSecondaryContainer
                    }
                }

                ColumnLayout {
                    Layout.fillWidth: true
                    spacing: 2

                    StyledText {
                        Layout.fillWidth: true
                        font.pixelSize: Appearance.font.pixelSize.normal
                        font.weight: Font.DemiBold
                        color: Appearance.colors.colOnLayer2
                        text: {
                            if (setup.buildStatus === null)
                                return Translation.tr("Checking Hyprglass plugin…");
                            if (setup.building)
                                return Translation.tr("Building ii Liquid Glass plugin…");
                            if (setup.loadedIsIi && setup.iiUpdateAvailable)
                                return (setup.working ? Translation.tr("ii Liquid Glass %1 active (update %2 available)") : Translation.tr("ii Liquid Glass %1 loaded (update %2 available)"))
                                    .arg(setup.loadedVersion).arg(setup.targetVersion);
                            if (setup.loadedIsIi)
                                return (setup.working ? Translation.tr("ii Liquid Glass %1 active") : Translation.tr("ii Liquid Glass %1 loaded")).arg(setup.loadedVersion);
                            if (setup.loadedIsUpstream)
                                return Translation.tr("Upstream Hyprglass %1 detected").arg(setup.loadedVersion);
                            if (setup.pluginBuilt && !setup.abiMatch)
                                return Translation.tr("Rebuild required for Hyprland %1").arg(setup.hyprlandVersion);
                            if (setup.pluginBuilt)
                                return Translation.tr("ii Liquid Glass installed (inactive)");
                            return Translation.tr("ii Liquid Glass plugin not built yet");
                        }
                    }

                    StyledText {
                        Layout.fillWidth: true
                        wrapMode: Text.WordWrap
                        font.pixelSize: Appearance.font.pixelSize.smaller
                        color: setup.buildFailed ? Appearance.colors.colError : Appearance.colors.colSubtext
                        text: {
                            if (setup.building)
                                return setup.buildLine.length > 0 ? setup.buildLine : Translation.tr("Preparing build…");
                            if (setup.buildFailed)
                                return setup.buildLine.length > 0
                                    ? Translation.tr("Failed: %1").arg(setup.buildLine)
                                    : Translation.tr("Build failed. Try running in a terminal to see the full output.");
                            if (setup.buildStatus === null)
                                return Translation.tr("Inspecting Hyprland ABI and installed plugins.");
                            if (!setup.depsReady)
                                return Translation.tr("Missing build dependencies: %1").arg(setup.missingDeps.join(", "));
                            if (setup.loadedIsUpstream)
                                return Translation.tr("Upstream Hyprglass is currently loaded. Build and switch to the ii version for the Figma convex lens, window list and live Frost updates without dual-loading conflicts.");
                            if (setup.pluginBuilt && !setup.abiMatch)
                                return Translation.tr("Hyprland was updated since the last build. Rebuild locally to match the current compositor ABI.");
                            if (setup.loadedIsIi && setup.iiUpdateAvailable)
                                return Translation.tr("A newer ii Liquid Glass patch is available in this shell. Rebuild to apply window lens and live app controls.");
                            if (setup.loadedIsIi && !setup.working)
                                return setup.settling ? Translation.tr("Checking whether the glass reaches the panels…")
                                    : Translation.tr("Hyprland is running the plugin, but the glass is not fully applied. See what is wrong below.");
                            if (setup.loadedIsIi)
                                return Translation.tr("Running the Figma-calibrated ii Hyprglass engine across shell panels and selected apps.");
                            if (setup.pluginBuilt)
                                return Translation.tr("Built for Hyprland %1. Activate to load it into the running compositor.").arg(setup.hyprlandVersion);
                            return Translation.tr("Compiles the patched Hyprglass plugin locally for Hyprland %1 (~15 s). Until activated, native Hyprland blur remains untouched.").arg(setup.hyprlandVersion || "0.56+");
                        }
                    }
                }
            }

            StyledProgressBar {
                visible: setup.building
                Layout.fillWidth: true
                value: setup.buildProgress
            }

            // Warning when upstream hyprpm also has hyprglass enabled
            NoticeBox {
                visible: setup.hyprpmConflict
                Layout.fillWidth: true
                materialIcon: "warning"
                text: Translation.tr("Upstream hyprglass is also enabled in hyprpm. Disable it there so Hyprland does not load two copies on next login.")
            }

            Flow {
                Layout.fillWidth: true
                spacing: 8

                RippleButton {
                    visible: !setup.depsReady && (setup.buildStatus?.installCommand ?? "") !== "" && !setup.busy
                    implicitHeight: 34
                    implicitWidth: installDepsRow.implicitWidth + 24
                    buttonRadius: Appearance.rounding.full
                    colBackground: Appearance.colors.colPrimary
                    colBackgroundHover: Appearance.colors.colPrimaryHover
                    colBackgroundActive: Appearance.colors.colPrimaryActive
                    onClicked: setup.installDependencies()
                    contentItem: RowLayout {
                        id: installDepsRow
                        anchors.centerIn: parent
                        spacing: 6
                        MaterialSymbol { text: "download"; iconSize: 16; color: Appearance.colors.colOnPrimary }
                        StyledText { text: Translation.tr("Install dependencies"); font.pixelSize: Appearance.font.pixelSize.smaller; color: Appearance.colors.colOnPrimary }
                    }
                }

                RippleButton {
                    visible: !setup.busy
                    enabled: setup.depsReady
                    implicitHeight: 34
                    implicitWidth: buildBtnRow.implicitWidth + 24
                    buttonRadius: Appearance.rounding.full
                    colBackground: (!setup.loadedIsIi || setup.needsRebuild || setup.iiUpdateAvailable)
                        ? Appearance.colors.colPrimary
                        : Appearance.colors.colSecondaryContainer
                    colBackgroundHover: (!setup.loadedIsIi || setup.needsRebuild || setup.iiUpdateAvailable)
                        ? Appearance.colors.colPrimaryHover
                        : Appearance.colors.colSecondaryContainerHover
                    colBackgroundActive: (!setup.loadedIsIi || setup.needsRebuild || setup.iiUpdateAvailable)
                        ? Appearance.colors.colPrimaryActive
                        : Appearance.colors.colSecondaryContainerActive
                    onClicked: setup.buildAndActivate()
                    contentItem: RowLayout {
                        id: buildBtnRow
                        anchors.centerIn: parent
                        spacing: 6
                        MaterialSymbol {
                            text: setup.loadedIsUpstream ? "swap_horiz" : (setup.pluginBuilt ? "refresh" : "build")
                            iconSize: 16
                            color: (!setup.loadedIsIi || setup.needsRebuild || setup.iiUpdateAvailable)
                                ? Appearance.colors.colOnPrimary
                                : Appearance.colors.colOnSecondaryContainer
                        }
                        StyledText {
                            text: setup.loadedIsUpstream
                                ? Translation.tr("Build & switch to ii")
                                : (setup.pluginBuilt || setup.loadedIsIi
                                    ? Translation.tr("Rebuild & reload")
                                    : Translation.tr("Build & activate"))
                            font.pixelSize: Appearance.font.pixelSize.smaller
                            color: (!setup.loadedIsIi || setup.needsRebuild || setup.iiUpdateAvailable)
                                ? Appearance.colors.colOnPrimary
                                : Appearance.colors.colOnSecondaryContainer
                        }
                    }
                }

                RippleButton {
                    visible: setup.pluginBuilt && setup.abiMatch && !setup.loadedIsIi && !setup.busy
                    implicitHeight: 34
                    implicitWidth: loadBtnRow.implicitWidth + 24
                    buttonRadius: Appearance.rounding.full
                    colBackground: Appearance.colors.colSecondaryContainer
                    colBackgroundHover: Appearance.colors.colSecondaryContainerHover
                    colBackgroundActive: Appearance.colors.colSecondaryContainerActive
                    onClicked: setup.loadPlugin()
                    contentItem: RowLayout {
                        id: loadBtnRow
                        anchors.centerIn: parent
                        spacing: 6
                        MaterialSymbol { text: "play_arrow"; iconSize: 16; color: Appearance.colors.colOnSecondaryContainer }
                        StyledText { text: Translation.tr("Activate"); font.pixelSize: Appearance.font.pixelSize.smaller; color: Appearance.colors.colOnSecondaryContainer }
                    }
                }

                RippleButton {
                    visible: setup.loadedIsIi && !setup.busy
                    implicitHeight: 34
                    implicitWidth: unloadBtnRow.implicitWidth + 24
                    buttonRadius: Appearance.rounding.full
                    colBackground: Appearance.colors.colLayer1
                    colBackgroundHover: Appearance.colors.colLayer1Hover
                    colBackgroundActive: Appearance.colors.colLayer1Active
                    onClicked: setup.unloadPlugin()
                    contentItem: RowLayout {
                        id: unloadBtnRow
                        anchors.centerIn: parent
                        spacing: 6
                        MaterialSymbol { text: "power_settings_new"; iconSize: 16; color: Appearance.colors.colOnLayer1 }
                        StyledText { text: Translation.tr("Unload plugin"); font.pixelSize: Appearance.font.pixelSize.smaller; color: Appearance.colors.colOnLayer1 }
                    }
                }

                RippleButton {
                    visible: setup.hyprpmConflict && !setup.busy
                    implicitHeight: 34
                    implicitWidth: disableHyprpmRow.implicitWidth + 24
                    buttonRadius: Appearance.rounding.full
                    colBackground: Appearance.colors.colTertiaryContainer
                    colBackgroundHover: Appearance.colors.colTertiaryContainerHover
                    colBackgroundActive: Appearance.colors.colTertiaryContainerActive
                    onClicked: setup.disableHyprpmUpstream()
                    contentItem: RowLayout {
                        id: disableHyprpmRow
                        anchors.centerIn: parent
                        spacing: 6
                        MaterialSymbol { text: "block"; iconSize: 16; color: Appearance.colors.colOnTertiaryContainer }
                        StyledText { text: Translation.tr("Disable hyprpm upstream"); font.pixelSize: Appearance.font.pixelSize.smaller; color: Appearance.colors.colOnTertiaryContainer }
                    }
                }

                RippleButton {
                    visible: setup.buildFailed && !setup.busy
                    implicitHeight: 34
                    implicitWidth: termBtnRow.implicitWidth + 24
                    buttonRadius: Appearance.rounding.full
                    colBackground: Appearance.colors.colLayer1
                    colBackgroundHover: Appearance.colors.colLayer1Hover
                    colBackgroundActive: Appearance.colors.colLayer1Active
                    onClicked: setup.runInTerminal(["--build-and-activate"])
                    contentItem: RowLayout {
                        id: termBtnRow
                        anchors.centerIn: parent
                        spacing: 6
                        MaterialSymbol { text: "terminal"; iconSize: 16; color: Appearance.colors.colOnLayer1 }
                        StyledText { text: Translation.tr("Build in terminal"); font.pixelSize: Appearance.font.pixelSize.smaller; color: Appearance.colors.colOnLayer1 }
                    }
                }
            }
        }
    }

    // ── Diagnosis: what keeps the glass from showing, with its fix ──────────
    AppSettingsSection {
        visible: setup.problems.length > 0 || setup.buildFailed
        title: Translation.tr("What is wrong")
        symbol: "troubleshoot"

        Repeater {
            model: setup.problems
            delegate: AppSettingRow {
                id: problemRow
                required property var modelData
                symbol: modelData.symbol
                title: modelData.title
                description: modelData.text

                RippleButton {
                    visible: problemRow.modelData.action !== ""
                    implicitHeight: 34
                    implicitWidth: fixLabel.implicitWidth + 28
                    buttonRadius: Appearance.rounding.full
                    colBackground: Appearance.colors.colPrimary
                    colBackgroundHover: Appearance.colors.colPrimaryHover
                    colBackgroundActive: Appearance.colors.colPrimaryActive
                    onClicked: setup.fixProblem(problemRow.modelData.id)
                    contentItem: Item {
                        StyledText {
                            id: fixLabel
                            anchors.centerIn: parent
                            text: problemRow.modelData.action
                            font.pixelSize: Appearance.font.pixelSize.smaller
                            color: Appearance.colors.colOnPrimary
                        }
                    }
                }
            }
        }

        AppSettingRow {
            id: reportRow
            property bool copied: false
            symbol: reportRow.copied ? "check" : "content_copy"
            title: reportRow.copied ? Translation.tr("Diagnosis copied") : Translation.tr("Copy diagnosis")
            description: Translation.tr("Versions and plugin state as text, to paste when asking for help")
            clickable: true
            onClicked: {
                Quickshell.clipboardText = setup.reportText();
                reportRow.copied = true;
                copiedTimer.restart();
            }
            Timer {
                id: copiedTimer
                interval: 2000
                onTriggered: reportRow.copied = false
            }
        }
    }

    // ── Master Enable Toggle ────────────────────────────────────────────────
    AppToggleRow {
        symbol: "auto_awesome"
        title: Translation.tr("Enable Liquid Glass")
        checked: sectionRoot.liquidGlass.enable
        onToggled: value => sectionRoot.liquidGlass.enable = value
        description: Translation.tr("Applies Liquid Glass to shell panels, Connect mode, sidebars, popups and selected windows. Turning this off restores native Hyprland blur.")
    }

    WindowsTuner {
        visible: sectionRoot.liquidGlass.enable
        target: sectionRoot.liquidGlass
        fields: [
            { key: "frost", label: Translation.tr("Frost"), max: 200, factor: 100, divisor: 100, decimals: 2,
              hint: Translation.tr("Softens the background behind the glass.") },
            { key: "refraction", label: Translation.tr("Refraction"), max: 600, factor: 100, divisor: 100, decimals: 2,
              hint: Translation.tr("Bends the background along the glass edge.") },
            { key: "depth", label: Translation.tr("Depth"), max: 100, factor: 100, unit: "%",
              hint: Translation.tr("How far the lens reaches inward from the edge.") },
            { key: "dispersion", label: Translation.tr("Dispersion"), max: 100, factor: 100, unit: "%",
              hint: Translation.tr("How much the glass separates colors near the edge.") },
            { key: "splay", label: Translation.tr("Splay"), max: 100, factor: 100, unit: "%",
              hint: Translation.tr("How far the directional light spreads along the edge. 0% turns it off.") },
            { key: "edgeLight", label: Translation.tr("Refracted light border"), max: 100, factor: 100, unit: "%",
              hint: Translation.tr("Squeezes the background into a bright border around the glass. 0% turns it off.") }
        ]
    }

    AppToggleRow {
        symbol: "apps"
        title: Translation.tr("Apply to shell apps & Settings")
        visible: sectionRoot.liquidGlass.enable
        checked: sectionRoot.liquidGlass.applyToShellApps
        onToggled: value => sectionRoot.liquidGlass.applyToShellApps = value
        help: Translation.tr("Applies Liquid Glass to Settings, Notes, Calendar, Files, Email and other standalone shell windows (excluding tooltips and menus).")
    }

    ColumnLayout {
        Layout.fillWidth: true
        Layout.topMargin: 4
        spacing: 8
        enabled: sectionRoot.liquidGlass?.enable ?? false

        StyledText {
            Layout.fillWidth: true
            text: Translation.tr("Custom app windows")
            font.pixelSize: Appearance.font.pixelSize.normal
            font.weight: Font.Medium
            color: Appearance.colors.colOnLayer1
        }

        StyledText {
            Layout.fillWidth: true
            wrapMode: Text.WordWrap
            text: Translation.tr("Add transparent app window classes (e.g. zen, kitty, code, or wildcards like zen*). Apps must have transparency enabled so the glass backdrop shows through.")
            font.pixelSize: Appearance.font.pixelSize.smaller
            color: Appearance.colors.colSubtext
        }

        RowLayout {
            Layout.fillWidth: true
            spacing: 8

            MaterialTextField {
                id: classInput
                Layout.fillWidth: true
                placeholderText: Translation.tr("Window class (e.g. zen, kitty, code)")
                font.family: Appearance.font.family.monospace
                error: text.trim().length > 0 && !sectionRoot.isValidClassPattern(text.trim())
                onAccepted: {
                    if (sectionRoot.addClass(text))
                        text = "";
                }
            }

            RippleButton {
                implicitHeight: 40
                implicitWidth: addClassRow.implicitWidth + 24
                buttonRadius: Appearance.rounding.normal
                enabled: sectionRoot.isValidClassPattern(classInput.text.trim()) && !sectionRoot.hasClass(classInput.text.trim())
                colBackground: Appearance.colors.colPrimary
                colBackgroundHover: Appearance.colors.colPrimaryHover
                colBackgroundActive: Appearance.colors.colPrimaryActive
                onClicked: {
                    if (sectionRoot.addClass(classInput.text))
                        classInput.text = "";
                }
                contentItem: RowLayout {
                    id: addClassRow
                    anchors.centerIn: parent
                    spacing: 4
                    MaterialSymbol { text: "add"; iconSize: 18; color: Appearance.colors.colOnPrimary }
                    StyledText { text: Translation.tr("Add"); font.pixelSize: Appearance.font.pixelSize.smaller; color: Appearance.colors.colOnPrimary }
                }
            }
        }

        // Active custom app chips
        Flow {
            visible: sectionRoot.savedClasses.length > 0
            Layout.fillWidth: true
            spacing: 6

            Repeater {
                model: sectionRoot.savedClasses
                delegate: RippleButton {
                    required property string modelData
                    implicitHeight: 30
                    implicitWidth: chipRow.implicitWidth + 18
                    buttonRadius: Appearance.rounding.full
                    colBackground: Appearance.colors.colPrimaryContainer
                    colBackgroundHover: Appearance.colors.colPrimaryContainerHover
                    colBackgroundActive: Appearance.colors.colPrimaryContainerActive
                    onClicked: sectionRoot.removeClass(modelData)
                    contentItem: RowLayout {
                        id: chipRow
                        anchors.centerIn: parent
                        spacing: 6
                        StyledText {
                            text: modelData
                            font.family: Appearance.font.family.monospace
                            font.pixelSize: Appearance.font.pixelSize.smaller
                            color: Appearance.colors.colOnPrimaryContainer
                        }
                        MaterialSymbol {
                            text: "close"
                            iconSize: 14
                            color: Appearance.colors.colOnPrimaryContainer
                        }
                    }
                }
            }
        }

        // Quick-add chips from currently open Hyprland windows
        ColumnLayout {
            visible: sectionRoot.openWindowSuggestions.length > 0
            Layout.fillWidth: true
            spacing: 4

            StyledText {
                text: Translation.tr("Open windows (click to add)")
                font.pixelSize: Appearance.font.pixelSize.smaller
                color: Appearance.colors.colSubtext
            }

            Flow {
                Layout.fillWidth: true
                spacing: 6

                Repeater {
                    model: sectionRoot.openWindowSuggestions
                    delegate: RippleButton {
                        required property string modelData
                        implicitHeight: 28
                        implicitWidth: openChipRow.implicitWidth + 16
                        buttonRadius: Appearance.rounding.full
                        colBackground: Appearance.colors.colLayer2
                        colBackgroundHover: Appearance.colors.colLayer2Hover
                        colBackgroundActive: Appearance.colors.colLayer2Active
                        onClicked: sectionRoot.addClass(modelData)
                        contentItem: RowLayout {
                            id: openChipRow
                            anchors.centerIn: parent
                            spacing: 4
                            MaterialSymbol {
                                text: "add"
                                iconSize: 14
                                color: Appearance.colors.colSubtext
                            }
                            StyledText {
                                text: modelData
                                font.family: Appearance.font.family.monospace
                                font.pixelSize: Appearance.font.pixelSize.smaller
                                color: Appearance.colors.colOnLayer2
                            }
                        }
                    }
                }
            }
        }
    }
}
