pragma ComponentBehavior: Bound

import QtQuick
import qs
import qs.services
import qs.modules.common
import qs.modules.common.widgets
import qs.modules.ii.dynamicIsland.activities.parts

/**
 * A shell update: how much of it there is, the few lines of it worth reading before
 * deciding, and the decision. The whole list is in Settings, one button away.
 */
Item {
    id: root

    /** Example data from the Settings preview (IslandPreviewStage); null on the island. */
    property var sample: null

    readonly property var commits: Array.from((root.sample ? root.sample.commits : ShellUpdates.commits) ?? [])
    // 0 is "unknown" (offline, rate-limited, not a GitHub remote), not "level".
    readonly property int behind: root.sample ? root.sample.behind : ShellUpdates.commitsBehind
    /** What is new comes before what is mended, and both before what nobody sees. */
    readonly property var kinds: [
        { types: ["feat", "feature", "add"], symbol: "auto_awesome" },
        { types: ["fix", "bugfix", "hotfix"], symbol: "build" },
        { types: ["perf"], symbol: "speed" },
        { types: ["style", "ui"], symbol: "palette" }
    ]
    readonly property var highlights: {
        const found = [];
        for (const kind of root.kinds)
            for (const commit of root.commits)
                if (kind.types.indexOf(String(commit.type ?? "")) !== -1 && found.length < 3)
                    found.push({ symbol: kind.symbol, text: root.sentence(commit.summary) });
        return found;
    }
    readonly property var heroItems: [portrait]

    readonly property real margin: 22
    readonly property real inner: root.preferredExpandedWidth - 2 * root.margin
    readonly property real preferredExpandedWidth: 400
    readonly property real preferredExpandedRadius: Math.round(1.4 * Appearance.rounding.large)
    readonly property real buttonsY: root.margin + portrait.size + 16 + (root.highlights.length > 0 ? list.height + 16 : 0)
    readonly property real preferredExpandedHeight: root.buttonsY + 52 + root.margin
    implicitHeight: root.preferredExpandedHeight

    function sentence(text) {
        const line = String(text ?? "").trim();
        return line.charAt(0).toUpperCase() + line.slice(1);
    }

    DevicePortrait {
        id: portrait
        x: root.margin
        y: root.margin
        size: 88
        source: ""
        symbol: "deployed_code_update"
        shape: MaterialShape.Shape.Cookie6Sided
    }
    Column {
        anchors.verticalCenter: portrait.verticalCenter
        x: portrait.x + portrait.size + 18
        width: root.margin + root.inner - x
        spacing: 0
        CardTitle {
            width: parent.width
            text: ShellUpdates.forkLabel(ShellUpdates.activeFork) + " (" + ShellUpdates.activeBranch + ")"
        }
        StyledText {
            width: parent.width
            text: root.behind > 1 ? Translation.tr("%1 new commits").arg(root.behind)
                : root.behind === 1 ? Translation.tr("1 new commit") : Translation.tr("Update available")
            elide: Text.ElideRight
            font.family: Appearance.font.family.title
            font.pixelSize: 28
            font.variableAxes: ({ "wght": 740, "wdth": 104, "ROND": 100 })
            color: Appearance.colors.colOnLayer0
        }
    }

    Column {
        id: list
        x: root.margin + 4
        y: root.margin + portrait.size + 16
        width: root.inner - 8
        spacing: 8
        Repeater {
            model: root.highlights
            delegate: Item {
                id: line
                required property var modelData
                readonly property bool hovered: lineHover.hovered
                width: list.width
                height: 24
                MaterialSymbol {
                    id: glyph
                    anchors.verticalCenter: parent.verticalCenter
                    text: line.modelData.symbol
                    fill: 1
                    iconSize: 20
                    color: Appearance.colors.colPrimary
                }
                StyledText {
                    id: words
                    anchors.verticalCenter: parent.verticalCenter
                    x: glyph.width + 12
                    width: parent.width - x
                    text: line.modelData.text
                    textFormat: Text.PlainText
                    elide: Text.ElideRight
                    font.pixelSize: Appearance.font.pixelSize.normal
                    font.variableAxes: Object.assign({}, Appearance.font.variableAxes.main, { wght: 560 })
                    color: Appearance.colors.colOnLayer0
                }
                HoverHandler {
                    id: lineHover
                }
                StyledToolTip {
                    text: line.modelData.text
                    extraVisibleCondition: words.truncated
                }
            }
        }
    }

    NeuralGroup {
        x: root.margin
        y: root.buttonsY
        width: root.inner
        height: 52
        IconAction {
            id: later
            materialIcon: "notifications_paused"
            hint: Translation.tr("Not this one: wait for the next update")
            onClicked: ShellUpdates.putAway()
        }
        IconAction {
            id: details
            x: 60
            lightIndex: 1
            materialIcon: "list_alt"
            hint: Translation.tr("What's new")
            onClicked: GlobalStates.openSettingsPage("about", "", "")
        }
        NeuralButton {
            x: 120
            width: parent.width - x
            height: 52
            lightIndex: 2
            tone: NeuralButton.Tone.Primary
            materialIcon: "download"
            iconSize: 24
            mainText: Translation.tr("Update now")
            textWidth: 112
            textSize: Appearance.font.pixelSize.large
            // The script asks in its terminal before it touches anything.
            onClicked: {
                portrait.nudge();
                ShellUpdates.launchUpdate();
            }
        }
    }
}
