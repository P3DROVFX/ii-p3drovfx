import QtQuick
import qs.services
import qs.modules.common.widgets
import qs.modules.common.quickToggles.androidStyle.neural
import qs.modules.ii.background.widgets

// Both gauges record the same glass in the existing water log. The counter
// can exceed the goal even though the artwork stops at a full vessel.
NeuralDesktopCard {
    id: root

    readonly property int glasses: WaterReminderService.glassesDrunk
    readonly property int goal: Math.max(1, WaterReminderService.dailyGoal)
    readonly property real progress: Math.min(1, glasses / goal)

    Item {
        x: 16
        y: root.designHeight - 65
        width: 208
        height: 48

        TileAction {
            objectName: "removeGlass"
            width: 48
            height: 48
            materialIcon: "remove"
            label: Translation.tr("Remove a glass")
            enabled: root.glasses > 0
            onClicked: if (root.canAct && root.glasses > 0) WaterReminderService.drink(-1)
        }
        TileLabel {
            anchors.centerIn: parent
            width: 105
            height: 38
            color: root.colText
            display: true
            horizontalAlignment: Text.AlignHCenter
            text: root.glasses + "/" + root.goal
        }
        TileAction {
            objectName: "addGlass"
            x: 160
            width: 48
            height: 48
            tone: NeuralButton.Tone.Primary
            materialIcon: "add"
            label: Translation.tr("Add a glass")
            onClicked: if (root.canAct) WaterReminderService.drink(1)
        }
    }
}
