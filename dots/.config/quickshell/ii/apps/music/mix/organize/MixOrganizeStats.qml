pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Layouts
import qs.services
import qs.music

// Three stat summary cards across the top of the Organize page with animated counting numbers.
Item {
    id: root

    property real targetReductionPct: 0
    property real targetBpmBefore: 0
    property real targetBpmAfter: 0
    property int targetHarmonic: 0
    property int totalPairs: 0
    property bool hasPlan: false
    property bool narrow: false
    property bool loading: false

    // An order can also come out no better: say it with the right sign.
    readonly property bool worse: root.targetReductionPct < -0.5
    readonly property bool better: root.targetReductionPct > 0.5
    readonly property color pctColor: root.better || !root.hasPlan ? MusicStyle.colPrimaryContainer : MusicStyle.colSurfaceHighest
    readonly property color pctFg: root.better || !root.hasPlan ? MusicStyle.colOnPrimaryContainer : MusicStyle.colOnSurface
    readonly property string pctText: {
        const v = Math.round(root.animPct);
        return v === 0 ? "0%" : (v > 0 ? "−" : "+") + Math.abs(v) + "%";
    }

    // Animated display numbers
    property real animPct: targetReductionPct
    property real animBpmBefore: targetBpmBefore
    property real animBpmAfter: targetBpmAfter
    property real animHarmonic: targetHarmonic

    Behavior on animPct {
        enabled: MusicStyle.animate
        NumberAnimation { duration: 420; easing.type: Easing.OutCubic }
    }
    Behavior on animBpmBefore {
        enabled: MusicStyle.animate
        NumberAnimation { duration: 420; easing.type: Easing.OutCubic }
    }
    Behavior on animBpmAfter {
        enabled: MusicStyle.animate
        NumberAnimation { duration: 420; easing.type: Easing.OutCubic }
    }
    Behavior on animHarmonic {
        enabled: MusicStyle.animate
        NumberAnimation { duration: 420; easing.type: Easing.OutCubic }
    }

    implicitHeight: root.narrow ? narrowCol.implicitHeight : 82

    component StatCard: Rectangle {
        property color cardColor: MusicStyle.colPrimaryContainer
        property color fgColor: MusicStyle.colOnPrimaryContainer
        property string valueText: ""
        property string labelText: ""
        property real leftR: 8
        property real rightR: 8

        topLeftRadius: leftR
        bottomLeftRadius: leftR
        topRightRadius: rightR
        bottomRightRadius: rightR
        color: cardColor
        Behavior on color {
            enabled: MusicStyle.animate
            ColorAnimation { duration: MusicStyle.motionFast.duration }
        }
        opacity: (root.loading && root.hasPlan) ? 0.88 : 1.0
        Behavior on opacity {
            enabled: MusicStyle.animate
            NumberAnimation { duration: MusicStyle.motionFast.duration }
        }

        // Skeleton shown before the first plan arrives
        Row {
            visible: !root.hasPlan
            anchors.verticalCenter: parent.verticalCenter
            anchors.left: parent.left
            anchors.leftMargin: 20
            spacing: 14

            Rectangle {
                anchors.verticalCenter: parent.verticalCenter
                width: root.narrow ? 72 : 96
                height: root.narrow ? 28 : 38
                radius: 12
                color: Qt.rgba(fgColor.r, fgColor.g, fgColor.b, 0.22)
            }
            Column {
                anchors.verticalCenter: parent.verticalCenter
                spacing: 6
                Rectangle { width: root.narrow ? 64 : 84; height: 10; radius: 5; color: Qt.rgba(fgColor.r, fgColor.g, fgColor.b, 0.16) }
                Rectangle { width: root.narrow ? 48 : 60; height: 10; radius: 5; color: Qt.rgba(fgColor.r, fgColor.g, fgColor.b, 0.16) }
            }
        }

        Row {
            visible: root.hasPlan
            anchors.verticalCenter: parent.verticalCenter
            anchors.left: parent.left
            anchors.right: parent.right
            anchors.leftMargin: 20
            anchors.rightMargin: 16
            spacing: 14

            MusicText {
                anchors.verticalCenter: parent.verticalCenter
                text: valueText
                font.pixelSize: root.narrow ? 28 : 40
                font.letterSpacing: -1
                font.features: ({ "tnum": 1 })
                lineHeightMode: Text.FixedHeight
                lineHeight: root.narrow ? 32 : 44
                axes: MusicStyle.axesMixNumber
                color: fgColor
            }

            MusicText {
                anchors.verticalCenter: parent.verticalCenter
                width: Math.max(40, parent.width - x)
                text: labelText
                font.pixelSize: root.narrow ? 12 : 14
                font.weight: 600
                lineHeightMode: Text.FixedHeight
                lineHeight: root.narrow ? 16 : 18
                wrapMode: Text.WordWrap
                color: fgColor
            }
        }
    }

    RowLayout {
        visible: !root.narrow
        anchors.fill: parent
        spacing: MusicStyle.mixGroupGap

        StatCard {
            Layout.fillWidth: true
            Layout.preferredHeight: 82
            leftR: 32
            rightR: 8
            cardColor: root.pctColor
            fgColor: root.pctFg
            valueText: root.pctText
            labelText: root.worse ? Translation.tr("more jumps\nbetween songs") : Translation.tr("fewer jumps\nbetween songs")
        }

        StatCard {
            Layout.fillWidth: true
            Layout.preferredHeight: 82
            leftR: 8
            rightR: 8
            cardColor: MusicStyle.colSecondaryContainer
            fgColor: MusicStyle.colOnSecondaryContainer
            valueText: ""
            labelText: ""

            Row {
                visible: root.hasPlan
                anchors.verticalCenter: parent.verticalCenter
                anchors.left: parent.left
                anchors.right: parent.right
                anchors.leftMargin: 20
                anchors.rightMargin: 16
                spacing: 14

                Row {
                    anchors.verticalCenter: parent.verticalCenter
                    spacing: 13

                    MusicText {
                        anchors.verticalCenter: parent.verticalCenter
                        text: String(Math.round(root.animBpmBefore))
                        font.pixelSize: 40
                        font.letterSpacing: -1
                        font.features: ({ "tnum": 1 })
                        lineHeightMode: Text.FixedHeight
                        lineHeight: 44
                        axes: MusicStyle.axesMixNumber
                        color: MusicStyle.colOnSecondaryContainer
                    }
                    MusicText {
                        anchors.verticalCenter: parent.verticalCenter
                        text: "→"
                        font.pixelSize: 32
                        font.weight: 600
                        color: MusicStyle.colOnSecondaryContainer
                    }
                    MusicText {
                        anchors.verticalCenter: parent.verticalCenter
                        text: String(Math.round(root.animBpmAfter))
                        font.pixelSize: 40
                        font.letterSpacing: -1
                        font.features: ({ "tnum": 1 })
                        lineHeightMode: Text.FixedHeight
                        lineHeight: 44
                        axes: MusicStyle.axesMixNumber
                        color: MusicStyle.colOnSecondaryContainer
                    }
                }

                MusicText {
                    anchors.verticalCenter: parent.verticalCenter
                    width: Math.max(40, parent.width - x)
                    text: Translation.tr("BPM\naverage gap")
                    font.pixelSize: 14
                    font.weight: 600
                    lineHeightMode: Text.FixedHeight
                    lineHeight: 18
                    wrapMode: Text.WordWrap
                    color: MusicStyle.colOnSecondaryContainer
                }
            }
        }

        StatCard {
            Layout.fillWidth: true
            Layout.preferredHeight: 82
            leftR: 8
            rightR: 32
            cardColor: MusicStyle.colTertiaryContainer
            fgColor: MusicStyle.colOnTertiaryContainer
            valueText: Translation.tr("%1 of %2").arg(Math.round(root.animHarmonic)).arg(root.totalPairs)
            labelText: Translation.tr("harmonic\npairs")
        }
    }

    Column {
        id: narrowCol
        visible: root.narrow
        width: parent.width
        spacing: MusicStyle.mixGroupGap

        StatCard {
            width: parent.width
            height: 62
            leftR: 24
            rightR: 24
            cardColor: root.pctColor
            fgColor: root.pctFg
            valueText: root.pctText
            labelText: root.worse ? Translation.tr("more jumps between songs") : Translation.tr("fewer jumps between songs")
        }

        Row {
            width: parent.width
            spacing: MusicStyle.mixGroupGap

            StatCard {
                width: (parent.width - MusicStyle.mixGroupGap) / 2
                height: 62
                leftR: 24
                rightR: 8
                cardColor: MusicStyle.colSecondaryContainer
                fgColor: MusicStyle.colOnSecondaryContainer
                valueText: Math.round(root.animBpmBefore) + "→" + Math.round(root.animBpmAfter)
                labelText: Translation.tr("BPM gap")
            }

            StatCard {
                width: (parent.width - MusicStyle.mixGroupGap) / 2
                height: 62
                leftR: 8
                rightR: 24
                cardColor: MusicStyle.colTertiaryContainer
                fgColor: MusicStyle.colOnTertiaryContainer
                valueText: Translation.tr("%1/%2").arg(Math.round(root.animHarmonic)).arg(root.totalPairs)
                labelText: Translation.tr("harmonic")
            }
        }
    }
}
