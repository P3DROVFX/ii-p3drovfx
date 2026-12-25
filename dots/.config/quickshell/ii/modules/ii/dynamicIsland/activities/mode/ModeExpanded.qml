pragma ComponentBehavior: Bound

import QtQuick
import qs
import qs.services
import qs.modules.common
import qs.modules.common.widgets
import qs.modules.ii.modes
import qs.modules.ii.dynamicIsland.activities.parts

/**
 * The mode that is on, in its own colour and shape: what is left of it when it has an end,
 * a little longer, and off. The other modes, and the routines running beside it, come out
 * with "more".
 */
Item {
    id: root
    anchors.fill: parent

    /** Example data from the Settings preview (IslandPreviewStage); null on the island. */
    property var sample: null
    readonly property var live: root.sample ? root.sample.mode : Modes.activeMode
    /** Kept through the fold, when the mode is already over. */
    property var mode: null
    onLiveChanged: if (root.live) root.mode = root.live
    readonly property double since: root.sample ? root.sample.since : Modes.activeSince
    readonly property double endsAt: root.sample ? root.sample.endsAt : Modes.activeEndsAt
    readonly property bool timed: root.live && root.endsAt > 0
    readonly property bool canMoveEnd: root.sample ? true : Modes.canMoveEnd
    readonly property string colorKey: root.mode?.color ?? ""
    readonly property color accent: ModeUi.accent(root.colorKey)
    readonly property var otherModes: Modes.modes.filter(mode => Modes.activeIds.indexOf(mode.id) === -1).slice(0, 5)
    readonly property var routines: Modes.runningRoutineIds.map(id => Modes.routineById(id)).filter(routine => routine).slice(0, 2)
    property bool more: false
    readonly property var heroItems: [portrait]

    property rect hostFrame: Qt.rect(0, 0, root.width, root.height)
    property real hostRadius: Appearance.rounding.large
    property bool cardExpanded: true
    readonly property real margin: root.timed ? 26 : 22
    readonly property real inner: root.preferredExpandedWidth - 2 * root.margin
    readonly property real preferredExpandedWidth: 400
    readonly property real preferredExpandedRadius: Math.round(1.4 * Appearance.rounding.large)
    readonly property real moreY: root.margin + portrait.size + 16
    readonly property real moreHeight: !root.more ? 0 : 52 + 8 + (root.routines.length > 0 ? 36 + 8 : 0)
    readonly property real preferredExpandedHeight: root.moreY + root.moreHeight + 52 + root.margin
    implicitHeight: root.preferredExpandedHeight

    property double now: Date.now()
    Timer {
        interval: 1000
        repeat: true
        triggeredOnStart: true
        running: root.cardExpanded && root.timed
        onTriggered: root.now = Date.now()
    }
    readonly property int secondsLeft: Math.max(0, Math.ceil((root.endsAt - root.now) / 1000))

    LiveRim {
        visible: root.timed
        x: root.hostFrame.x
        y: root.hostFrame.y
        width: root.hostFrame.width
        height: root.hostFrame.height
        radius: root.hostRadius
        rimColor: root.accent
        progress: Math.max(0, Math.min(1, (root.endsAt - root.now) / Math.max(1, root.endsAt - root.since)))
    }

    DevicePortrait {
        id: portrait
        x: root.margin
        y: root.margin
        size: 88
        source: ""
        symbol: root.mode?.icon ?? "tune"
        shape: MaterialShape.Shape[root.mode?.shape || "Cookie12Sided"] ?? MaterialShape.Shape.Cookie12Sided
        fill: root.accent
        ink: ModeUi.onAccent(root.colorKey)
    }
    Column {
        anchors.verticalCenter: portrait.verticalCenter
        x: portrait.x + portrait.size + 18
        width: root.margin + root.inner - x
        spacing: root.timed ? -2 : 0
        CardTitle {
            width: parent.width
            text: root.timed ? String(root.mode?.name ?? "") : Translation.tr("Active since %1").arg(ModeUi.clock(root.since))
        }
        Item {
            visible: root.timed
            width: parent.width
            height: 50
            LiveTime {
                value: TimerService.formatCountdownDuration(root.secondsLeft)
                countsDown: true
                pixelSize: 42
                target: ({ x: 0, width: parent.width, middle: 25, align: -1 })
            }
        }
        StyledText {
            visible: !root.timed
            width: parent.width
            text: String(root.mode?.name ?? "")
            textFormat: Text.PlainText
            elide: Text.ElideRight
            font.family: Appearance.font.family.title
            font.pixelSize: 32
            font.variableAxes: ({ "wght": 740, "wdth": 104, "ROND": 100 })
            color: Appearance.colors.colOnLayer0
        }
    }

    Item {
        id: extra
        x: root.margin
        y: root.moreY
        width: root.inner
        height: 52 + 8 + 36
        opacity: root.more ? 1 : 0
        visible: opacity > 0
        Behavior on opacity {
            animation: Appearance.animation.elementMoveFast.numberAnimation.createObject(extra)
        }
        Row {
            spacing: 8
            Repeater {
                model: root.otherModes
                delegate: IconAction {
                    id: other
                    required property var modelData
                    materialIcon: other.modelData.icon
                    hint: other.modelData.name
                    readonly property string colorKey: other.modelData.color ?? ""
                    readonly property bool hued: ModeUi.hasHue(other.colorKey)
                    colText: other.hued ? ModeUi.onContainer(other.colorKey) : Appearance.colors.colOnSecondaryContainer
                    colBackground: other.hued ? ModeUi.container(other.colorKey) : Appearance.colors.colSecondaryContainer
                    colBackgroundHover: other.hued ? ModeUi.accent(other.colorKey) : Appearance.colors.colSecondaryContainerHover
                    colBackgroundActive: other.hued ? ModeUi.accent(other.colorKey) : Appearance.colors.colSecondaryContainerActive
                    onClicked: {
                        root.more = false;
                        portrait.nudge();
                        Modes.activate(other.modelData.id, "manual");
                    }
                }
            }
            IconAction {
                materialIcon: "tune"
                hint: Translation.tr("Modes & Routines")
                onClicked: root.live?.id ? Modes.openAndReveal("mode", root.live.id) : GlobalStates.modesOpen = true
            }
        }
        Row {
            y: 60
            spacing: 6
            Repeater {
                model: root.routines
                delegate: TrayChip {
                    id: routine
                    required property var modelData
                    symbol: routine.modelData.icon || "bolt"
                    label: String(routine.modelData.name ?? "")
                    onClicked: Modes.openAndReveal("routine", routine.modelData.id)
                    StyledToolTip {
                        text: ModeUi.routineStatus(routine.modelData)
                    }
                }
            }
        }
    }

    NeuralGroup {
        id: actions
        x: root.margin
        y: root.moreY + root.moreHeight
        width: root.inner
        height: 52
        Behavior on y {
            enabled: !Appearance.reducedMotion
            animation: Appearance.animation.elementMoveFast.numberAnimation.createObject(actions)
        }
        IconAction {
            materialIcon: root.more ? "expand_less" : "apps"
            on: root.more
            hint: root.more ? Translation.tr("Show less") : Translation.tr("Other modes")
            onClicked: root.more = !root.more
        }
        IconAction {
            id: longer
            readonly property int minutes: root.timed ? 15 : 60
            visible: root.canMoveEnd
            x: 60
            lightIndex: 1
            materialIcon: root.timed ? "more_time" : "timer"
            hint: root.timed ? Translation.tr("%1 more minutes").arg(longer.minutes) : Translation.tr("Turn off in 1 hour")
            onClicked: Modes.extend(longer.minutes)
        }
        NeuralButton {
            x: root.canMoveEnd ? 120 : 60
            width: parent.width - x
            height: 52
            lightIndex: 2
            tone: NeuralButton.Tone.Primary
            enabled: Boolean(root.live)
            materialIcon: "power_settings_new"
            iconSize: 24
            mainText: Translation.tr("Turn off")
            textWidth: 112
            textSize: Appearance.font.pixelSize.large
            onClicked: Modes.deactivate("manual")
        }
    }
}
