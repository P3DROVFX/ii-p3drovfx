pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Effects
import qs.gallery

Item {
    id: root
    required property Item viewport
    required property real coveredHeight
    readonly property real feather: CalculatorStyle.navFeather

    // Fade the sharp content itself so translucent rows can't show through
    // the blurred copy. hideSource keeps pointer input on the Flickable.
    ShaderEffectSource {
        id: sharp
        width: root.viewport.width
        height: root.height
        sourceItem: root.viewport
        hideSource: true
        visible: false
    }
    EdgeFadeMask {
        x: root.viewport.x
        width: sharp.width
        height: sharp.height
        source: sharp
        endSolid: 1 - (root.coveredHeight + root.feather) / height
        endClear: 1 - root.coveredHeight / height
    }

    // Gallery's two blur passes only need the strip behind the navigation
    // and an extra sampling margin above the start of the transition.
    ShaderEffectSource {
        id: strip
        width: root.width
        height: root.coveredHeight + root.feather + 64
        sourceItem: root.viewport
        // Include both window gutters in the texture before filtering, so
        // the blur spreads past the cards without stretching the sharp rows.
        sourceRect: Qt.rect(-root.viewport.x, root.height - height, width, height)
        visible: false
    }
    component BlurPass: Item {
        id: pass
        required property real fadeStart
        required property real fadeEnd
        required property real strength
        required property int maximum
        anchors.bottom: parent.bottom
        width: strip.width
        height: strip.height
        layer.enabled: true
        layer.effect: EdgeFadeMask {
            startClear: 1 - pass.fadeStart / strip.height
            startSolid: 1 - pass.fadeEnd / strip.height
            endClear: 1.01
        }
        MultiEffect {
            anchors.fill: parent
            source: strip
            autoPaddingEnabled: false
            blurEnabled: true
            blurMax: parent.maximum
            blurMultiplier: 0.6
            blur: parent.strength
            saturation: 0.25
        }
    }
    BlurPass {
        fadeStart: root.coveredHeight + root.feather
        fadeEnd: root.coveredHeight
        maximum: 48
        strength: 0.45
    }
    BlurPass {
        fadeStart: root.coveredHeight + root.feather * 0.7
        fadeEnd: root.coveredHeight
        maximum: 64
        strength: 0.85
    }
}
