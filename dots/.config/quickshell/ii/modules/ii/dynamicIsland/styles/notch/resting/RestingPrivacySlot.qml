pragma ComponentBehavior: Bound
import QtQuick
import qs
import qs.services
import qs.modules.common
import qs.modules.common.widgets

RestingSideSlot {
id: privacySlot
sideId: "privacy"
contentWidth: privacyGlance.implicitWidth

Row {
    id: privacyGlance
    anchors.verticalCenter: parent.verticalCenter
    spacing: 3
    readonly property int iconSize: Math.round(face.glanceSize * 0.62)

    Repeater {
        model: face.isPresent("privacy") ? Privacy.activeKinds : []

        // No anchors: a delegate being removed has no parent for a frame, and
        // every glyph is the same height, so the row lines them up on its own.
        MaterialSymbol {
            required property var modelData
            text: Privacy.iconFor(String(modelData))
            fill: 1
            iconSize: privacyGlance.iconSize
            color: Appearance.colors.colTertiary
        }
    }
}
}
