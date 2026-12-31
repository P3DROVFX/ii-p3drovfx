import QtQuick
import qs.modules.common.widgets
import qs.monitor

/// A column that scrolls, with the shell's wheel feel and thin bar. `end` keeps the last thing
/// above the floating bar.
StyledFlickable {
    id: root
    default property alias items: column.data
    property alias spacing: column.spacing
    property real end: 0
    contentWidth: width
    contentHeight: column.height + root.end
    clip: true
    boundsBehavior: Flickable.StopAtBounds
    Column {
        id: column
        width: root.width
    }
}
