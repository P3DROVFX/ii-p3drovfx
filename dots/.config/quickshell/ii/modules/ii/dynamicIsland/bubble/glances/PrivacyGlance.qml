pragma ComponentBehavior: Bound
import QtQuick
import qs
import qs.services
import qs.modules.common
import qs.modules.common.widgets

Item {
    required property var host
    id: privacy
    readonly property var kinds: host.compact ? Privacy.activeKinds.slice(0, 1) : Privacy.activeKinds
    readonly property int iconSize: Math.round(host.diameter * 0.5)
    readonly property real preferredWidth: privacy.kinds.length <= 1 ? host.diameter
        : privacyRow.implicitWidth + 2 * Math.max(host.endPadding, Math.round(host.diameter * 0.26))
    // One glyph per sensor, in `Privacy.activeKinds` order: the card lists its
    // badges the same way, so each glyph lands on its sensor's first row.
    readonly property var heroItems: {
        const glyphs = [];
        for (let i = 0; i < privacyGlyphs.count; i++)
            glyphs.push(privacyGlyphs.itemAt(i));
        return glyphs;
    }

    Row {
        id: privacyRow
        anchors.centerIn: parent
        spacing: 3

        Repeater {
            id: privacyGlyphs
            model: privacy.kinds

            MaterialSymbol {
                required property var modelData
                text: Privacy.iconFor(String(modelData))
                fill: 1
                iconSize: privacy.iconSize
                color: Appearance.colors.colTertiary
            }
        }
    }
}
