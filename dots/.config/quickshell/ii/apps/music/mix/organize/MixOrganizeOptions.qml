pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Layouts
import QtQuick.Shapes
import qs.modules.common.widgets
import qs.services
import qs.music

// Left option rail on wide windows, or horizontal scrolling strip on narrow windows.
Item {
    id: root

    property string playlistTitle: ""
    property string goal: "smooth"
    property bool fromCurrent: true
    property string anchorTitle: ""
    property bool hasAnchor: true
    property bool narrow: false

    signal backRequested()
    signal optionPicked(string goal, bool fromCurrent)

    readonly property var energyOptions: [
        {
            id: "rise",
            label: Translation.tr("Club climb"),
            desc: Translation.tr("Warms up and builds to the peak"),
            path: [
                { t: "M", x: 2, y: 26 },
                { t: "C", x1: 20, y1: 26, x2: 30, y2: 4, x: 50, y: 4 }
            ]
        },
        {
            id: "wave",
            label: Translation.tr("Roller coaster"),
            desc: Translation.tr("Peaks and breathers"),
            path: [
                { t: "M", x: 2, y: 20 },
                { t: "C", x1: 8, y1: 2, x2: 14, y2: 2, x: 19, y: 15 },
                { t: "C", x1: 24, y1: 28, x2: 31, y2: 28, x: 36, y: 14 },
                { t: "C", x1: 41, y1: 2, x2: 46, y2: 2, x: 50, y: 8 }
            ]
        },
        {
            id: "harmonic",
            label: Translation.tr("Pure harmony"),
            desc: Translation.tr("Neighboring keys, all smooth"),
            path: [
                { t: "M", x: 2, y: 15 },
                { t: "C", x1: 18, y1: 11, x2: 34, y2: 19, x: 50, y: 15 }
            ]
        },
        {
            id: "cooldown",
            label: Translation.tr("End of night"),
            desc: Translation.tr("Winds down slowly"),
            path: [
                { t: "M", x: 2, y: 4 },
                { t: "C", x1: 20, y1: 4, x2: 32, y2: 26, x: 50, y: 26 }
            ]
        }
    ]

    readonly property var fitOptions: [
        {
            id: "smooth_full",
            goal: "smooth",
            fromCurrent: false,
            icon: "all_inclusive",
            label: Translation.tr("Full set"),
            desc: Translation.tr("May change the first song"),
            enabled: true
        },
        {
            id: "smooth_cur",
            goal: "smooth",
            fromCurrent: true,
            icon: "play_circle",
            label: Translation.tr("From current"),
            desc: root.anchorTitle.length > 0
                ? Translation.tr("%1 stays as opener").arg(root.anchorTitle)
                : Translation.tr("Keeps the current song first"),
            enabled: root.hasAnchor
        }
    ]

    implicitWidth: root.narrow ? 600 : 316
    implicitHeight: root.narrow ? narrowCol.implicitHeight : wideCol.implicitHeight

    component OptionCard: RippleButton {
        id: card
        property bool active: false
        property bool isFirst: false
        property bool isLast: false
        property bool compact: false
        property string titleText: ""
        property string descText: ""
        property string iconSymbol: ""
        property var curvePath: null

        readonly property real outerR: 23
        readonly property real innerR: 6
        readonly property real pillR: 30

        implicitHeight: compact ? 64 : 72
        implicitWidth: compact ? Math.max(200, cardRow.implicitWidth + 32) : 316
        activeFocusOnTab: true

        topLeftRadius: compact ? pillR : ((active || isFirst) ? (active ? pillR : outerR) : innerR)
        topRightRadius: compact ? pillR : ((active || isFirst) ? (active ? pillR : outerR) : innerR)
        bottomLeftRadius: compact ? pillR : ((active || isLast) ? (active ? pillR : outerR) : innerR)
        bottomRightRadius: compact ? pillR : ((active || isLast) ? (active ? pillR : outerR) : innerR)

        Behavior on topLeftRadius { enabled: MusicStyle.animate; NumberAnimation { duration: MusicStyle.motionFast.duration; easing.type: Easing.OutCubic } }
        Behavior on topRightRadius { enabled: MusicStyle.animate; NumberAnimation { duration: MusicStyle.motionFast.duration; easing.type: Easing.OutCubic } }
        Behavior on bottomLeftRadius { enabled: MusicStyle.animate; NumberAnimation { duration: MusicStyle.motionFast.duration; easing.type: Easing.OutCubic } }
        Behavior on bottomRightRadius { enabled: MusicStyle.animate; NumberAnimation { duration: MusicStyle.motionFast.duration; easing.type: Easing.OutCubic } }

        colBackground: active ? MusicStyle.colPrimary : MusicStyle.colLayer2
        colBackgroundHover: active ? MusicStyle.colPrimaryHover : MusicStyle.colSurfaceHighHover
        colRipple: active ? MusicStyle.colPrimaryActive : MusicStyle.colSurfaceHighActive

        Accessible.role: Accessible.RadioButton
        Accessible.checked: card.active
        Accessible.name: card.titleText + (card.descText ? ", " + card.descText : "")

        contentItem: Row {
            id: cardRow
            anchors.fill: parent
            anchors.leftMargin: 18
            anchors.rightMargin: 18
            spacing: 16

            Item {
                width: card.compact ? 36 : 52
                height: 30
                anchors.verticalCenter: parent.verticalCenter

                Shape {
                    visible: card.curvePath !== null
                    anchors.centerIn: parent
                    width: 52
                    height: 30
                    scale: card.compact ? 0.72 : 1.0
                    preferredRendererType: Shape.CurveRenderer

                    ShapePath {
                        fillColor: "transparent"
                        strokeColor: card.active ? MusicStyle.colOnPrimary : MusicStyle.colOnSurface
                        strokeWidth: 4
                        capStyle: ShapePath.RoundCap
                        joinStyle: ShapePath.RoundJoin

                        startX: (card.curvePath && card.curvePath.length > 0) ? card.curvePath[0].x : 0
                        startY: (card.curvePath && card.curvePath.length > 0) ? card.curvePath[0].y : 15

                        PathCubic {
                            x: (card.curvePath && card.curvePath.length > 1) ? card.curvePath[1].x : 50
                            y: (card.curvePath && card.curvePath.length > 1) ? card.curvePath[1].y : 15
                            control1X: (card.curvePath && card.curvePath.length > 1) ? card.curvePath[1].x1 : 20
                            control1Y: (card.curvePath && card.curvePath.length > 1) ? card.curvePath[1].y1 : 15
                            control2X: (card.curvePath && card.curvePath.length > 1) ? card.curvePath[1].x2 : 30
                            control2Y: (card.curvePath && card.curvePath.length > 1) ? card.curvePath[1].y2 : 15
                        }
                        PathCubic {
                            x: (card.curvePath && card.curvePath.length > 2) ? card.curvePath[2].x : ((card.curvePath && card.curvePath.length > 1) ? card.curvePath[1].x : 50)
                            y: (card.curvePath && card.curvePath.length > 2) ? card.curvePath[2].y : ((card.curvePath && card.curvePath.length > 1) ? card.curvePath[1].y : 15)
                            control1X: (card.curvePath && card.curvePath.length > 2) ? card.curvePath[2].x1 : ((card.curvePath && card.curvePath.length > 1) ? card.curvePath[1].x : 50)
                            control1Y: (card.curvePath && card.curvePath.length > 2) ? card.curvePath[2].y1 : ((card.curvePath && card.curvePath.length > 1) ? card.curvePath[1].y : 15)
                            control2X: (card.curvePath && card.curvePath.length > 2) ? card.curvePath[2].x2 : ((card.curvePath && card.curvePath.length > 1) ? card.curvePath[1].x : 50)
                            control2Y: (card.curvePath && card.curvePath.length > 2) ? card.curvePath[2].y2 : ((card.curvePath && card.curvePath.length > 1) ? card.curvePath[1].y : 15)
                        }
                        PathCubic {
                            x: (card.curvePath && card.curvePath.length > 3) ? card.curvePath[3].x : ((card.curvePath && card.curvePath.length > 2) ? card.curvePath[2].x : ((card.curvePath && card.curvePath.length > 1) ? card.curvePath[1].x : 50))
                            y: (card.curvePath && card.curvePath.length > 3) ? card.curvePath[3].y : ((card.curvePath && card.curvePath.length > 2) ? card.curvePath[2].y : ((card.curvePath && card.curvePath.length > 1) ? card.curvePath[1].y : 15))
                            control1X: (card.curvePath && card.curvePath.length > 3) ? card.curvePath[3].x1 : ((card.curvePath && card.curvePath.length > 2) ? card.curvePath[2].x : ((card.curvePath && card.curvePath.length > 1) ? card.curvePath[1].x : 50))
                            control1Y: (card.curvePath && card.curvePath.length > 3) ? card.curvePath[3].y1 : ((card.curvePath && card.curvePath.length > 2) ? card.curvePath[2].y : ((card.curvePath && card.curvePath.length > 1) ? card.curvePath[1].y : 15))
                            control2X: (card.curvePath && card.curvePath.length > 3) ? card.curvePath[3].x2 : ((card.curvePath && card.curvePath.length > 2) ? card.curvePath[2].x : ((card.curvePath && card.curvePath.length > 1) ? card.curvePath[1].x : 50))
                            control2Y: (card.curvePath && card.curvePath.length > 3) ? card.curvePath[3].y2 : ((card.curvePath && card.curvePath.length > 2) ? card.curvePath[2].y : ((card.curvePath && card.curvePath.length > 1) ? card.curvePath[1].y : 15))
                        }
                    }
                }

                MusicIcon {
                    visible: card.iconSymbol.length > 0
                    anchors.centerIn: parent
                    symbol: card.iconSymbol
                    size: 28
                    filled: MusicStyle.mixIconFilled
                    color: card.active ? MusicStyle.colOnPrimary : MusicStyle.colOnSurface
                }
            }

            Column {
                anchors.verticalCenter: parent.verticalCenter
                width: card.compact ? Math.min(200, Math.max(120, Math.max(tLbl.implicitWidth, dLbl.implicitWidth))) : (card.width - 36 - 52 - 16)
                spacing: 1

                MusicText {
                    id: tLbl
                    width: parent.width
                    elide: Text.ElideRight
                    text: card.titleText
                    font.pixelSize: 16
                    font.weight: 700
                    lineHeightMode: Text.FixedHeight
                    lineHeight: 22
                    color: card.active ? MusicStyle.colOnPrimary : MusicStyle.colOnSurface
                }
                MusicText {
                    id: dLbl
                    width: parent.width
                    elide: Text.ElideRight
                    text: card.descText
                    font.pixelSize: 13
                    font.weight: 450
                    lineHeightMode: Text.FixedHeight
                    lineHeight: 17
                    color: card.active ? MusicStyle.colOnPrimary : MusicStyle.colOnSurface
                    opacity: 0.86
                }
            }
        }

        MusicFocusRing { target: card }
    }

    // Wide layout (prototype exact left rail)
    Column {
        id: wideCol
        visible: !root.narrow
        width: parent.width
        spacing: 0

        RowLayout {
            width: parent.width
            spacing: 10

            MusicIconButton {
                symbol: "arrow_back"
                label: Translation.tr("Back to playlist")
                size: 44
                kind: "tonal"
                onClicked: root.backRequested()
            }

            MusicText {
                Layout.fillWidth: true
                elide: Text.ElideRight
                text: root.playlistTitle
                font.pixelSize: 15
                font.weight: 600
                color: MusicStyle.colSubtext
            }
        }

        Item { width: 1; height: 14 }

        MusicText {
            width: parent.width
            height: 108
            text: Translation.tr("Organize\nthe set")
            font.pixelSize: 60
            font.letterSpacing: -3.2
            lineHeightMode: Text.FixedHeight
            lineHeight: 54
            verticalAlignment: Text.AlignTop
            axes: MusicStyle.axesMixOrganizeTitle
            color: MusicStyle.colOnSecondaryContainer
        }

        Item { width: 1; height: 20 }

        MusicText {
            x: 4
            width: parent.width - 4
            height: 20
            text: Translation.tr("By energy")
            font.pixelSize: 14
            font.weight: 700
            lineHeightMode: Text.FixedHeight
            lineHeight: 20
            color: MusicStyle.colSubtext
        }

        Item { width: 1; height: 8 }

        Column {
            width: parent.width
            spacing: MusicStyle.mixGroupGap

            Repeater {
                model: root.energyOptions
                delegate: OptionCard {
                    required property var modelData
                    required property int index
                    width: wideCol.width
                    active: root.goal === modelData.id
                    isFirst: index === 0
                    isLast: index === root.energyOptions.length - 1
                    titleText: modelData.label
                    descText: modelData.desc
                    curvePath: modelData.path
                    onClicked: root.optionPicked(modelData.id, root.fromCurrent)
                }
            }
        }

        Item { width: 1; height: 16 }

        MusicText {
            x: 4
            width: parent.width - 4
            height: 20
            text: Translation.tr("By best fit")
            font.pixelSize: 14
            font.weight: 700
            lineHeightMode: Text.FixedHeight
            lineHeight: 20
            color: MusicStyle.colSubtext
        }

        Item { width: 1; height: 8 }

        Column {
            width: parent.width
            spacing: MusicStyle.mixGroupGap

            Repeater {
                model: root.fitOptions
                delegate: OptionCard {
                    required property var modelData
                    required property int index
                    width: wideCol.width
                    active: root.goal === "smooth" && root.fromCurrent === Boolean(modelData.fromCurrent)
                    enabled: modelData.enabled !== false
                    opacity: enabled ? 1 : 0.42
                    isFirst: index === 0
                    isLast: index === root.fitOptions.length - 1
                    titleText: modelData.label
                    descText: modelData.desc
                    iconSymbol: modelData.icon
                    onClicked: root.optionPicked("smooth", Boolean(modelData.fromCurrent))
                }
            }
        }
    }

    // Narrow layout (options on top in a scrolling strip)
    Column {
        id: narrowCol
        visible: root.narrow
        width: parent.width
        spacing: 10

        RowLayout {
            width: parent.width
            spacing: 10

            MusicIconButton {
                symbol: "arrow_back"
                label: Translation.tr("Back to playlist")
                size: 40
                kind: "tonal"
                onClicked: root.backRequested()
            }

            MusicText {
                text: Translation.tr("Organize the set")
                font.pixelSize: 28
                font.letterSpacing: -0.6
                axes: MusicStyle.axesMixNumber
                color: MusicStyle.colOnSecondaryContainer
                Layout.fillWidth: true
                elide: Text.ElideRight
            }
        }

        Flickable {
            width: parent.width
            height: 68
            contentWidth: stripRow.implicitWidth
            clip: true
            boundsBehavior: Flickable.StopAtBounds

            Row {
                id: stripRow
                spacing: 6

                Repeater {
                    model: root.energyOptions
                    delegate: OptionCard {
                        required property var modelData
                        compact: true
                        active: root.goal === modelData.id
                        titleText: modelData.label
                        descText: modelData.desc
                        curvePath: modelData.path
                        onClicked: root.optionPicked(modelData.id, root.fromCurrent)
                    }
                }

                Repeater {
                    model: root.fitOptions
                    delegate: OptionCard {
                        required property var modelData
                        compact: true
                        active: root.goal === "smooth" && root.fromCurrent === Boolean(modelData.fromCurrent)
                        enabled: modelData.enabled !== false
                        opacity: enabled ? 1 : 0.42
                        titleText: modelData.label
                        descText: modelData.desc
                        iconSymbol: modelData.icon
                        onClicked: root.optionPicked("smooth", Boolean(modelData.fromCurrent))
                    }
                }
            }
        }
    }
}
