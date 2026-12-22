// Offscreen benchmark fixture only. Run with benchmark.py --qml.
import QtQuick

Window {
    id: root
    width: 1200
    height: 800
    visible: true
    property int loaded: 0
    property int requested: 0
    ListView {
        id: shelves
        anchors.fill: parent
        cacheBuffer: 260
        delegate: Column {
            required property var modelData
            width: shelves.width
            height: 240
            Text { text: modelData.title; font.pixelSize: 22; textFormat: Text.PlainText }
            ListView {
                width: parent.width
                height: 206
                model: parent.modelData.items
                orientation: ListView.Horizontal
                cacheBuffer: 180
                delegate: Column {
                    required property var modelData
                    width: 174
                    Image {
                        width: 160; height: 160
                        sourceSize.width: 192
                        sourceSize.height: 192
                        fillMode: Image.PreserveAspectCrop
                        source: modelData.thumbnail || ""
                        asynchronous: true
                        Component.onCompleted: root.requested++
                        onStatusChanged: if (status === Image.Ready) root.loaded++
                    }
                    Text {
                        width: 160
                        text: parent.modelData.title
                        elide: Text.ElideRight
                        textFormat: Text.PlainText
                    }
                }
            }
        }
    }
    Component.onCompleted: {
        const xhr = new XMLHttpRequest()
        xhr.open("GET", Qt.resolvedUrl("guest.json"))
        xhr.onload = () => { shelves.model = JSON.parse(xhr.responseText) }
        xhr.send()
    }
    Timer {
        interval: 7000; running: true
        onTriggered: {
            console.log("Covers", root.loaded, "of", root.requested)
            Qt.exit(root.loaded > 0 ? 0 : 2)
        }
    }
}
