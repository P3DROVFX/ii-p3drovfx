import QtQuick
import qs.modules.common
import qs.modules.common.widgets

/**
 * Something on its way: a wave behind the traveller, the road ahead of it and where it
 * ends. The traveller itself is the card's, placed at `travellerX`.
 */
Item {
    id: track

    /** 0 to 1. */
    property real value: 0
    /** How far is not known, only that it is moving. */
    property bool indeterminate: false
    property real travellerSize: 56
    readonly property bool arrived: !track.indeterminate && track.value >= 0.995
    /** The traveller's centre. */
    readonly property real travellerX: bar.displayValue * bar.width

    implicitHeight: track.travellerSize

    M3EWavyProgressBar {
        id: bar
        anchors.verticalCenter: parent.verticalCenter
        // Its own end dot stays under the flag.
        width: parent.width - 10
        height: 20
        strokeWidth: 7
        wavelength: 34
        amplitude: 4
        running: !track.arrived
        // From the traveller's half width to the other end's: it never hangs off the card.
        value: {
            const half = track.travellerSize / 2;
            const share = track.indeterminate ? 0.5 : Math.max(0, Math.min(1, track.value));
            return Math.min(1, (half + share * (track.width - 2 * half)) / Math.max(1, bar.width));
        }
        indicatorColor: Appearance.colors.colPrimary
        trackColor: Appearance.colors.colSecondaryContainer
    }
    MaterialShapeWrappedMaterialSymbol {
        visible: !track.arrived
        anchors.right: parent.right
        anchors.verticalCenter: parent.verticalCenter
        shape: MaterialShape.Shape.Circle
        implicitSize: 30
        iconSize: 18
        padding: 2
        text: "flag"
        color: Appearance.colors.colSecondaryContainer
        colSymbol: Appearance.colors.colOnSecondaryContainer
    }
}
