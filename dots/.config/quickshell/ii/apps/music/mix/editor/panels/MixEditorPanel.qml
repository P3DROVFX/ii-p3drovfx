// Transition editor bottom panel host: switches with slide + fade between
// the Waves 3-column panel and the 2-column Curve/Effects panel without height jumps.
import QtQuick
import QtQuick.Layouts
import qs.services
import qs.music

Item {
    id: root

    property var ed: null

    implicitWidth: 1244
    readonly property bool narrow: width < 1104
    implicitHeight: root.isOff ? 194
        : root.isWaves ? wavesPanel.implicitHeight
        : root.narrow ? leftBox.leftHeight + 10 + rightPanel.implicitHeight
        : root.isFx ? 196 : 194
    clip: true

    readonly property bool isOff: Boolean(root.ed?.isNoMix || root.ed?.isHardCut)
    readonly property bool isWaves: !root.isOff && String(root.ed?.tool || "waves") === "waves"
    readonly property bool isCurve: !root.isOff && !root.isWaves
    readonly property bool isFx: String(root.ed?.tool || "") === "fx"

    // Waves panel
    MixEditorWavesPanel {
        id: wavesPanel
        ed: root.ed
        width: root.width
        height: implicitHeight
        y: root.isWaves ? 0 : 12
        opacity: root.isWaves ? 1.0 : 0.0
        visible: opacity > 0.01

        Behavior on opacity {
            enabled: MusicStyle.animate
            NumberAnimation { duration: MusicStyle.motionFast.duration; easing.type: Easing.OutCubic }
        }
        Behavior on y {
            enabled: MusicStyle.animate
            NumberAnimation { duration: MusicStyle.motionFast.duration; easing.type: Easing.OutCubic }
        }
    }

    // 2-column Curve / Effects panel
    GridLayout {
        id: curveRow
        width: root.width
        columns: root.narrow ? 1 : 2
        columnSpacing: 10
        rowSpacing: 10
        y: root.isCurve ? 0 : 12
        opacity: root.isCurve ? 1.0 : 0.0
        visible: opacity > 0.01

        Behavior on opacity {
            enabled: MusicStyle.animate
            NumberAnimation { duration: MusicStyle.motionFast.duration; easing.type: Easing.OutCubic }
        }
        Behavior on y {
            enabled: MusicStyle.animate
            NumberAnimation { duration: MusicStyle.motionFast.duration; easing.type: Easing.OutCubic }
        }

        // Left column: sub-presets (Volume/EQ/Filter) OR Effects chain/tiles
        Item {
            id: leftBox
            readonly property real leftHeight: root.isFx ? 196 : curveLeft.implicitHeight
            Layout.preferredWidth: root.narrow ? root.width : Math.min(620, root.width - 10 - 614)
            Layout.preferredHeight: leftHeight

            MixEditorCurveLeft {
                id: curveLeft
                ed: root.ed
                anchors.left: parent.left
                anchors.right: parent.right
                anchors.top: parent.top
                height: implicitHeight
                opacity: !root.isFx ? 1.0 : 0.0
                visible: opacity > 0.01

                Behavior on opacity {
                    enabled: MusicStyle.animate
                    NumberAnimation { duration: MusicStyle.motionFast.duration; easing.type: Easing.OutCubic }
                }
            }

            MixEditorFxLeft {
                ed: root.ed
                anchors.left: parent.left
                anchors.right: parent.right
                anchors.top: parent.top
                height: 196
                opacity: root.isFx ? 1.0 : 0.0
                visible: opacity > 0.01

                Behavior on opacity {
                    enabled: MusicStyle.animate
                    NumberAnimation { duration: MusicStyle.motionFast.duration; easing.type: Easing.OutCubic }
                }
            }
        }

        // Right column: editing controls
        MixEditorCurveRight {
            id: rightPanel
            ed: root.ed
            Layout.fillWidth: true
            Layout.alignment: Qt.AlignTop
            Layout.preferredHeight: root.narrow ? implicitHeight : root.isFx ? 196 : 194
        }
    }

    // Nothing overlaps: say what happens instead of showing dead controls.
    Rectangle {
        width: root.width
        height: 194
        radius: 28
        color: MusicStyle.colLayer1
        y: root.isOff ? 0 : 12
        opacity: root.isOff ? 1.0 : 0.0
        visible: opacity > 0.01

        Behavior on opacity {
            enabled: MusicStyle.animate
            NumberAnimation { duration: MusicStyle.motionFast.duration; easing.type: Easing.OutCubic }
        }
        Behavior on y {
            enabled: MusicStyle.animate
            NumberAnimation { duration: MusicStyle.motionFast.duration; easing.type: Easing.OutCubic }
        }

        // Kept while the card fades out, so the text does not change on the way.
        property bool noMix: false
        readonly property bool liveNoMix: Boolean(root.ed?.isNoMix)
        Component.onCompleted: noMix = liveNoMix
        onLiveNoMixChanged: if (root.isOff) noMix = liveNoMix
        Connections {
            target: root
            function onIsOffChanged() { if (root.isOff) offCard.noMix = offCard.liveNoMix; }
        }
        id: offCard

        Column {
            anchors { left: parent.left; right: parent.right; verticalCenter: parent.verticalCenter; leftMargin: 32; rightMargin: 32 }

            MusicText {
                width: parent.width
                text: offCard.noMix ? Translation.tr("No mix") : Translation.tr("Hard cut")
                font.pixelSize: 40
                axes: MusicStyle.axesMixOrganizeTitle
                color: MusicStyle.colOnSurface
                elide: Text.ElideRight
            }
            MusicText {
                width: parent.width
                text: (offCard.noMix
                    ? Translation.tr("%1 plays to its last second, and only then %2 starts.")
                    : Translation.tr("%2 comes in the moment %1 ends. The silence at the end is trimmed."))
                    .replace("%1", String(root.ed?.fromTrack?.title || "")).replace("%2", String(root.ed?.toTrack?.title || ""))
                    + " " + Translation.tr("Pick a length or a style to mix again.")
                textFormat: Text.PlainText
                font.pixelSize: 16
                wrapMode: Text.Wrap
                color: MusicStyle.colOnSurfaceVariant
            }
        }
    }
}
