pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Effects
import qs
import qs.services
import qs.modules.common
import qs.modules.common.widgets

RestingSideSlot {
id: mediaSlot
sideId: "media"
contentWidth: face.coverSize

// Media: the cover, cut to a circle.
Item {
    id: cover
    anchors.verticalCenter: parent.verticalCenter
    width: face.coverSize
    height: face.coverSize

    readonly property string artSource: face.isPresent("media")
        ? (MprisController.activePlayer?.trackArtUrl ?? "") : ""

    // Behind the cover, and all there is for a player that publishes none.
    Rectangle {
        anchors.fill: parent
        radius: width / 2
        color: Appearance.colors.colLayer2
        visible: coverImage.status !== Image.Ready

        MaterialSymbol {
            anchors.centerIn: parent
            text: "music_note"
            fill: 1
            iconSize: Math.round(parent.width * 0.5)
            color: Appearance.colors.colOnLayer2
        }
    }

    StyledImage {
        id: coverImage
        anchors.fill: parent
        source: cover.artSource
        fillMode: Image.PreserveAspectCrop
        asynchronous: true
        sourceSize.width: Math.ceil(face.coverSize * 2)
        sourceSize.height: Math.ceil(face.coverSize * 2)
        visible: false
    }

    Rectangle {
        id: coverMask
        anchors.fill: parent
        radius: width / 2
        visible: false
        // Not "=== Ready": a scale change reloads the image, and dropping the layer then segfaults Qt.
        layer.enabled: coverImage.status !== Image.Null
    }

    MultiEffect {
        anchors.fill: parent
        source: coverImage
        visible: coverImage.status === Image.Ready
        maskEnabled: true
        maskSource: coverMask
        maskThresholdMin: 0.5
        maskSpreadAtMin: 1.0
    }
}
}
