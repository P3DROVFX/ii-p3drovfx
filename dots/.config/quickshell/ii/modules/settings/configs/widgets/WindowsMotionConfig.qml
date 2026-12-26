import QtQuick
import QtQuick.Layouts
import qs.services
import qs.modules.common
import qs.modules.common.widgets
import qs.modules.settings.configs.windows

WindowsSubPage {
    id: windowsRoot
    title: Translation.tr("Window Animations")

    readonly property var anim: Config.options.appearance.appLaunchAnimation
    property bool animationEdited: false
    readonly property var hyprlandEntries: HyprlandSettings.appLaunchEntries(windowsRoot.anim)
    readonly property bool animationUnsaved: Config.ready && HyprlandGui.ready
        && !HyprlandGui.animationsSaved(windowsRoot.hyprlandEntries)

    function applyAnimation(): void {
        windowsRoot.animationEdited = true;
        HyprlandSettings.updateAppLaunchAnimation(windowsRoot.anim);
    }

    Component.onCompleted: HyprlandGui.attach()
    Component.onDestruction: HyprlandGui.detach()

    // One attempt per switch, as soon as the files were read and no other write is running.
    property bool releasePending: false
    readonly property bool releaseReady: releasePending && HyprlandGui.ready && !HyprlandGui.busy
    onReleaseReadyChanged: if (releaseReady) Qt.callLater(windowsRoot.releaseAnimations)
    function releaseAnimations(): void {
        if (!windowsRoot.releaseReady)
            return;
        windowsRoot.releasePending = false;
        HyprlandGui.removeAnimations(windowsRoot.hyprlandEntries);
    }

    AppSettingsSection {
        title: Translation.tr("Who sets the animations")
        symbol: "tune"

        AppToggleRow {
            symbol: "animation"
            title: Translation.tr("Let the shell control animations")
            description: windowsRoot.anim.managed
                ? Translation.tr("Turn off to use the window and workspace animations written in ~/.config/hypr/custom/general.lua.")
                : Translation.tr("Window and workspace animations come from your Hyprland config. The shell does not change them.")
            checked: windowsRoot.anim.managed
            onToggled: value => {
                windowsRoot.anim.managed = value;
                windowsRoot.animationEdited = false;
                windowsRoot.releasePending = !value;
            }
        }
    }

    NoticeBox {
        Layout.fillWidth: true
        visible: !windowsRoot.anim.managed && HyprlandGui.lastError !== ""
        materialIcon: "error"
        text: HyprlandGui.lastError
    }

    WindowsLookPreview {
        visible: windowsRoot.anim.managed
        Layout.fillWidth: true
        Layout.preferredHeight: Math.round(Math.max(220, Math.min(340, width / 2.4)))
    }

    WindowsChoiceCards {
        visible: windowsRoot.anim.managed
        minCardWidth: 155
        cardHeight: 150
        currentValue: !(windowsRoot.anim.enable ?? true) ? "off" : (windowsRoot.anim.style ?? "scale")
        onSelected: value => {
            windowsRoot.anim.enable = value !== "off";
            if (value !== "off")
                windowsRoot.anim.style = value;
            windowsRoot.applyAnimation();
        }
        options: [
            { value: "off", title: Translation.tr("Off"), icon: "block", shape: MaterialShape.Shape.Square,
              summary: Translation.tr("Windows appear at once") },
            { value: "scale", title: Translation.tr("Scale"), icon: "zoom_in_map", shape: MaterialShape.Shape.Cookie9Sided,
              summary: Translation.tr("Grow from %1% of their size").arg(windowsRoot.anim.startPercent ?? 20) },
            { value: "slide", title: Translation.tr("Slide"), icon: "swipe_right", shape: MaterialShape.Shape.Cookie7Sided,
              summary: Translation.tr("Glide in from a screen edge") }
        ]
    }

    AppChoiceRow {
        title: Translation.tr("Slide direction")
        symbol: "swipe"
        visible: windowsRoot.anim.managed && windowsRoot.anim.enable && windowsRoot.anim.style === "slide"
        currentValue: windowsRoot.anim.slideDirection ?? "auto"
        onSelected: newValue => {
            windowsRoot.anim.slideDirection = newValue;
            windowsRoot.applyAnimation();
        }
        options: [
            { label: Translation.tr("Nearest edge"), icon: "near_me", value: "auto" },
            { label: Translation.tr("Bottom"), icon: "south", value: "bottom" },
            { label: Translation.tr("Top"), icon: "north", value: "top" },
            { label: Translation.tr("Left"), icon: "west", value: "left" },
            { label: Translation.tr("Right"), icon: "east", value: "right" }
        ]
    }

    AppSettingsSection {
        title: Translation.tr("Timing")
        symbol: "timer"
        visible: windowsRoot.anim.managed && windowsRoot.anim.enable

        AppStepperRow {
            symbol: "aspect_ratio"
            title: Translation.tr("Opening initial scale") + " (%)"
            visible: windowsRoot.anim.style !== "slide"
            from: 5
            to: 90
            stepSize: 5
            value: windowsRoot.anim.startPercent
            onMoved: n => {
                windowsRoot.anim.startPercent = n;
                windowsRoot.applyAnimation();
            }
        }
        AppStepperRow {
            symbol: "timer"
            title: Translation.tr("Animation duration") + " (ms)"
            from: 100
            to: 800
            stepSize: 10
            value: Math.round(windowsRoot.anim.speed * 100)
            onMoved: n => {
                windowsRoot.anim.speed = n / 100;
                windowsRoot.applyAnimation();
            }
        }
    }

    AppSettingRow {
        visible: windowsRoot.anim.managed
        title: Translation.tr("Save animations to Hyprland")
        description: Translation.tr("Save only window animations to ~/.config/hypr/custom/general.lua. A backup is created before writing.")
        symbol: HyprlandGui.busy ? "hourglass_top" : windowsRoot.animationUnsaved ? "save" : "check"
        enabled: Config.ready && HyprlandGui.ready && !HyprlandGui.busy
        clickable: true
        onClicked: HyprlandGui.saveAnimations(windowsRoot.hyprlandEntries)
    }

    NoticeBox {
        Layout.fillWidth: true
        visible: windowsRoot.anim.managed && windowsRoot.animationEdited && Config.ready && HyprlandGui.ready
        materialIcon: HyprlandGui.lastError !== "" ? "error" : "info"
        text: HyprlandGui.lastError !== "" ? HyprlandGui.lastError
            : windowsRoot.animationUnsaved
                ? Translation.tr("Animation preview active. Save animations to Hyprland to keep them after reloads and restarts.")
                : Translation.tr("Animations saved to Hyprland.")
    }
}
