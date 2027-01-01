pragma ComponentBehavior: Bound
import QtQuick
import qs.modules.common

// Annotation similar to how Google Lens does it.
Item {
    id: root

    property real scaleFactor: 1.0
    property alias font: textWidget.font
    property alias color: textWidget.color
    property string text: ""

    property bool rotate90: false
    property real maxFontPixelSize: 100
    visible: false

    Component.onCompleted: updateText()
    onTextChanged: updateText()

    property bool searching: false
    property real searchPixelSize: Appearance.font.pixelSize.small
    property real renderPixelSize: Appearance.font.pixelSize.small
    font.pixelSize: searching ? searchPixelSize : (renderPixelSize * scaleFactor)

    function updateText() {
        if (!root.text || root.width <= 0 || root.height <= 0 || root.scaleFactor <= 0) {
            root.visible = false;
            return;
        }
        // Do we rotate?
        root.rotate90 = false;
        const textAspectRatio = textMetrics.height > 0 ? (textMetrics.width / textMetrics.height) : 1;
        const areaAspectRatio = root.width / root.height;
        if ((textAspectRatio > 1 && areaAspectRatio < 1) || (textAspectRatio < 1 && areaAspectRatio > 1)) {
            root.rotate90 = true;
        }
        const targetHeight = (root.rotate90 ? root.width : root.height) / root.scaleFactor;

        // Binary search to find the correct font size
        var lower = 4
        var upper = Math.max(4, maxFontPixelSize)
        root.searching = true;
        while (upper - lower > 0.25) {
            var mid = (lower + upper) / 2;
            root.searchPixelSize = mid
            if (textWidget.contentHeight > targetHeight) {
                upper = mid
            } else {
                lower = mid
            }
        }
        root.renderPixelSize = Math.max(4, lower)
        root.searching = false;
        root.visible = true
    }

    TextMetrics {
        id: textMetrics
        text: root.text
        font: root.font
    }

    StyledText {
        id: textWidget

        anchors.centerIn: parent
        width: root.rotate90 ? parent.height : parent.width
        text: root.text
        rotation: root.rotate90 ? 90 : 0

        renderType: Text.QtRendering
        wrapMode: Text.Wrap
    }    
}
