import QtQuick

// Optional shape behind a dock glyph, or the alpha mask of an image.
// Keep the Canvas and its texture unallocated with the default artwork.
Loader {
    id: plate
    property string shapeName: ""
    property color color: "white"
    property real renderScale: 1
    property bool outlined: false

    active: shapeName.length > 0
    sourceComponent: TileShape {
        shapeName: plate.shapeName
        color: plate.color
        renderScale: plate.renderScale
        outlined: plate.outlined
    }
}
