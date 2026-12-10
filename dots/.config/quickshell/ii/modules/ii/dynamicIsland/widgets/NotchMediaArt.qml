pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Effects

// Both presentations use the same art tree. A single, shared mask combines the
// horizontal and vertical fades, instead of stacking two offscreen masks for
// each of the incoming and outgoing covers.
Item {
    id: mediaArt
    required property var host
    required property var layoutItem
    property real artOpacity: 1
    anchors.fill: parent

    Canvas {
        id: artMask
        anchors.fill: parent
        visible: false
        layer.enabled: mediaArt.visible
        onWidthChanged: requestPaint()
        onHeightChanged: requestPaint()
        onPaint: {
            const ctx = getContext("2d");
            ctx.reset();
            ctx.clearRect(0, 0, width, height);
            const horizontal = ctx.createLinearGradient(0, 0, width, 0);
            const hs = [[0, 0], [0.08, 0], [0.2, 0.3], [0.35, 0.7], [0.45, 1],
                [0.55, 1], [0.65, 0.7], [0.8, 0.3], [0.92, 0], [1, 0]];
            for (const stop of hs)
                horizontal.addColorStop(stop[0], Qt.rgba(1, 1, 1, stop[1]));
            ctx.fillStyle = horizontal;
            ctx.fillRect(0, 0, width, height);
            ctx.globalCompositeOperation = "destination-in";
            const vertical = ctx.createLinearGradient(0, 0, 0, height);
            const vs = [[0, 0], [0.15, 0.3], [0.35, 0.7], [0.5, 1], [0.65, 0.7], [0.85, 0.3], [1, 0]];
            for (const stop of vs)
                vertical.addColorStop(stop[0], Qt.rgba(1, 1, 1, stop[1]));
            ctx.fillStyle = vertical;
            ctx.fillRect(0, 0, width, height);
            ctx.globalCompositeOperation = "source-over";
        }
    }

    // The blurred background remains separate from the focused cover.
    Image {
        anchors.fill: parent
        visible: host.previousArtUrl !== ""
        source: host.previousArtSource
        sourceSize: Qt.size(host.artDecodeSize, host.artDecodeSize)
        fillMode: Image.PreserveAspectCrop
        opacity: mediaArt.artOpacity
        smooth: true
        asynchronous: true
        layer.enabled: visible && host.artVignetteBlur > 0
        layer.effect: MultiEffect {
            blurEnabled: host.artVignetteBlur > 0
            blurMax: 128
            blur: host.artVignetteBlur / 128
        }
    }
    Image {
        anchors.fill: parent
        visible: host.currentArtUrl !== ""
        source: host.currentArtSource
        sourceSize: Qt.size(host.artDecodeSize, host.artDecodeSize)
        fillMode: Image.PreserveAspectCrop
        opacity: mediaArt.artOpacity
        smooth: true
        asynchronous: true
        layer.enabled: visible && host.artVignetteBlur > 0
        layer.effect: MultiEffect {
            blurEnabled: host.artVignetteBlur > 0
            blurMax: 128
            blur: host.artVignetteBlur / 128
        }
    }

    Item {
        anchors.fill: parent
        layer.enabled: mediaArt.visible
        layer.effect: MultiEffect {
            maskEnabled: true
            maskSource: artMask
        }
        Image {
            anchors.centerIn: parent
            width: parent.width * host.artOutgoingScale
            height: parent.height * host.artOutgoingScale
            visible: host.previousArtUrl !== ""
            source: host.previousArtSource
            sourceSize: Qt.size(host.artDecodeSize, host.artDecodeSize)
            fillMode: Image.PreserveAspectCrop
            opacity: mediaArt.artOpacity
            smooth: true
            asynchronous: true
            layer.enabled: visible && host.artOutgoingBlur > 0
            layer.effect: MultiEffect {
                blurEnabled: host.artOutgoingBlur > 0
                blurMax: 128
                blur: host.artOutgoingBlur / 128
            }
        }
        Image {
            anchors.centerIn: parent
            width: parent.width * host.artIncomingScale
            height: parent.height * host.artIncomingScale
            visible: host.currentArtUrl !== ""
            source: host.currentArtSource
            sourceSize: Qt.size(host.artDecodeSize, host.artDecodeSize)
            fillMode: Image.PreserveAspectCrop
            opacity: mediaArt.artOpacity
            smooth: true
            asynchronous: true
            layer.enabled: visible && host.artIncomingBlur > 0
            layer.effect: MultiEffect {
                blurEnabled: host.artIncomingBlur > 0
                blurMax: 128
                blur: host.artIncomingBlur / 128
            }
        }
    }
}
