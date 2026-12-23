import QtQuick
import qs.services
import qs.modules.common
import qs.modules.common.widgets

/// A cursor theme, drawn: a row of its shapes. A theme with no X11 files has nothing Qt can
/// draw, and shows a plain arrow instead.
Row {
    id: root

    property string theme: ""
    property var shapes: ["left_ptr", "hand2", "watch"]
    property int size: 44

    readonly property var pictures: HyprlandEnv.cursorPictures[root.theme]
    readonly property var drawn: root.shapes.filter(shape => root.pictures?.[shape] !== undefined)

    onThemeChanged: HyprlandEnv.drawCursor(root.theme)
    Component.onCompleted: HyprlandEnv.drawCursor(root.theme)

    Repeater {
        model: root.drawn

        delegate: Image {
            required property string modelData

            width: root.size
            height: root.size
            source: `file://${root.pictures?.[modelData] ?? ""}`
            fillMode: Image.PreserveAspectFit
            asynchronous: true
            smooth: true
            mipmap: true
        }
    }

    MaterialSymbol {
        visible: root.pictures !== undefined && root.drawn.length === 0
        text: "arrow_selector_tool"
        iconSize: root.size
        color: Appearance.colors.colSubtext
    }
}
