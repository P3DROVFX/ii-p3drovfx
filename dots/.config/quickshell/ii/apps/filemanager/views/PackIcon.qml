import QtQuick

// One icon-pack file, drawn sharp at whatever size it gets.
Image {
    fillMode: Image.PreserveAspectFit
    asynchronous: true
    smooth: true
    mipmap: true
    // In steps, so a zoom of the grid does not render every SVG again per pixel.
    readonly property int bucket: Math.max(32, Math.ceil(width * Screen.devicePixelRatio / 32) * 32)
    sourceSize: Qt.size(bucket, bucket)
}
