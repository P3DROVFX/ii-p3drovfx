pragma Singleton
import QtQuick
import qs.modules.common

QtObject {
    property int glassesDrunk: 5
    readonly property int dailyGoal: Config.options.background.widgets.water_reminder.dailyGoal
    function drink(delta) { glassesDrunk = Math.max(0, glassesDrunk + delta) }
    function week() {
        return [6, 2, 4, 8, 7, 3, glassesDrunk].map((value, i) => ({
            date: new Date(2026, 11, 22 + i), glasses: value
        }));
    }
}
