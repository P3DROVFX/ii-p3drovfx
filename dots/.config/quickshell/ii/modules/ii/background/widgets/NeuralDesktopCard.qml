import QtQuick
import qs.modules.common

// Desktop actions leave the card itself available for dragging and respect
// the canvas' edit and lock modes. The base shields the Settings preview.
NeuralCardWidget {
    id: root

    readonly property bool canAct: actionsEnabled && !editModeActive && !lockLookHere
    readonly property bool animate: live && !Appearance.reducedMotion
    readonly property bool lifted: animate && neuralCard.hovered && !neuralCard.hoveredButton
    neuralCard.enabled: !editModeActive && !lockLookHere
}
