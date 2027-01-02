import QtQuick
import Quickshell
import qs.services

/**
 * A game that is opening, one that is open behind the hub, or one that did not open.
 */
Item {
    id: root

    readonly property string view: HubState.view
    readonly property var game: GameLibrary.find(HubState.subject)
    readonly property var session: GameSession.current
    readonly property string code: HubState.failure?.code ?? ""

    readonly property string heading: {
        if (root.view === "failed")
            return root.code === "busy" ? HubText.tr("Another game is open") : HubText.tr("It did not open");
        if (root.view === "playing")
            return HubText.tr(root.session?.paused ? "Paused" : "Playing");
        return HubText.tr(root.session?.state === "updating" ? "Updating before it opens" : "Opening");
    }
    readonly property string explanation: {
        if (root.view === "playing")
            return HubText.fill("Open for %1", HubText.duration((clock.date.getTime() - (root.session?.start ?? 0)) / 60000));
        if (root.view !== "failed")
            return HubText.fill("With %1. The first time can take longer.", root.game?.runner || HubText.source(root.game));
        return HubText.tr(({
                busy: "Close it before opening the next one.",
                notInstalled: "It is on your account, but not on this computer.",
                offline: "It is on a drive that is not connected.",
                missing: "The launcher knows it, but its files are not there any more.",
                noLauncher: "The launcher that opens it was not found.",
                noEmulator: "No emulator for this system was found.",
                asleep: "Its emulator is here, and its file is not allowed to run. Choose it, and it will be.",
                noWine: "It is a Windows program, and neither umu nor Wine was found.",
                notExecutable: "Its file is not a program that can be run.",
                closed: "It opened and closed at once.",
                launcher: "The launcher gave up opening it.",
                timeout: "The launcher was asked, and the game never appeared."
            })[root.code] ?? "Something went wrong while opening it.");
    }
    readonly property var actions: {
        if (root.view === "failed") {
            const out = [{ icon: "arrow_back", text: HubText.tr("Back"), act: () => root.leave() }];
            // First, since it is what has to be done.
            if (root.code === "noEmulator" || root.code === "asleep")
                out.unshift({ icon: "folder_open", text: HubText.tr("Choose the program"), act: () => root.chooseProgram() });
            if (root.code !== "busy")
                out.push({ icon: "refresh", text: HubText.tr("Try again"), act: () => HubState.play(root.game) });
            if (HubState.failure?.log)
                out.push({ icon: "description", text: HubText.tr("See the log"), act: () => Quickshell.execDetached(["xdg-open", HubState.failure.log]) });
            return out;
        }
        const see = { icon: "grid_view", text: HubText.tr("See the library"), act: () => root.leave() };
        if (root.view !== "playing")
            return [see];
        const back = { icon: "sports_esports", text: HubText.tr("Back to the game"), act: () => HubState.returnToGame() };
        return [
            back,
            root.session?.paused ? { icon: "play_arrow", text: HubText.tr("Resume"), act: () => GameSession.resume() } : { icon: "pause", text: HubText.tr("Pause"), act: () => GameSession.pause() },
            { icon: "close", text: HubText.closing(true), act: () => HubState.closeGame() },
            see
        ];
    }

    function leave(): void {
        HubState.browsing = HubState.failure === null || GameSession.current !== null;
        HubState.failure = null;
    }

    function chooseProgram(): void {
        const id = HubState.failure.id;
        root.leave();
        HubState.openSheet("program", id);
        HubState.retry = id;
    }

    function act(name: string): bool {
        switch (name) {
        // The bar is above.
        case "up":
            return false;
        case "left":
            HubState.action = Math.max(0, Math.min(HubState.action, root.actions.length - 1) - 1);
            HubState.disarm();
            break;
        case "right":
            HubState.action = Math.min(root.actions.length - 1, HubState.action + 1);
            HubState.disarm();
            break;
        case "accept":
            root.actions[Math.min(HubState.action, root.actions.length - 1)].act();
            break;
        case "back":
            root.leave();
            break;
        }
        return true;
    }

    onViewChanged: HubState.action = 0
    Component.onCompleted: {
        HubState.action = 0;
        HubState.disarm();
    }

    SystemClock {
        id: clock
        enabled: root.view === "playing"
        precision: SystemClock.Minutes
    }

    Column {
        anchors {
            left: parent.left
            leftMargin: Math.round(56 * HubTheme.u)
            bottom: parent.bottom
            bottomMargin: Math.round(96 * HubTheme.u)
        }
        width: Math.round(1200 * HubTheme.u)
        spacing: Math.round(16 * HubTheme.u)

        Row {
            spacing: Math.round(12 * HubTheme.u)

            HubIcon {
                visible: root.view !== "launching"
                anchors.verticalCenter: parent.verticalCenter
                text: root.view === "failed" ? "error" : "stadia_controller"
                filled: true
                size: 30
                color: root.view === "failed" ? HubTheme.m3onErrorContainer : HubTheme.m3onSurfaceVariant
            }
            HubIcon {
                visible: root.view === "launching"
                anchors.verticalCenter: parent.verticalCenter
                text: "progress_activity"
                size: 30
                color: HubTheme.m3onSurfaceVariant

                RotationAnimator on rotation {
                    running: root.view === "launching"
                    from: 0
                    to: 360
                    duration: 1000
                    loops: Animation.Infinite
                }
            }
            HubLabel {
                anchors.verticalCenter: parent.verticalCenter
                text: root.heading
                font.pixelSize: Math.round(26 * HubTheme.u)
                weight: Font.DemiBold
                color: HubTheme.m3onSurfaceVariant
            }
        }
        HubLabel {
            width: parent.width
            text: root.game?.title ?? root.session?.title ?? ""
            font.pixelSize: Math.round(80 * HubTheme.u)
            weight: Font.Bold
            fontSizeMode: Text.HorizontalFit
            minimumPixelSize: Math.round(40 * HubTheme.u)
        }
        HubLabel {
            width: parent.width
            text: root.explanation
            font.pixelSize: Math.round(22 * HubTheme.u)
            color: HubTheme.m3onSurfaceVariant
        }
        // The program's own last words.
        HubLabel {
            visible: text !== ""
            width: parent.width
            text: root.view === "failed" ? HubState.failure?.error ?? "" : ""
            wrapMode: Text.WrapAtWordBoundaryOrAnywhere
            maximumLineCount: 3
            font.family: "monospace"
            font.pixelSize: Math.round(16 * HubTheme.u)
            color: HubTheme.m3onSurfaceVariant
        }
        Row {
            topPadding: Math.round(12 * HubTheme.u)
            spacing: Math.round(12 * HubTheme.u)

            Repeater {
                model: root.actions

                HubButton {
                    required property var modelData
                    required property int index
                    face: modelData.icon
                    label: modelData.text
                    focused: HubState.zone !== "bar" && index === Math.min(HubState.action, root.actions.length - 1)
                    onActivated: {
                        HubState.action = index;
                        modelData.act();
                    }
                }
            }
        }
    }
}
