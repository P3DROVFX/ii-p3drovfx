pragma ComponentBehavior: Bound
import QtQuick
import qs
import qs.services
import qs.modules.common
import qs.modules.common.widgets

Item {
    required property var host
    id: phoneLink
    readonly property var streams: [GlobalStates.phoneCameraRunning ? "videocam" : "",
        GlobalStates.phoneMicRunning ? "mic" : ""].filter(glyph => glyph !== "")
    readonly property int iconSize: Math.round(host.diameter * 0.5)
    readonly property real preferredWidth: phoneLink.streams.length <= 1 ? host.diameter
        : phoneLinkRow.implicitWidth + 2 * Math.max(host.endPadding, Math.round(host.diameter * 0.26))
    // One glyph per stream, camera first: the card's rows, in the same order.
    readonly property var heroItems: {
        const glyphs = [];
        for (let i = 0; i < phoneLinkGlyphs.count; i++)
            glyphs.push(phoneLinkGlyphs.itemAt(i));
        return glyphs;
    }

    Row {
        id: phoneLinkRow
        anchors.centerIn: parent
        spacing: 3

        Repeater {
            id: phoneLinkGlyphs
            model: phoneLink.streams

            MaterialSymbol {
                required property var modelData
                text: String(modelData)
                fill: 1
                iconSize: phoneLink.iconSize
                color: Appearance.colors.colPrimary
            }
        }
    }
}
