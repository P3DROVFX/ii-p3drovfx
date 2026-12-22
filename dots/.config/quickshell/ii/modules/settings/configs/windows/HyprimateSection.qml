import QtQuick
import QtQuick.Controls
import QtQuick.Layouts
import qs.services
import qs.modules.common
import qs.modules.common.widgets

ColumnLayout {
    id: sectionRoot
    spacing: 12
    Layout.fillWidth: true

    readonly property var hyprimate: Config.options.appearance.hyprimate

    function resetDefaults(): void {
        const h = sectionRoot.hyprimate;
        h.showExperimental = false;
        h.windowStyle = "swarm";
        h.openEnabled = true;
        h.closeEnabled = true;
        h.movementEnabled = false;
        h.workspaceMovement = false;
        h.duringWorkspaceSwitch = false;

        h.swarmSprite = "spider";
        h.swarmOpenDuration = 450;
        h.swarmCloseDuration = 450;
        h.swarmCount = 250;
        h.swarmSpeed = 2600;
        h.swarmStagger = 0.25;
        h.swarmCohesion = 0.5;
        h.swarmSeparation = 0.5;
        h.swarmAgility = 0.5;
        h.swarmSettling = 0.5;
        h.swarmWander = 0.5;
        h.swarmVariation = 0.5;

        h.liquidStrength = 0.65;
        h.liquidViscosity = 0.75;
        h.liquidElasticity = 0.5;
        h.liquidMomentum = 0.5;

        h.clothOpenDuration = 900;
        h.clothCloseDuration = 900;
        h.clothStrength = 0.65;
        h.clothFlutter = 0.5;
        h.clothShading = 0.7;
        h.clothShine = 0.0;
        h.clothGravity = 1.0;

        h.paperMoveStyle = "flutter";
        h.paperQuality = "adaptive";
        h.paperStiffness = 0.75;
        h.paperCrumpliness = 0.6;
        h.paperFoldDensity = 0.55;
        h.paperShading = 0.7;

        h.bubbleShape = "pillow";
        h.bubbleCount = 140;
        h.bubbleStrength = 0.65;
        h.bubbleMicrobubbles = 0.5;
        h.bubbleTrail = 0.5;
        h.bubbleTransparency = 0.88;

        h.smokeStrength = 0.85;
        h.smokeTurbulence = 0.65;
        h.smokeTrail = 0.65;
        h.smokeDensity = 1.0;

        h.burnOpenDuration = 750;
        h.burnCloseDuration = 1050;
        h.burnVariation = 0.85;
        h.burnClosingStyle = "curl";
        h.burnDebrisDirection = "natural";
        h.burnEmberDensity = 0.65;
        h.burnFragmentDensity = 0.55;
        h.burnWindStrength = 100;
        h.burnGravityStrength = 300;

        h.constructionMoveVariant = "crew_carry";
        h.constructionWorkerSize = 1.0;

        h.workspaceEnabled = false;
        h.workspaceStyle = "rotation";

        h.planetLayout = "focused";
        h.planetWindowMode = "surface";
        h.planetOverlayMode = "fade";
        h.planetDuration = 800;
        h.planetSize = 1.0;
        h.planetSeparation = 4.0;
        h.planetStars = true;
        h.planetClouds = true;
        h.planetAtmosphere = true;
        h.planetLighting = true;

        h.cubeVariant = "solid";
        h.cubeDuration = 600;
        h.cubeZoom = 0.25;
        h.cubeTilt = 0.0;

        h.rotationGapFill = "still";
        h.rotationDuration = 600;
        h.rotationGapBlur = 0.0;
        h.rotationKeepOverlaysStatic = false;

        h.lavaVariant = "crust_plates";
        h.lavaWindowBehavior = "melt_with_workspace";
        h.lavaViscosity = 0.72;
        h.lavaCoolingRate = 0.8;
        h.lavaCrustAmount = 0.68;
        h.lavaGlowIntensity = 0.55;
    }

    HyprimateSetup {
        id: setup
        active: true
    }

    // ── Plugin Status & Lifecycle Card ─────────────────────────────────────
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
                    color: setup.pluginLoaded && !setup.needsRebuild
                        ? Appearance.colors.colPrimaryContainer
                        : Appearance.colors.colSecondaryContainer

                    MaterialSymbol {
                        anchors.centerIn: parent
                        iconSize: 19
                        text: setup.busy ? "progress_activity"
                            : (setup.pluginLoaded ? "check_circle" : "build")
                        color: setup.pluginLoaded && !setup.needsRebuild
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
                                return Translation.tr("Checking Hyprimate plugin…");
                            if (setup.building)
                                return Translation.tr("Building Hyprimate plugin…");
                            if (setup.pluginLoaded)
                                return Translation.tr("Hyprimate %1 active").arg(setup.loadedVersion || "0.1.0");
                            if (setup.pluginBuilt && !setup.abiMatch)
                                return Translation.tr("Rebuild required for Hyprland %1").arg(setup.hyprlandVersion);
                            if (setup.pluginBuilt)
                                return Translation.tr("Hyprimate installed (inactive)");
                            return Translation.tr("Hyprimate plugin not built yet");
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
                                    ? Translation.tr("Action failed: %1").arg(setup.buildLine)
                                    : Translation.tr("Build failed. Try running in a terminal to see the full output.");
                            if (setup.buildStatus === null)
                                return Translation.tr("Inspecting Hyprland ABI and plugin state.");
                            if (setup.compatError.length > 0)
                                return setup.compatError;
                            if (!setup.depsReady)
                                return Translation.tr("Missing build dependencies: %1").arg(setup.missingDeps.join(", "));
                            if (setup.pluginBuilt && !setup.abiMatch)
                                return Translation.tr("Hyprland was updated since the last build. Rebuild locally to match the current compositor ABI.");
                            if (setup.pluginLoaded && !sectionRoot.hyprimate.enable && !sectionRoot.hyprimate.workspaceEnabled)
                                return Translation.tr("Plugin loaded. Turn on Window animations or Workspace transitions below to apply effects.");
                            if (setup.pluginLoaded)
                                return Translation.tr("GPU/WASM physics and transitions running on Hyprland %1.").arg(setup.hyprlandVersion || "0.57");
                            if (setup.pluginBuilt)
                                return Translation.tr("Built for Hyprland %1. Activate to load it into the running compositor.").arg(setup.hyprlandVersion);
                            return Translation.tr("Compiles Hyprimate locally for Hyprland %1 into ~/.local.").arg(setup.hyprlandVersion || "0.57+");
                        }
                    }
                }
            }

            StyledProgressBar {
                visible: setup.building
                Layout.fillWidth: true
                value: setup.buildProgress
            }

            NoticeBox {
                visible: setup.hyprpmConflict
                Layout.fillWidth: true
                materialIcon: "warning"
                text: Translation.tr("Hyprimate is also enabled in hyprpm. Disable it there so Hyprland does not load two copies on next login.")
            }

            NoticeBox {
                visible: setup.buildStatus !== null && !setup.pluginLoaded && !setup.building
                    && (sectionRoot.hyprimate.enable || sectionRoot.hyprimate.workspaceEnabled)
                Layout.fillWidth: true
                materialIcon: "info"
                text: Translation.tr("Hyprimate animations are turned on, but the plugin is not loaded yet. Click Build & activate or Activate above.")
            }

            Flow {
                Layout.fillWidth: true
                spacing: 8

                RippleButton {
                    visible: !setup.depsReady && setup.installCommand.length > 0 && !setup.busy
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
                    visible: setup.pluginBuilt && setup.abiMatch && !setup.pluginLoaded && !setup.busy
                    implicitHeight: 34
                    implicitWidth: loadBtnRow.implicitWidth + 24
                    buttonRadius: Appearance.rounding.full
                    colBackground: Appearance.colors.colPrimary
                    colBackgroundHover: Appearance.colors.colPrimaryHover
                    colBackgroundActive: Appearance.colors.colPrimaryActive
                    onClicked: setup.loadPlugin()
                    contentItem: RowLayout {
                        id: loadBtnRow
                        anchors.centerIn: parent
                        spacing: 6
                        MaterialSymbol { text: "play_arrow"; iconSize: 16; color: Appearance.colors.colOnPrimary }
                        StyledText { text: Translation.tr("Activate"); font.pixelSize: Appearance.font.pixelSize.smaller; color: Appearance.colors.colOnPrimary }
                    }
                }

                RippleButton {
                    visible: !setup.busy
                    enabled: setup.depsReady
                    implicitHeight: 34
                    implicitWidth: buildBtnRow.implicitWidth + 24
                    buttonRadius: Appearance.rounding.full
                    colBackground: (!setup.pluginBuilt || setup.needsRebuild)
                        ? Appearance.colors.colPrimary
                        : Appearance.colors.colSecondaryContainer
                    colBackgroundHover: (!setup.pluginBuilt || setup.needsRebuild)
                        ? Appearance.colors.colPrimaryHover
                        : Appearance.colors.colSecondaryContainerHover
                    colBackgroundActive: (!setup.pluginBuilt || setup.needsRebuild)
                        ? Appearance.colors.colPrimaryActive
                        : Appearance.colors.colSecondaryContainerActive
                    onClicked: setup.rebuildAndActivate()
                    contentItem: RowLayout {
                        id: buildBtnRow
                        anchors.centerIn: parent
                        spacing: 6
                        MaterialSymbol {
                            text: setup.pluginBuilt ? "refresh" : "build"
                            iconSize: 16
                            color: (!setup.pluginBuilt || setup.needsRebuild)
                                ? Appearance.colors.colOnPrimary
                                : Appearance.colors.colOnSecondaryContainer
                        }
                        StyledText {
                            text: setup.pluginBuilt
                                ? Translation.tr("Rebuild & reload")
                                : Translation.tr("Build & activate")
                            font.pixelSize: Appearance.font.pixelSize.smaller
                            color: (!setup.pluginBuilt || setup.needsRebuild)
                                ? Appearance.colors.colOnPrimary
                                : Appearance.colors.colOnSecondaryContainer
                        }
                    }
                }

                RippleButton {
                    visible: setup.pluginLoaded && !setup.busy
                    implicitHeight: 34
                    implicitWidth: unloadBtnRow.implicitWidth + 24
                    buttonRadius: Appearance.rounding.full
                    colBackground: Appearance.colors.colLayer2
                    colBackgroundHover: Appearance.colors.colLayer2Hover
                    colBackgroundActive: Appearance.colors.colLayer2Active
                    onClicked: setup.unloadPlugin()
                    contentItem: RowLayout {
                        id: unloadBtnRow
                        anchors.centerIn: parent
                        spacing: 6
                        MaterialSymbol { text: "power_settings_new"; iconSize: 16; color: Appearance.colors.colOnLayer2 }
                        StyledText { text: Translation.tr("Unload plugin"); font.pixelSize: Appearance.font.pixelSize.smaller; color: Appearance.colors.colOnLayer2 }
                    }
                }

                RippleButton {
                    visible: setup.hyprpmConflict && !setup.busy
                    implicitHeight: 34
                    implicitWidth: hyprpmBtnRow.implicitWidth + 24
                    buttonRadius: Appearance.rounding.full
                    colBackground: Appearance.colors.colLayer2
                    colBackgroundHover: Appearance.colors.colLayer2Hover
                    colBackgroundActive: Appearance.colors.colLayer2Active
                    onClicked: setup.disableHyprpmUpstream()
                    contentItem: RowLayout {
                        id: hyprpmBtnRow
                        anchors.centerIn: parent
                        spacing: 6
                        MaterialSymbol { text: "link_off"; iconSize: 16; color: Appearance.colors.colOnLayer2 }
                        StyledText { text: Translation.tr("Disable in hyprpm"); font.pixelSize: Appearance.font.pixelSize.smaller; color: Appearance.colors.colOnLayer2 }
                    }
                }

                RippleButton {
                    visible: setup.buildFailed && !setup.busy
                    implicitHeight: 34
                    implicitWidth: termBtnRow.implicitWidth + 24
                    buttonRadius: Appearance.rounding.full
                    colBackground: Appearance.colors.colLayer2
                    colBackgroundHover: Appearance.colors.colLayer2Hover
                    colBackgroundActive: Appearance.colors.colLayer2Active
                    onClicked: setup.runInTerminal(["--build-and-activate"])
                    contentItem: RowLayout {
                        id: termBtnRow
                        anchors.centerIn: parent
                        spacing: 6
                        MaterialSymbol { text: "terminal"; iconSize: 16; color: Appearance.colors.colOnLayer2 }
                        StyledText { text: Translation.tr("Build in terminal"); font.pixelSize: Appearance.font.pixelSize.smaller; color: Appearance.colors.colOnLayer2 }
                    }
                }
            }
        }
    }

    AppSettingsSection {
        title: Translation.tr("Experimental")
        symbol: "science"

        AppToggleRow {
            symbol: "experiment"
            title: Translation.tr("Show experimental styles")
            description: Translation.tr("Reveal work-in-progress window and workspace effects (Burn, Planet Hop, Lava).")
            checked: sectionRoot.hyprimate.showExperimental ?? false
            onToggled: value => sectionRoot.hyprimate.showExperimental = value
        }
    }

    // ── Window Animations ──────────────────────────────────────────────────
    AppSettingsSection {
        title: Translation.tr("Window animations")
        symbol: "fluid"

        AppToggleRow {
            symbol: "auto_awesome"
            title: Translation.tr("Enable Hyprimate window animations")
            description: Translation.tr("Applies GPU/WASM deformation when windows open, move, resize, and close.")
            checked: sectionRoot.hyprimate.enable
            onToggled: value => sectionRoot.hyprimate.enable = value
        }
    }

    StyleGrid {
        visible: sectionRoot.hyprimate.enable
        currentValue: (!sectionRoot.hyprimate.showExperimental && sectionRoot.hyprimate.windowStyle === "burn")
            ? "swarm" : sectionRoot.hyprimate.windowStyle
        onSelected: value => sectionRoot.hyprimate.windowStyle = value
        options: {
            const base = [
                { value: "liquid", title: Translation.tr("Liquid"), icon: "water_drop", shape: MaterialShape.Shape.Flower,
                  summary: Translation.tr("Viscous water flow") },
                { value: "cloth", title: Translation.tr("Cloth"), icon: "curtains", shape: MaterialShape.Shape.Cookie7Sided,
                  summary: Translation.tr("Drape & flutter") },
                { value: "paper", title: Translation.tr("Paper"), icon: "description", shape: MaterialShape.Shape.Square,
                  summary: Translation.tr("Unfold & crumple") },
                { value: "swarm", title: Translation.tr("Swarm"), icon: "pest_control", shape: MaterialShape.Shape.Cookie12Sided,
                  summary: Translation.tr("Creatures assemble") },
                { value: "bubble", title: Translation.tr("Bubble"), icon: "bubble_chart", shape: MaterialShape.Shape.Circle,
                  summary: Translation.tr("Soap bubble & burst") },
                { value: "smoke", title: Translation.tr("Smoke"), icon: "air", shape: MaterialShape.Shape.Cookie9Sided,
                  summary: Translation.tr("Drifting wisps") },
                { value: "construction", title: Translation.tr("Construction"), icon: "construction", shape: MaterialShape.Shape.Cookie4Sided,
                  summary: Translation.tr("Tiny crew builds") }
            ];
            if (sectionRoot.hyprimate.showExperimental) {
                base.push({ value: "burn", title: Translation.tr("Burn"), icon: "local_fire_department", shape: MaterialShape.Shape.Pill,
                    summary: Translation.tr("Burns away (WIP)") });
            }
            return base;
        }
    }

    AppSettingsSection {
        visible: sectionRoot.hyprimate.enable
        title: Translation.tr("Window phases")
        symbol: "tune"

        AppToggleRow {
            symbol: "open_in_new"
            title: Translation.tr("Opening animation")
            checked: sectionRoot.hyprimate.openEnabled
            onToggled: value => sectionRoot.hyprimate.openEnabled = value
        }
        NoticeBox {
            visible: sectionRoot.hyprimate.enable && sectionRoot.hyprimate.openEnabled
                && ((Config.options.appearance.appLaunchAnimation?.enable ?? true) === false
                    || (Config.options.appearance.appLaunchAnimation?.style ?? "scale") === "slide")
            Layout.fillWidth: true
            materialIcon: "info"
            text: (Config.options.appearance.appLaunchAnimation?.enable ?? true) === false
                ? Translation.tr("Window animations are Off in Settings -> Windows -> Window Animations, so Hyprimate opening physics stay inactive until Scale is turned on.")
                : Translation.tr("Hyprimate opening animations override Window Animations -> Slide with Popin while active.")
        }
        AppToggleRow {
            symbol: "close"
            title: Translation.tr("Closing animation")
            checked: sectionRoot.hyprimate.closeEnabled
            onToggled: value => sectionRoot.hyprimate.closeEnabled = value
        }
        AppToggleRow {
            symbol: "drag_pan"
            title: Translation.tr("Drag & move physics")
            checked: sectionRoot.hyprimate.movementEnabled
            onToggled: value => sectionRoot.hyprimate.movementEnabled = value
        }
        AppToggleRow {
            symbol: "swap_horiz"
            title: Translation.tr("React to workspace slides")
            visible: sectionRoot.hyprimate.movementEnabled
            checked: sectionRoot.hyprimate.workspaceMovement
            onToggled: value => sectionRoot.hyprimate.workspaceMovement = value
        }
        AppToggleRow {
            symbol: "layers"
            title: Translation.tr("Animate windows during workspace switch")
            description: Translation.tr("Keep off when using 3D workspace transitions so window effects do not overlap.")
            checked: sectionRoot.hyprimate.duringWorkspaceSwitch
            onToggled: value => sectionRoot.hyprimate.duringWorkspaceSwitch = value
        }
    }

    // ── Style-Specific Window Tuning ───────────────────────────────────────
    AppSettingsSection {
        visible: sectionRoot.hyprimate.enable && sectionRoot.hyprimate.windowStyle === "swarm"
        title: Translation.tr("Swarm options")
        symbol: "pest_control"

        AppChoiceRow {
            title: Translation.tr("Creature sprite")
            symbol: "cruelty_free"
            currentValue: sectionRoot.hyprimate.swarmSprite
            onSelected: value => sectionRoot.hyprimate.swarmSprite = value
            options: [
                { label: Translation.tr("Spider"), icon: "pest_control", value: "spider" },
                { label: Translation.tr("Cat"), icon: "pets", value: "cat" },
                { label: Translation.tr("Bird"), icon: "flutter_dash", value: "bird" }
            ]
        }
    }

    WindowsTuner {
        visible: sectionRoot.hyprimate.enable && sectionRoot.hyprimate.windowStyle === "swarm"
        target: sectionRoot.hyprimate
        fields: [
            { key: "swarmOpenDuration", label: Translation.tr("Open time"), min: 150, max: 3000, unit: " ms",
              hint: Translation.tr("Duration of the opening Swarm animation in milliseconds.") },
            { key: "swarmCloseDuration", label: Translation.tr("Close time"), min: 150, max: 3000, unit: " ms",
              hint: Translation.tr("Duration of the closing Swarm animation in milliseconds.") },
            { key: "swarmCount", label: Translation.tr("Creatures"), min: 1, max: 400,
              hint: Translation.tr("Number of creatures carrying each window.") },
            { key: "swarmSpeed", label: Translation.tr("Speed"), min: 100, max: 6000, unit: " px/s",
              hint: Translation.tr("Travel speed in pixels per second.") },
            { key: "swarmStagger", label: Translation.tr("Stagger"), min: 0, max: 30, factor: 10, divisor: 10, decimals: 1, unit: " s",
              hint: Translation.tr("Spread between creature arrivals and departures; high values leave less settle time.") },
            { key: "swarmCohesion", label: Translation.tr("Cohesion"), max: 100, factor: 100, unit: "%",
              hint: Translation.tr("Flock clustering toward nearby creatures (most visible during drag and move physics).") },
            { key: "swarmSeparation", label: Translation.tr("Separation"), max: 100, factor: 100, unit: "%",
              hint: Translation.tr("Personal-space repulsion keeping nearby creatures spread apart.") },
            { key: "swarmAgility", label: Translation.tr("Agility"), max: 100, factor: 100, unit: "%",
              hint: Translation.tr("How quickly creatures turn and accelerate toward their target.") },
            { key: "swarmSettling", label: Translation.tr("Settling"), max: 100, factor: 100, unit: "%",
              hint: Translation.tr("How cleanly creatures decelerate and align as they reach the window.") },
            { key: "swarmWander", label: Translation.tr("Wander"), max: 100, factor: 100, unit: "%",
              hint: Translation.tr("Organic weaving along creature paths (strongest mid-flight with higher agility or open time).") },
            { key: "swarmVariation", label: Translation.tr("Variation"), max: 100, factor: 100, unit: "%",
              hint: Translation.tr("Per-creature variation in speed and curve.") }
        ]
    }

    WindowsTuner {
        visible: sectionRoot.hyprimate.enable && sectionRoot.hyprimate.windowStyle === "liquid"
        target: sectionRoot.hyprimate
        fields: [
            { key: "liquidStrength", label: Translation.tr("Strength"), max: 150, factor: 100, divisor: 100, decimals: 2,
              hint: Translation.tr("Amount of liquid bending during motion.") },
            { key: "liquidViscosity", label: Translation.tr("Viscosity"), max: 100, factor: 100, unit: "%",
              hint: Translation.tr("How thick and cohesive the liquid feels.") },
            { key: "liquidElasticity", label: Translation.tr("Elasticity"), max: 100, factor: 100, unit: "%",
              hint: Translation.tr("How quickly the window snaps back to shape.") },
            { key: "liquidMomentum", label: Translation.tr("Momentum"), max: 100, factor: 100, unit: "%",
              hint: Translation.tr("How much overshoot remains after stopping.") }
        ]
    }

    WindowsTuner {
        visible: sectionRoot.hyprimate.enable && sectionRoot.hyprimate.windowStyle === "cloth"
        target: sectionRoot.hyprimate
        fields: [
            { key: "clothOpenDuration", label: Translation.tr("Open time"), min: 150, max: 3000, unit: " ms",
              hint: Translation.tr("Duration of the opening Cloth animation in milliseconds.") },
            { key: "clothCloseDuration", label: Translation.tr("Close time"), min: 150, max: 3000, unit: " ms",
              hint: Translation.tr("Duration of the closing Cloth animation in milliseconds.") },
            { key: "clothStrength", label: Translation.tr("Strength"), max: 150, factor: 100, divisor: 100, decimals: 2,
              hint: Translation.tr("How much the curtain bends while moving.") },
            { key: "clothFlutter", label: Translation.tr("Flutter"), max: 100, factor: 100, unit: "%",
              hint: Translation.tr("Strength of wind gusts rippling through the cloth.") },
            { key: "clothShading", label: Translation.tr("Shading"), max: 100, factor: 100, unit: "%",
              hint: Translation.tr("Light and shadow depth across folds.") },
            { key: "clothShine", label: Translation.tr("Shine"), max: 100, factor: 100, unit: "%",
              hint: Translation.tr("Specular highlights on the fabric folds.") },
            { key: "clothGravity", label: Translation.tr("Gravity"), max: 300, factor: 100, divisor: 100, decimals: 2,
              hint: Translation.tr("Downward pull on the hanging curtain.") }
        ]
    }

    AppSettingsSection {
        visible: sectionRoot.hyprimate.enable && sectionRoot.hyprimate.windowStyle === "paper"
        title: Translation.tr("Paper options")
        symbol: "description"

        AppChoiceRow {
            title: Translation.tr("Move style")
            symbol: "air"
            currentValue: sectionRoot.hyprimate.paperMoveStyle
            onSelected: value => sectionRoot.hyprimate.paperMoveStyle = value
            options: [
                { label: Translation.tr("Flutter"), value: "flutter" },
                { label: Translation.tr("Glide"), value: "glide" }
            ]
        }
        AppChoiceRow {
            title: Translation.tr("Crumple detail")
            symbol: "high_quality"
            currentValue: sectionRoot.hyprimate.paperQuality
            onSelected: value => sectionRoot.hyprimate.paperQuality = value
            options: [
                { label: Translation.tr("Adaptive"), value: "adaptive" },
                { label: Translation.tr("Low"), value: "low" },
                { label: Translation.tr("Medium"), value: "medium" },
                { label: Translation.tr("High"), value: "high" }
            ]
        }
    }

    WindowsTuner {
        visible: sectionRoot.hyprimate.enable && sectionRoot.hyprimate.windowStyle === "paper"
        target: sectionRoot.hyprimate
        fields: [
            { key: "paperStiffness", label: Translation.tr("Stiffness"), max: 100, factor: 100, unit: "%",
              hint: Translation.tr("Resistance to bending while moving or resizing.") },
            { key: "paperCrumpliness", label: Translation.tr("Crumpliness"), max: 100, factor: 100, unit: "%",
              hint: Translation.tr("How tightly the sheet folds into a paper ball.") },
            { key: "paperFoldDensity", label: Translation.tr("Fold density"), max: 100, factor: 100, unit: "%",
              hint: Translation.tr("Spacing between creases.") },
            { key: "paperShading", label: Translation.tr("Shading"), max: 100, factor: 100, unit: "%",
              hint: Translation.tr("Strength of fold lighting and shadows.") }
        ]
    }

    AppSettingsSection {
        visible: sectionRoot.hyprimate.enable && sectionRoot.hyprimate.windowStyle === "bubble"
        title: Translation.tr("Bubble options")
        symbol: "bubble_chart"

        AppChoiceRow {
            title: Translation.tr("Moving shape")
            symbol: "circle"
            currentValue: sectionRoot.hyprimate.bubbleShape
            onSelected: value => sectionRoot.hyprimate.bubbleShape = value
            options: [
                { label: Translation.tr("Pillow"), value: "pillow" },
                { label: Translation.tr("Ellipse"), value: "ellipse" },
                { label: Translation.tr("Circle"), value: "circle" }
            ]
        }
    }

    WindowsTuner {
        visible: sectionRoot.hyprimate.enable && sectionRoot.hyprimate.windowStyle === "bubble"
        target: sectionRoot.hyprimate
        fields: [
            { key: "bubbleCount", label: Translation.tr("Foam count"), max: 160,
              hint: Translation.tr("Maximum small bubbles visible while opening.") },
            { key: "bubbleStrength", label: Translation.tr("Wobble"), max: 150, factor: 100, divisor: 100, decimals: 2,
              hint: Translation.tr("How strongly the soap film ripples and lags.") },
            { key: "bubbleMicrobubbles", label: Translation.tr("Microbubbles"), max: 100, factor: 100, unit: "%",
              hint: Translation.tr("Rate of trailing microbubbles during movement.") },
            { key: "bubbleTrail", label: Translation.tr("Film trail"), max: 100, factor: 100, unit: "%",
              hint: Translation.tr("Length of soap film trailing fast drags.") },
            { key: "bubbleTransparency", label: Translation.tr("Transparency"), max: 100, factor: 100, unit: "%",
              hint: Translation.tr("How see-through the window turns in bubble form.") }
        ]
    }

    WindowsTuner {
        visible: sectionRoot.hyprimate.enable && sectionRoot.hyprimate.windowStyle === "smoke"
        target: sectionRoot.hyprimate
        fields: [
            { key: "smokeStrength", label: Translation.tr("Strength"), max: 150, factor: 100, divisor: 100, decimals: 2,
              hint: Translation.tr("How readily a moving window unravels into smoke.") },
            { key: "smokeTurbulence", label: Translation.tr("Turbulence"), max: 100, factor: 100, unit: "%",
              hint: Translation.tr("Strength of rolling folds and curling wisps.") },
            { key: "smokeTrail", label: Translation.tr("Trail"), max: 100, factor: 100, unit: "%",
              hint: Translation.tr("Amount of window-tinted smoke left behind.") },
            { key: "smokeDensity", label: Translation.tr("Density"), min: 25, max: 200, factor: 100, divisor: 100, decimals: 2,
              hint: Translation.tr("Thickness of the smoke body.") }
        ]
    }

    AppSettingsSection {
        visible: sectionRoot.hyprimate.enable && sectionRoot.hyprimate.showExperimental && sectionRoot.hyprimate.windowStyle === "burn"
        title: Translation.tr("Burn options")
        symbol: "local_fire_department"

        AppChoiceRow {
            title: Translation.tr("Closing style")
            symbol: "whatshot"
            currentValue: sectionRoot.hyprimate.burnClosingStyle
            onSelected: value => sectionRoot.hyprimate.burnClosingStyle = value
            options: [
                { label: Translation.tr("Curl"), value: "curl" },
                { label: Translation.tr("Consume"), value: "consume" }
            ]
        }
        AppChoiceRow {
            title: Translation.tr("Debris direction")
            symbol: "air"
            currentValue: sectionRoot.hyprimate.burnDebrisDirection
            onSelected: value => sectionRoot.hyprimate.burnDebrisDirection = value
            options: [
                { label: Translation.tr("Natural"), value: "natural" },
                { label: Translation.tr("Fall"), value: "fall" },
                { label: Translation.tr("Rise"), value: "rise" },
                { label: Translation.tr("Wind"), value: "wind" }
            ]
        }
    }

    WindowsTuner {
        visible: sectionRoot.hyprimate.enable && sectionRoot.hyprimate.showExperimental && sectionRoot.hyprimate.windowStyle === "burn"
        target: sectionRoot.hyprimate
        fields: [
            { key: "burnOpenDuration", label: Translation.tr("Open time"), min: 150, max: 3000, unit: " ms",
              hint: Translation.tr("Duration of the opening Burn animation in milliseconds.") },
            { key: "burnCloseDuration", label: Translation.tr("Close time"), min: 150, max: 3000, unit: " ms",
              hint: Translation.tr("Duration of the closing Burn animation in milliseconds.") },
            { key: "burnVariation", label: Translation.tr("Asymmetry"), max: 100, factor: 100, unit: "%",
              hint: Translation.tr("How much one side burns faster than the other and varies between windows.") },
            { key: "burnEmberDensity", label: Translation.tr("Embers"), max: 100, factor: 100, unit: "%",
              hint: Translation.tr("Amount of glowing embers.") },
            { key: "burnFragmentDensity", label: Translation.tr("Fragments"), max: 100, factor: 100, unit: "%",
              hint: Translation.tr("Number of charred pieces breaking away.") },
            { key: "burnWindStrength", label: Translation.tr("Wind"), max: 1000, unit: " px/s",
              hint: Translation.tr("Horizontal wind carrying ash and debris.") },
            { key: "burnGravityStrength", label: Translation.tr("Gravity"), max: 1800, unit: " px/s²",
              hint: Translation.tr("Downward pull on ash and debris.") }
        ]
    }

    AppSettingsSection {
        visible: sectionRoot.hyprimate.enable && sectionRoot.hyprimate.windowStyle === "construction"
        title: Translation.tr("Construction options")
        symbol: "construction"

        AppChoiceRow {
            title: Translation.tr("Move mode")
            symbol: "engineering"
            currentValue: sectionRoot.hyprimate.constructionMoveVariant
            onSelected: value => sectionRoot.hyprimate.constructionMoveVariant = value
            options: [
                { label: Translation.tr("Crew carry"), value: "crew_carry" },
                { label: Translation.tr("Crane"), value: "crane" },
                { label: Translation.tr("Piece by piece"), value: "piece_by_piece" },
                { label: Translation.tr("Native"), value: "native" }
            ]
        }
    }

    WindowsTuner {
        visible: sectionRoot.hyprimate.enable && sectionRoot.hyprimate.windowStyle === "construction"
        target: sectionRoot.hyprimate
        fields: [
            { key: "constructionWorkerSize", label: Translation.tr("Worker size"), max: 20, factor: 10, divisor: 10, decimals: 1,
              hint: Translation.tr("Scale of the construction crew relative to the window.") }
        ]
    }

    // ── Workspace Transitions ──────────────────────────────────────────────
    AppSettingsSection {
        Layout.topMargin: 4
        title: Translation.tr("Workspace transitions")
        symbol: "public"

        AppToggleRow {
            symbol: "view_in_ar"
            title: Translation.tr("Enable Hyprimate workspace transitions")
            description: Translation.tr("Replaces standard workspace slides with 3D GPU transitions.")
            checked: sectionRoot.hyprimate.workspaceEnabled
            onToggled: value => sectionRoot.hyprimate.workspaceEnabled = value
        }
    }

    StyleGrid {
        visible: sectionRoot.hyprimate.workspaceEnabled
        currentValue: (!sectionRoot.hyprimate.showExperimental
            && (sectionRoot.hyprimate.workspaceStyle === "planet_hop" || sectionRoot.hyprimate.workspaceStyle === "lava"))
            ? "rotation" : sectionRoot.hyprimate.workspaceStyle
        onSelected: value => sectionRoot.hyprimate.workspaceStyle = value
        options: {
            const base = [
                { value: "rotation", title: Translation.tr("Rotation"), icon: "rotate_right", shape: MaterialShape.Shape.Circle,
                  summary: Translation.tr("Wheel spin") },
                { value: "cube", title: Translation.tr("Cube"), icon: "deployed_code", shape: MaterialShape.Shape.Square,
                  summary: Translation.tr("3D cube or room") }
            ];
            if (sectionRoot.hyprimate.showExperimental) {
                base.push(
                    { value: "planet_hop", title: Translation.tr("Planet Hop"), icon: "public", shape: MaterialShape.Shape.Cookie12Sided,
                      summary: Translation.tr("Fly between worlds") },
                    { value: "lava", title: Translation.tr("Lava"), icon: "volcano", shape: MaterialShape.Shape.Flower,
                      summary: Translation.tr("Molten crust (WIP)") }
                );
            }
            return base;
        }
    }

    // Planet Hop options
    AppSettingsSection {
        visible: sectionRoot.hyprimate.workspaceEnabled && sectionRoot.hyprimate.showExperimental && sectionRoot.hyprimate.workspaceStyle === "planet_hop"
        title: Translation.tr("Planet Hop scene")
        symbol: "public"

        AppChoiceRow {
            title: Translation.tr("Planet layout")
            symbol: "orbit"
            currentValue: sectionRoot.hyprimate.planetLayout
            onSelected: value => sectionRoot.hyprimate.planetLayout = value
            options: [
                { label: Translation.tr("Focused"), value: "focused" },
                { label: Translation.tr("Monitor"), value: "monitor" },
                { label: Translation.tr("All"), value: "all" },
                { label: Translation.tr("Solar system"), value: "solar_system" }
            ]
        }
        AppChoiceRow {
            title: Translation.tr("Window mode")
            symbol: "web_asset"
            currentValue: sectionRoot.hyprimate.planetWindowMode
            onSelected: value => sectionRoot.hyprimate.planetWindowMode = value
            options: [
                { label: Translation.tr("Surface"), value: "surface" },
                { label: Translation.tr("Floating"), value: "floating" },
                { label: Translation.tr("Fade"), value: "fade" }
            ]
        }
        AppChoiceRow {
            title: Translation.tr("Shell overlays")
            symbol: "layers"
            currentValue: sectionRoot.hyprimate.planetOverlayMode
            onSelected: value => sectionRoot.hyprimate.planetOverlayMode = value
            options: [
                { label: Translation.tr("Fade"), value: "fade" },
                { label: Translation.tr("HUD"), value: "hud" },
                { label: Translation.tr("World"), value: "world" }
            ]
        }
        AppToggleRow {
            symbol: "star"
            title: Translation.tr("Background stars")
            checked: sectionRoot.hyprimate.planetStars
            onToggled: value => sectionRoot.hyprimate.planetStars = value
        }
        AppToggleRow {
            symbol: "cloud"
            title: Translation.tr("Cloud layer")
            checked: sectionRoot.hyprimate.planetClouds
            onToggled: value => sectionRoot.hyprimate.planetClouds = value
        }
        AppToggleRow {
            symbol: "blur_circular"
            title: Translation.tr("Atmosphere glow")
            checked: sectionRoot.hyprimate.planetAtmosphere
            onToggled: value => sectionRoot.hyprimate.planetAtmosphere = value
        }
        AppToggleRow {
            symbol: "light_mode"
            title: Translation.tr("Directional sunlight")
            checked: sectionRoot.hyprimate.planetLighting
            onToggled: value => sectionRoot.hyprimate.planetLighting = value
        }
    }

    NoticeBox {
        Layout.fillWidth: true
        visible: sectionRoot.hyprimate.workspaceEnabled
            && sectionRoot.hyprimate.showExperimental
            && sectionRoot.hyprimate.workspaceStyle === "planet_hop"
            && sectionRoot.hyprimate.planetLayout === "focused"
            && sectionRoot.hyprimate.planetWindowMode === "floating"
        materialIcon: "info"
        text: Translation.tr("Floating windows are only supported in Monitor, All, or Solar system layouts; Focused layout automatically uses Surface mode.")
    }

    WindowsTuner {
        visible: sectionRoot.hyprimate.workspaceEnabled && sectionRoot.hyprimate.showExperimental && sectionRoot.hyprimate.workspaceStyle === "planet_hop"
        target: sectionRoot.hyprimate
        fields: [
            { key: "planetDuration", label: Translation.tr("Duration"), min: 100, max: 3000, unit: " ms",
              hint: Translation.tr("Total flight time between workspaces in milliseconds.") },
            { key: "planetSize", label: Translation.tr("Planet size"), min: 1, max: 40, factor: 10, divisor: 10, decimals: 1,
              hint: Translation.tr("Apparent radius of each workspace planet.") },
            { key: "planetSeparation", label: Translation.tr("Spacing"), min: 10, max: 200, factor: 10, divisor: 10, decimals: 1,
              hint: Translation.tr("Distance between planets measured in planet radii.") }
        ]
    }

    // Cube options
    AppSettingsSection {
        visible: sectionRoot.hyprimate.workspaceEnabled && sectionRoot.hyprimate.workspaceStyle === "cube"
        title: Translation.tr("Cube options")
        symbol: "deployed_code"

        AppChoiceRow {
            title: Translation.tr("Cube mode")
            symbol: "view_in_ar"
            currentValue: sectionRoot.hyprimate.cubeVariant
            onSelected: value => sectionRoot.hyprimate.cubeVariant = value
            options: [
                { label: Translation.tr("Outside cube"), value: "solid" },
                { label: Translation.tr("Inside room"), value: "inside_out" }
            ]
        }
    }

    WindowsTuner {
        visible: sectionRoot.hyprimate.workspaceEnabled && sectionRoot.hyprimate.workspaceStyle === "cube"
        target: sectionRoot.hyprimate
        fields: [
            { key: "cubeDuration", label: Translation.tr("Duration"), min: 100, max: 3000, unit: " ms",
              hint: Translation.tr("Cube rotation duration in milliseconds.") },
            { key: "cubeZoom", label: Translation.tr("Zoom out"), max: 100, factor: 100, unit: "%",
              hint: Translation.tr("Camera pullback during the middle of the turn.") },
            { key: "cubeTilt", label: Translation.tr("Tilt"), min: -20, max: 20, unit: "°",
              hint: Translation.tr("Vertical camera tilt halfway through the turn.") }
        ]
    }

    // Rotation options
    AppSettingsSection {
        visible: sectionRoot.hyprimate.workspaceEnabled && sectionRoot.hyprimate.workspaceStyle === "rotation"
        title: Translation.tr("Rotation options")
        symbol: "rotate_right"

        AppChoiceRow {
            title: Translation.tr("Gap fill")
            symbol: "wallpaper"
            currentValue: sectionRoot.hyprimate.rotationGapFill
            onSelected: value => sectionRoot.hyprimate.rotationGapFill = value
            options: [
                { label: Translation.tr("Still"), value: "still" },
                { label: Translation.tr("Morph"), value: "morph" },
                { label: Translation.tr("Wallpaper"), value: "wallpaper" },
                { label: Translation.tr("Solid color"), value: "background" }
            ]
        }
        AppToggleRow {
            symbol: "push_pin"
            title: Translation.tr("Keep bars & overlays static")
            checked: sectionRoot.hyprimate.rotationKeepOverlaysStatic
            onToggled: value => sectionRoot.hyprimate.rotationKeepOverlaysStatic = value
        }
    }

    WindowsTuner {
        visible: sectionRoot.hyprimate.workspaceEnabled && sectionRoot.hyprimate.workspaceStyle === "rotation"
        target: sectionRoot.hyprimate
        fields: [
            { key: "rotationDuration", label: Translation.tr("Duration"), min: 100, max: 3000, unit: " ms",
              hint: Translation.tr("Rotation transition time in milliseconds.") },
            { key: "rotationGapBlur", label: Translation.tr("Gap blur"), max: 64, unit: " px",
              hint: Translation.tr("Blur radius for Wallpaper gap fill.") }
        ]
    }

    // Lava options
    AppSettingsSection {
        visible: sectionRoot.hyprimate.workspaceEnabled && sectionRoot.hyprimate.showExperimental && sectionRoot.hyprimate.workspaceStyle === "lava"
        title: Translation.tr("Lava options")
        symbol: "volcano"

        AppChoiceRow {
            title: Translation.tr("Lava style")
            symbol: "texture"
            currentValue: sectionRoot.hyprimate.lavaVariant
            onSelected: value => sectionRoot.hyprimate.lavaVariant = value
            options: [
                { label: Translation.tr("Crust plates"), value: "crust_plates" },
                { label: Translation.tr("Cooling flow"), value: "cooling_flow" },
                { label: Translation.tr("Basalt flow"), value: "basalt_flow" },
                { label: Translation.tr("Pahoehoe"), value: "pahoehoe" }
            ]
        }
        AppChoiceRow {
            title: Translation.tr("Window behavior")
            symbol: "local_fire_department"
            currentValue: sectionRoot.hyprimate.lavaWindowBehavior
            onSelected: value => sectionRoot.hyprimate.lavaWindowBehavior = value
            options: [
                { label: Translation.tr("Melt with desktop"), value: "melt_with_workspace" },
                { label: Translation.tr("Burn up"), value: "burn_up" }
            ]
        }
    }

    WindowsTuner {
        visible: sectionRoot.hyprimate.workspaceEnabled && sectionRoot.hyprimate.showExperimental && sectionRoot.hyprimate.workspaceStyle === "lava"
        target: sectionRoot.hyprimate
        fields: [
            { key: "lavaViscosity", label: Translation.tr("Viscosity"), max: 100, factor: 100, unit: "%",
              hint: Translation.tr("How thick the molten desktop feels.") },
            { key: "lavaCoolingRate", label: Translation.tr("Cooling"), max: 100, factor: 100, unit: "%",
              hint: Translation.tr("How early the lava forms cooled crust.") },
            { key: "lavaCrustAmount", label: Translation.tr("Crust"), max: 100, factor: 100, unit: "%",
              hint: Translation.tr("Coverage of dark cooled rock.") },
            { key: "lavaGlowIntensity", label: Translation.tr("Glow"), max: 100, factor: 100, unit: "%",
              hint: Translation.tr("Brightness of molten seams.") }
        ]
    }

    // ── Reset Footer ───────────────────────────────────────────────────────
    AppSettingRow {
        title: Translation.tr("Reset Hyprimate options to defaults")
        description: Translation.tr("Restores snappy Swarm open/close animations with movement and workspace transitions off.")
        symbol: "restart_alt"
        clickable: true
        onClicked: sectionRoot.resetDefaults()
    }

    component StyleGrid: Grid {
        id: gridRoot
        property var options: []
        property var currentValue: null
        signal selected(var value)

        Layout.fillWidth: true
        spacing: 8
        readonly property int fits: Math.max(1, Math.floor((width + spacing) / (155 + spacing)))
        columns: fits >= 4 ? 4 : fits >= 2 ? 2 : 1
        readonly property int cellWidth: Math.floor((width - spacing * (columns - 1)) / columns)
        readonly property int cellHeight: 112

        Repeater {
            model: gridRoot.options
            delegate: RippleButton {
                id: card
                required property var modelData
                readonly property bool chosen: gridRoot.currentValue === card.modelData.value
                readonly property color colContent: card.chosen ? Appearance.colors.colOnSecondaryContainer : Appearance.colors.colOnLayer2

                width: Math.max(0, gridRoot.cellWidth)
                height: gridRoot.cellHeight
                buttonRadius: Appearance.rounding.verylarge
                colBackground: card.chosen ? Appearance.colors.colSecondaryContainer : Appearance.colors.colLayer2
                colBackgroundHover: card.chosen ? Appearance.colors.colSecondaryContainerHover : Appearance.colors.colLayer2Hover
                colBackgroundActive: card.chosen ? Appearance.colors.colSecondaryContainerActive : Appearance.colors.colLayer2Active
                colRipple: card.chosen ? Appearance.colors.colSecondaryContainerActive : Appearance.colors.colLayer2Active
                onClicked: gridRoot.selected(card.modelData.value)

                contentItem: ColumnLayout {
                    anchors {
                        fill: parent
                        margins: 14
                        topMargin: 12
                    }
                    spacing: 0

                    RowLayout {
                        Layout.fillWidth: true
                        spacing: 8

                        MaterialShapeWrappedMaterialSymbol {
                            text: card.modelData.icon ?? ""
                            iconSize: 19
                            padding: 8
                            fill: card.chosen ? 1 : 0
                            shape: card.chosen ? (card.modelData.shape ?? MaterialShape.Shape.Cookie9Sided) : MaterialShape.Shape.Circle
                            color: card.chosen ? Appearance.colors.colPrimary : Appearance.colors.colSecondaryContainer
                            colSymbol: card.chosen ? Appearance.colors.colOnPrimary : Appearance.colors.colOnSecondaryContainer
                            Behavior on color {
                                enabled: !Appearance.reducedMotion
                                animation: Appearance.animation.elementMoveFast.colorAnimation.createObject(this)
                            }
                        }

                        Item { Layout.fillWidth: true }

                        MaterialSymbol {
                            Layout.alignment: Qt.AlignTop
                            text: card.chosen ? "check_circle" : "radio_button_unchecked"
                            fill: card.chosen ? 1 : 0
                            iconSize: 19
                            color: card.chosen ? Appearance.colors.colPrimary : card.colContent
                            opacity: card.chosen ? 1 : 0.45
                        }
                    }

                    Item { Layout.fillHeight: true }

                    StyledText {
                        Layout.fillWidth: true
                        text: card.modelData.title ?? ""
                        font.family: Appearance.font.family.title
                        font.variableAxes: Appearance.font.variableAxes.titleRounded
                        font.pixelSize: Appearance.font.pixelSize.normal
                        font.weight: Font.DemiBold
                        color: card.colContent
                        elide: Text.ElideRight
                    }
                    StyledText {
                        Layout.fillWidth: true
                        text: card.modelData.summary ?? ""
                        font.pixelSize: Appearance.font.pixelSize.smaller
                        color: card.colContent
                        opacity: 0.78
                        elide: Text.ElideRight
                    }
                }
            }
        }
    }
}
