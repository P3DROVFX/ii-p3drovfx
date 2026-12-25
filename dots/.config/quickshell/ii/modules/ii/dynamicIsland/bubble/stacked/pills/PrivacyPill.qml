pragma ComponentBehavior: Bound
import QtQuick
import qs.services
import qs.modules.common
import qs.modules.common.widgets

/**
 * Who is listening or watching: a marker per sensor held, and the app when it is only one.
 * Behind another bubble, the first sensor alone.
 */
Item {
    id: pill
    required property var host

    readonly property var kinds: Privacy.activeKinds.length > 0 ? Privacy.activeKinds : ["shield"]
    readonly property var apps: Array.from(new Set(Privacy.activeItems.map(item => String(item.app ?? "")).filter(app => app !== "")))
    readonly property string text: pill.apps.length === 1 ? pill.apps[0] : ""
    readonly property real inset: Math.max(3, Math.round(pill.host.diameter * 0.14))
    readonly property real markerSize: pill.host.diameter - 2 * pill.inset
    readonly property real step: pill.markerSize + 3
    readonly property real markersEnd: pill.inset + pill.markerSize + (pill.kinds.length - 1) * pill.step
    readonly property real preferredWidth: pill.host.compact ? pill.host.diameter
        : pill.text === "" ? pill.markersEnd + pill.inset
        : Math.round(pill.markersEnd + 6 + words.width + pill.host.endPadding + 2)
    // In `Privacy.activeKinds` order, as the card lists its own.
    readonly property var heroItems: {
        const badges = [];
        for (let i = 0; i < markers.count; i++)
            badges.push(markers.itemAt(i));
        return badges;
    }

    Repeater {
        id: markers
        model: pill.kinds
        delegate: MaterialShapeWrappedMaterialSymbol {
            id: badge
            required property var modelData
            required property int index
            x: pill.inset + badge.index * pill.step
            anchors.verticalCenter: parent?.verticalCenter
            shape: MaterialShape.Shape.Circle
            implicitSize: pill.markerSize
            iconSize: Math.round(pill.markerSize * 0.66)
            padding: 2
            text: badge.modelData === "microphone" && Audio.source?.audio?.muted ? "mic_off" : Privacy.iconFor(String(badge.modelData))
            color: Appearance.colors.colTertiary
            colSymbol: Appearance.colors.colOnTertiary
            opacity: badge.index > 0 && pill.host.compact ? 0 : 1
            visible: opacity > 0
            Behavior on opacity {
                animation: Appearance.animation.elementMoveFast.numberAnimation.createObject(badge)
            }
        }
    }
    StyledText {
        id: words
        anchors.verticalCenter: parent.verticalCenter
        x: pill.markersEnd + (pill.preferredWidth - pill.markersEnd - pill.inset - words.width) / 2
        width: Math.min(words.implicitWidth, Math.round(pill.host.diameter * 4))
        text: pill.text
        textFormat: Text.PlainText
        elide: Text.ElideRight
        maximumLineCount: 1
        font.pixelSize: Appearance.font.pixelSize.small
        font.variableAxes: Object.assign({}, Appearance.font.variableAxes.main, { wght: 700 })
        color: pill.host.colText
        opacity: pill.host.compact ? 0 : 1
        visible: opacity > 0
        Behavior on opacity {
            animation: Appearance.animation.elementMoveFast.numberAnimation.createObject(words)
        }
    }
}
