pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Effects
import qs.music

// Progressive blur at the top and bottom of a page that runs under the floating chrome: the
// Gallery viewer's zoom effect (two MultiEffect passes through the edge fade shader). The sharp
// page is faded out where the blur takes over, since its translucent cards would show through.
// Sits over `viewport`, with the same geometry. Needs a GPU scene graph.
Item {
    id: root
    required property Flickable viewport
    property real topCovered: 0       // height under the header
    property real bottomCovered: 0    // height from the foot to the top of the player
    // Room at the page's sides, out to the window's edges: a strip that ends sooner cuts the
    // blur (and the scrim, over a translucent window) in a straight line.
    property real leftGutter: 0
    property real rightGutter: 0
    property real topShown: 1         // 0 clears the header band (Now Playing opens below it)
    readonly property real feather: MusicStyle.edgeBlurFeather

    // Nothing hidden past an edge: its transition stays off the content resting there.
    readonly property real topAmount: Math.max(0, Math.min(1,
        (viewport.contentY - viewport.originY) / feather))
    readonly property real bottomAmount: Math.max(0, Math.min(1,
        (viewport.originY + viewport.contentHeight + viewport.bottomMargin - viewport.height - viewport.contentY) / feather))

    ShaderEffectSource {
        id: sharp
        anchors.fill: parent
        sourceItem: root.viewport
        hideSource: true
        visible: false
    }
    EdgeFade {
        anchors.fill: parent
        source: sharp
        startClear: root.topCovered * (1 - (1 - MusicStyle.edgeBlurSolid) * root.topShown) / height
        startSolid: (root.topCovered + root.feather * root.topAmount) / height
        endSolid: 1 - (root.bottomCovered + root.feather * root.bottomAmount) / height
        endClear: 1 - root.bottomCovered * MusicStyle.edgeBlurSolid / height
    }

    BlurEdge {
        anchors.top: parent.top
        covered: root.topCovered
        amount: root.topAmount
        // Comes in with the scroll: at rest the first row must not glow into the header.
        opacity: root.topShown * root.topAmount
    }
    BlurEdge {
        anchors.bottom: parent.bottom
        atBottom: true
        covered: root.bottomCovered
        amount: root.bottomAmount
    }

    component EdgeFade: ShaderEffect {
        property var source
        property real startClear: -0.01
        property real startSolid: 0
        property real endSolid: 1
        property real endClear: 1.01
        readonly property real vertical: 1
        fragmentShader: Qt.resolvedUrl("shaders/edgeFadeMask.frag.qsb")
    }

    // Only the strip at the edge is filtered, plus a margin for the blur to sample.
    component BlurEdge: Item {
        id: stripEdge
        property bool atBottom: false
        required property real covered
        required property real amount
        x: -root.leftGutter
        width: root.width + root.leftGutter + root.rightGutter
        height: Math.min(root.height, covered + root.feather + MusicStyle.edgeBlurMargin)
        visible: opacity > 0

        ShaderEffectSource {
            id: stripSource
            anchors.fill: parent
            sourceItem: root.viewport
            sourceRect: Qt.rect(-root.leftGutter, stripEdge.atBottom ? root.height - stripEdge.height : 0, stripEdge.width, stripEdge.height)
            visible: false
        }
        BlurPass { edge: stripEdge; strip: stripSource; reach: 1; maximum: 48; strength: 0.45 }
        BlurPass { edge: stripEdge; strip: stripSource; reach: 0.6; maximum: 64; strength: 0.85 }

        // Keeps the chrome readable over bright covers.
        Rectangle {
            id: scrim
            readonly property color ink: MusicStyle.colBackground
            readonly property color strong: Qt.rgba(ink.r, ink.g, ink.b, MusicStyle.edgeBlurScrim)
            readonly property color soft: Qt.rgba(ink.r, ink.g, ink.b, MusicStyle.edgeBlurScrim * 0.4)
            readonly property color none: Qt.rgba(ink.r, ink.g, ink.b, 0)
            anchors.left: parent.left
            anchors.right: parent.right
            y: stripEdge.atBottom ? stripEdge.height - height : 0
            height: stripEdge.covered + root.feather
            opacity: stripEdge.amount
            gradient: Gradient {
                GradientStop { position: 0; color: stripEdge.atBottom ? scrim.none : scrim.strong }
                GradientStop { position: 0.5; color: scrim.soft }
                GradientStop { position: 1; color: stripEdge.atBottom ? scrim.strong : scrim.none }
            }
        }
    }

    component BlurPass: Item {
        id: pass
        required property BlurEdge edge
        required property Item strip
        required property real reach
        required property int maximum
        required property real strength
        readonly property real solid: pass.edge.covered * MusicStyle.edgeBlurSolid / pass.edge.height
        readonly property real clear: (pass.edge.covered + root.feather * reach * pass.edge.amount) / pass.edge.height
        anchors.fill: parent
        layer.enabled: true
        layer.effect: EdgeFade {
            startClear: pass.edge.atBottom ? 1 - pass.clear : -0.01
            startSolid: pass.edge.atBottom ? 1 - pass.solid : 0
            endSolid: pass.edge.atBottom ? 1 : pass.solid
            endClear: pass.edge.atBottom ? 1.01 : pass.clear
        }
        MultiEffect {
            anchors.fill: parent
            source: pass.strip
            autoPaddingEnabled: false
            blurEnabled: true
            blurMax: pass.maximum
            blur: pass.strength
            saturation: 0.25
        }
    }
}
