pragma ComponentBehavior: Bound

import QtQuick
import qs.services
import qs.modules.common
import qs.modules.common.widgets
import qs.modules.common.quickToggles.androidStyle
import qs.modules.common.quickToggles.androidStyle.neural

// One desktop cell spans two dashboard cells. The 12 px seam gives the
// desktop its native 240 / 492 design sizes before the user's scale.
ExpressiveCardWidget {
    id: root

    configEntryName: styleOverride
    readonly property var design: configEntryName ? WidgetsRegistry.getWidgetMetadata(configEntryName) : null
    readonly property NeuralTile tile: chooser.item as NeuralTile
    designWidth: design?.columns === 4 ? 492 : 240
    designHeight: design?.rows === 4 ? 492 : 240
    showCard: false
    cardColor: options?.showBackground === false || !tile ? "transparent"
        : WidgetColorScheme.tintBackground(tile.card.defaultSurface)

    // A drag must never refresh the weather, open an app or advance a game.
    onCardTapped: {
        if (tile?.actionName && !root.lockLookHere && !tile.card.busy && !tile.card.sweeping)
            tile.activated();
    }

    StyledRectangularShadow {
        target: root.tile?.card ?? null
        visible: root.cardColor.a > 0 && (Config.options.background.widgets.enableShadows ?? true)
        opacity: root.cardColor.a
    }

    AndroidToggleDelegateChooser {
        id: chooser
        anchors.fill: parent
        enabled: !root.editModeActive && !root.lockLookHere
        index: 0
        gridColumns: 4
        baseCellWidth: 114
        baseCellHeight: 114
        spacing: 12
        modelData: ({
            type: root.design?.tileType ?? "",
            id: root.configEntryName,
            sizeW: root.design?.columns ?? 2,
            sizeH: root.design?.rows ?? 2,
            desktopHost: root
        })
    }
}
