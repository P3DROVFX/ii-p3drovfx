import QtQuick
import qs.modules.common.widgets
import qs.services
import qs.iitools
import qs.iitools.components
import qs.monitor
import qs.monitor.components

/// The cards that are not on Home, to put them there.
Sheet {
    id: root
    title: Translation.tr("Add cards")
    line: Translation.tr("%1 on Home · %2 out").arg(ToolsStore.cards.length).arg(ToolsStore.hiddenCards.length)
    Column {
        width: root.scroller.width
        spacing: 3
        Repeater {
            model: ToolsStore.hiddenCards
            ListItem {
                required property string modelData
                required property int index
                readonly property var kind: ToolsStore.cardKinds[modelData]
                width: parent.width
                first: index === 0
                last: index === ToolsStore.hiddenCards.length - 1
                icon: kind.icon
                shape: ToolsShapes.turn(index)
                title: kind.title
                line: kind.about
                mark: "add"
                onClicked: ToolsStore.addCard(modelData)
            }
        }
    }
    component Note: MText { x: 6; width: root.scroller.width - 12; size: 13; leading: 18; wrapMode: Text.Wrap; color: MonitorStyle.sub }
    Note { visible: ToolsStore.hiddenCards.length === 0; text: Translation.tr("Every card is on Home already. Take one off and it comes back to this list.") }
    Note { text: Translation.tr("Drag a card to move it. With the keyboard, focus its name and use the arrow keys.") }
    TextButton { width: root.scroller.width; tone: "dashed"; icon: "restart_alt"; text: Translation.tr("Restore the default"); onClicked: ToolsStore.resetCards() }
}
