import QtQuick
import QtQuick.Layouts
import qs
import qs.services
import qs.modules.common
import qs.modules.common.widgets
import qs.modules.common.functions
import qs.modules.ii.clock.components

/**
 * Water: one glass at a time, the goal of the day, and the week on the card.
 * A click adds a glass (the menu takes one back). Square: the tile is the
 * glass — water rises to the share of the goal, the count stands in it. Wide:
 * the glass, "3 / 8" over the millilitres, and the last seven days as bars.
 */
UtilityTile {
    id: tile

    readonly property int glasses: WaterReminderService.glassesDrunk
    readonly property int goal: Math.max(1, WaterReminderService.dailyGoal)
    readonly property real level: Math.min(1, tile.glasses / tile.goal)
    readonly property bool reached: tile.glasses >= tile.goal
    readonly property int glassMl: Config.options?.dock?.utilities?.water?.glassMl ?? 250
    readonly property var week: { WaterReminderService.history; tile.glasses; return WaterReminderService.week(); }

    // A click drinks a glass; the panel is a middle click away.
    warmsPanel: false
    function activate() {
        WaterReminderService.drink(1);
        return true;
    }
    function menuAction(actionId) {
        if (actionId === "undo")
            WaterReminderService.drink(-1);
    }

    tooltipText: Translation.tr("Water · %1 of %2 glasses · click to add one").arg(tile.glasses).arg(tile.goal)
    panelSubtitle: Translation.tr("%1 of %2 glasses · %3 ml").arg(tile.glasses).arg(tile.goal).arg(tile.glasses * tile.glassMl)
    menuActions: [
        { id: "undo", icon: "undo", text: Translation.tr("Take one back"), visible: tile.glasses > 0 }
    ]

    // The glass: a well that fills from the bottom, the count standing in it.
    component Glass: Item {
        id: glass
        property real cornerRadius: 10
        property string shapeName: ""
        Rectangle {
            anchors.fill: parent
            visible: !glass.shapeName
            radius: glass.cornerRadius
            color: tile.theme.glass ? tile.theme.plate("transparent") : tile.theme.tint(ColorUtils.applyAlpha(tile.primary, 0.14))
        }
        Rectangle {
            id: water
            anchors.left: parent.left
            anchors.right: parent.right
            anchors.bottom: parent.bottom
            height: parent.height * tile.level
            visible: !glass.shapeName && height > 1
            color: tile.primary
            bottomLeftRadius: Math.min(glass.cornerRadius, height)
            bottomRightRadius: Math.min(glass.cornerRadius, height)
            topLeftRadius: tile.level >= 0.999 ? glass.cornerRadius : Math.min(3, height / 2)
            topRightRadius: tile.level >= 0.999 ? glass.cornerRadius : Math.min(3, height / 2)
            Behavior on height {
                animation: ClockStyle.motionDefault.numberAnimation.createObject(this)
            }
        }
        // Clip a second full-size plate at the animated waterline. Resizing
        // the shape itself would squash it while the glass fills.
        Loader {
            anchors.fill: parent
            active: glass.shapeName.length > 0
            sourceComponent: TileShape {
                shapeName: glass.shapeName
                renderScale: tile.renderScale
                outlined: tile.outlined
                color: tile.theme.glass ? tile.theme.plate("transparent") : tile.theme.tint(ColorUtils.applyAlpha(tile.primary, 0.14))
                Item {
                    anchors.bottom: parent.bottom
                    width: parent.width
                    height: water.height
                    clip: true
                    TileShape {
                        anchors.bottom: parent.bottom
                        width: glass.width
                        height: glass.height
                        shapeName: glass.shapeName
                        renderScale: tile.renderScale
                        color: tile.primary
                    }
                }
            }
        }
        TileValue {
            anchors.centerIn: parent
            visible: !tile.reached
            text: String(tile.glasses)
            // Ink that reads over both the empty well and the water.
            color: tile.level > 0.5 ? tile.primaryInk : tile.primary
            font.pixelSize: Math.round(glass.height * 0.5)
        }
        TileSymbol {
            anchors.centerIn: parent
            visible: tile.reached
            text: "water_full"
            iconSize: Math.round(glass.height * 0.52)
            fill: 1
            color: tile.primaryInk
        }
    }

    // ── Square ──────────────────────────────────────────────────────────
    Glass {
        visible: !tile.wide
        anchors.fill: parent
        anchors.margins: tile.showSurface ? Math.round(tile.side * 0.1) : 0
        cornerRadius: Math.max(4, tile.radius - anchors.margins)
        shapeName: tile.widgetShape
    }

    // ── Wide ────────────────────────────────────────────────────────────
    RowLayout {
        anchors.fill: parent
        anchors.margins: tile.pad
        anchors.rightMargin: tile.pad * 1.5
        visible: tile.wide
        spacing: tile.pad

        Glass {
            shapeName: tile.widgetShape
            implicitWidth: tile.badgeSize
            implicitHeight: tile.badgeSize
            cornerRadius: Math.max(4, tile.radius - tile.pad)
        }

        ColumnLayout {
            Layout.alignment: Qt.AlignVCenter
            spacing: -2
            RowLayout {
                spacing: 1
                TileValue {
                    Layout.alignment: Qt.AlignBaseline
                    text: String(tile.glasses)
                    color: tile.contentColor
                    font.pixelSize: tile.valueSize
                }
                TileValue {
                    Layout.alignment: Qt.AlignBaseline
                    text: "/" + tile.goal
                    color: tile.captionColor
                    font.variableAxes: ClockStyle.axesDigits
                    font.pixelSize: Math.round(tile.valueSize * 0.62)
                }
            }
            TileCaption {
                text: Translation.tr("%1 ml").arg(tile.glasses * tile.glassMl)
                color: tile.captionColor
                font.pixelSize: tile.captionSize
            }
        }

        // The week: one bar per day against the goal; today in primary.
        RowLayout {
            Layout.fillWidth: true
            Layout.fillHeight: true
            Layout.topMargin: Math.round(tile.pad * 0.5)
            Layout.bottomMargin: Math.round(tile.pad * 0.5)
            spacing: Math.max(2, Math.round(tile.height * 0.05))
            Repeater {
                model: tile.week
                delegate: Item {
                    id: day
                    required property var modelData
                    required property int index
                    readonly property bool today: day.index === 6
                    Layout.fillWidth: true
                    Layout.fillHeight: true
                    Rectangle {
                        anchors.bottom: parent.bottom
                        anchors.horizontalCenter: parent.horizontalCenter
                        width: Math.min(parent.width, Math.round(tile.height * 0.12))
                        height: Math.max(width, parent.height * Math.min(1, day.modelData.glasses / tile.goal))
                        radius: width / 2
                        color: day.modelData.glasses === 0 ? ColorUtils.applyAlpha(tile.contentColor, 0.12)
                            : day.today ? tile.primary
                            : day.modelData.glasses >= tile.goal ? tile.tertiary
                            : ColorUtils.applyAlpha(tile.primary, 0.45)
                        Behavior on height {
                            animation: ClockStyle.motionDefault.numberAnimation.createObject(this)
                        }
                    }
                }
            }
        }
    }
}
