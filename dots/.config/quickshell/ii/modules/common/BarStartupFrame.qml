import QtQuick
import QtQuick.Window

// The item belongs to the visual bar window. The space-reserver surfaces do not
// count because they can map before the bar has drawn anything.
Item {
    id: root

    property bool eligible: true
    visible: false

    Connections {
        target: root.eligible && !PanelSchedule.firstBarPainted && !PanelSchedule.bootSettled
            ? root.Window.window : null

        function onFrameSwapped() {
            if (PanelSchedule.waitingForBarFrame)
                PanelSchedule.finishStartupFrame("bar", "frame");
            else
                PanelSchedule.firstBarPainted = true;
        }
    }
}
