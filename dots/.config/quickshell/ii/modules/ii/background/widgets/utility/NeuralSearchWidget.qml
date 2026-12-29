pragma ComponentBehavior: Bound

import QtQuick
import qs.services
import qs.modules.common.widgets
import qs.modules.common.quickToggles.androidStyle.neural
import qs.modules.ii.background.widgets

NeuralDesktopCard {
    id: root

    configEntryName: "neural_search"
    designWidth: 492
    neuralCard.lights: Qt.vector4d(0.07, 0.00, 1.00, 0.77)
    readonly property var shortcuts: [
        options?.shortcut1 ?? "clipboard",
        options?.shortcut2 ?? "files",
        options?.shortcut3 ?? "ai_chat"
    ]
    SearchActions { id: actions }
    Accessible.name: Translation.tr("Search")
    onCardTapped: at => {
        if (canAct && bar.contains(bar.mapFromItem(contentItem, at.x, at.y)))
            actions.run("search");
    }

    NeuralInset {
        id: bar
        x: 16
        y: 16
        width: 460
        height: 82
        fill: root.colText
        light: root.colAccent
        ink: root.contentOn(fill)
        highlighted: true
        NeuralHoverHandler { id: hover }
        MaterialSymbol {
            x: 21
            anchors.verticalCenter: parent.verticalCenter
            text: "search"
            iconSize: 38
            color: bar.ink
            rotation: hover.inside ? -17 : 0
            Behavior on rotation {
                enabled: root.animate
                NumberAnimation { duration: 220; easing.type: Easing.OutCubic }
            }
        }
        TileLabel {
            x: 72
            anchors.verticalCenter: parent.verticalCenter
            width: 308
            height: 46
            text: Translation.tr("Search")
            display: true
            color: bar.ink
        }
        Rectangle {
            x: 389
            anchors.verticalCenter: parent.verticalCenter
            width: 56
            height: 56
            radius: 28
            color: Qt.alpha(bar.ink, hover.inside ? 0.19 : 0.10)
            MaterialSymbol {
                anchors.centerIn: parent
                text: "keyboard_return"
                iconSize: 27
                color: bar.ink
            }
        }
    }
    Row {
        x: 16
        y: 111
        spacing: 11
        Repeater {
            model: 3
            delegate: NeuralButton {
                id: key
                required property int index
                objectName: "shortcut" + (index + 1)
                readonly property var shortcut: actions.details(root.shortcuts[index])
                width: 146
                height: 113
                requireReleaseInside: true
                Accessible.name: shortcut.displayName
                iconMotion: NeuralButton.IconMotion.Lift
                onClicked: if (root.canAct) actions.run(shortcut.value)

                MaterialSymbol {
                    anchors.horizontalCenter: parent.horizontalCenter
                    y: 19 - 4 * key.lift
                    rotation: -14 * key.lift
                    iconSize: 42
                    text: key.shortcut.icon
                    fill: 1
                    color: key.colText
                }
                TileLabel {
                    x: 10
                    y: 67
                    width: 126
                    height: 28
                    font.pixelSize: 16
                    weight: 660
                    fontSizeMode: Text.HorizontalFit
                    horizontalAlignment: Text.AlignHCenter
                    color: key.colText
                    text: key.shortcut.displayName
                }
            }
        }
    }
}
