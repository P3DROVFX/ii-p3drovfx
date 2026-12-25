pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Window
import Quickshell.Widgets
import qs.modules.common
import qs.modules.common.widgets

/**
 * The pill most bubbles are: a glyph (or a figure) on a shape, and a word or two beside it
 * while it is in front. Behind another bubble, or with nothing to say, the marker alone.
 */
Item {
    id: pill
    required property var host

    property string symbol: ""
    /** Written on the marker in place of the glyph: a number worth reading on a circle too. */
    property string figure: ""
    /** A picture that fills the marker, in place of the glyph. */
    property string picture: ""
    readonly property bool pictured: pill.picture !== "" && (cover.item?.ready ?? false) && !pill.host.news?.icon
    property int shape: MaterialShape.Shape.Circle
    property string text: ""
    /** Digits that change: they hold their columns. */
    property bool tabular: false
    /** What is left, as a share, round the rim; -1 for no rim. */
    property real progress: -1
    property bool dimmed: false
    property color markerColor: Appearance.colors.colPrimary
    property color markerInk: Appearance.colors.colOnPrimary
    property color textColor: pill.host.colText
    property color rimColor: Appearance.colors.colPrimary
    readonly property alias marker: badge

    readonly property bool counts: pill.progress >= 0
    readonly property bool wide: pill.text !== "" && !pill.host.compact
    readonly property real markerInset: pill.counts ? rim.inset + 2 : Math.max(3, Math.round(pill.host.diameter * 0.14))
    readonly property real markerSize: pill.host.diameter - 2 * pill.markerInset
    readonly property real preferredWidth: pill.text === "" ? pill.host.diameter
        : Math.round(pill.markerInset + pill.markerSize + 6 + words.width + pill.host.endPadding + 2)
    readonly property var heroItems: [badge]

    PillRim {
        id: rim
        visible: pill.counts
        x: pill.host.toRight ? 0 : pill.width - rim.width
        width: Math.max(pill.host.diameter, pill.host.handOff > 0
            ? Math.min(pill.host.width, pill.host.revealedWidth) : pill.host.revealedWidth / pill.host.swell)
        height: pill.host.diameter
        progress: !pill.counts ? -1 : pill.host.news ? 1 : pill.progress
        rimColor: pill.rimColor
        chromeOpacity: 1 - Math.min(1, pill.host.handOff / 0.35)
    }

    MaterialShapeWrappedMaterialSymbol {
        id: badge
        x: pill.markerInset
        anchors.verticalCenter: parent.verticalCenter
        shape: pill.shape
        implicitSize: pill.markerSize
        iconSize: Math.round(pill.markerSize * 0.68)
        padding: 2
        text: pill.host.news?.icon ? pill.host.news.icon : pill.figure !== "" || pill.pictured ? "" : pill.symbol
        color: pill.markerColor
        colSymbol: pill.markerInk
        opacity: pill.dimmed ? 0.6 : 1
        Behavior on color {
            animation: Appearance.animation.elementMoveFast.colorAnimation.createObject(badge)
        }
        StyledText {
            anchors.centerIn: parent
            visible: pill.figure !== "" && !pill.host.news?.icon
            text: pill.figure
            font.family: Appearance.font.family.title
            font.pixelSize: Math.round(pill.markerSize * (pill.figure.length > 1 ? 0.56 : 0.66))
            font.variableAxes: ({ "wght": 800, "wdth": 96, "ROND": 100 })
            font.features: ({ "tnum": 1 })
            color: pill.markerInk
        }
        Loader {
            id: cover
            anchors.fill: parent
            active: pill.picture !== ""
            visible: pill.pictured
            sourceComponent: ClippingRectangle {
                readonly property bool ready: image.status === Image.Ready
                radius: width / 2
                color: "transparent"
                Image {
                    id: image
                    anchors.fill: parent
                    source: "file://" + pill.picture
                    sourceSize: Qt.size(Math.ceil(width * Screen.devicePixelRatio), Math.ceil(height * Screen.devicePixelRatio))
                    fillMode: Image.PreserveAspectCrop
                    asynchronous: true
                }
            }
        }
    }
    StyledText {
        id: words
        anchors.verticalCenter: parent.verticalCenter
        readonly property real from: pill.markerInset + pill.markerSize
        x: words.from + (pill.preferredWidth - words.from - pill.markerInset - words.width) / 2
        width: Math.min(words.implicitWidth, Math.round(pill.host.diameter * 4))
        text: pill.text
        textFormat: Text.PlainText
        elide: Text.ElideRight
        maximumLineCount: 1
        font.pixelSize: Appearance.font.pixelSize.small
        font.variableAxes: Object.assign({}, Appearance.font.variableAxes.main, { wght: 700 })
        font.features: pill.tabular ? ({ "tnum": 1 }) : ({})
        color: pill.textColor
        opacity: pill.wide ? (pill.dimmed ? 0.6 : 1) : 0
        visible: opacity > 0
        Behavior on opacity {
            animation: Appearance.animation.elementMoveFast.numberAnimation.createObject(words)
        }
    }
}
