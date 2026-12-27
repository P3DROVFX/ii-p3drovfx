pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Layouts
import qs.music
import qs.services

Rectangle {
    id: root
    required property var stage
    readonly property var live: stage.playback
    readonly property color ink: stage.terrain ? stage.accentInk : stage.textColor
    readonly property color fill: stage.terrain ? stage.accentInk : stage.accent
    readonly property color fillInk: stage.terrain ? stage.accent : stage.accentInk
    readonly property color track: stage.terrain ? Qt.alpha(ink, 0.23) : Qt.tint(stage.deskSurface, Qt.alpha(stage.accent, 0.14))
    property string selection: ""
    readonly property string chosen: selection || stage.overlay.preset
    onVisibleChanged: if (!visible) selection = ""
    readonly property bool rejoin: chosen !== stage.overlay.preset && chosen.length > 0
    radius: 32
    color: stage.terrain ? Qt.darker(stage.accent, 1.3) : Qt.alpha(stage.deskSurface, 1)
    clip: true

    // Share the full desk's preset curves, effect definitions and live readouts.
    MixDeskStyleStrip { id: styles; visible: false }
    MixDeskFxPads { id: effects; visible: false }
    MixDeskSliders { id: sliders; visible: false; baseBpmA: root.stage.bpm }

    component Label: MusicText {
        color: root.ink
        font.pixelSize: 15
        font.weight: 650
        elide: Text.ElideRight
        verticalAlignment: Text.AlignVCenter
    }
    component Button: NowPlayingStageButton {
        bg: root.stage.terrain ? root.track : root.stage.glass ? root.stage.np.npPal.row : root.stage.tone
        ink: root.stage.terrain ? root.ink : root.stage.toneInk
        selectedBg: root.fill
        selectedInk: root.fillInk
        iconPx: 19
        pad: 4
    }
    component Band: Column {
        id: band
        required property string key
        required property string name
        required property real value
        property real saved: 1
        readonly property bool muted: value === 0
        spacing: 6
        function edit(v: real): void {
            root.live.setLiveControl({[key]: Math.round(Math.max(0, Math.min(1.4, v)) * 100) / 100});
        }
        Label {
            width: parent.width
            height: 22
            text: band.muted ? Translation.tr("Muted") : Math.round(band.value * 100) + "%"
            horizontalAlignment: Text.AlignHCenter
        }
        Rectangle {
            width: parent.width
            height: root.stage.glass && !root.stage.narrow ? 106 : Math.max(100, root.height - 610)
            radius: 22
            color: root.track
            Rectangle {
                anchors.bottom: parent.bottom
                width: parent.width
                height: parent.height * Math.min(1, band.value / 1.4)
                radius: 12
                bottomLeftRadius: 22
                bottomRightRadius: 22
                color: root.fill
            }
            Rectangle {
                anchors.horizontalCenter: parent.horizontalCenter
                y: parent.height * (1 - 1 / 1.4) - 5
                width: 20
                height: 2
                color: root.ink
            }
            MouseArea {
                anchors.fill: parent
                preventStealing: true
                cursorShape: Qt.PointingHandCursor
                activeFocusOnTab: true
                Accessible.role: Accessible.Slider
                Accessible.name: band.name
                onPressed: mouse => band.edit(1.4 * (1 - mouse.y / height))
                onPositionChanged: mouse => { if (pressed) band.edit(1.4 * (1 - mouse.y / height)); }
                onWheel: wheel => band.edit(band.value + (wheel.angleDelta.y > 0 ? 0.05 : -0.05))
                Keys.onUpPressed: band.edit(band.value + 0.05)
                Keys.onDownPressed: band.edit(band.value - 0.05)
            }
        }
        Button {
            width: parent.width
            height: 40
            symbol: band.muted ? "volume_off" : "volume_up"
            text: band.name
            selected: band.muted
            onClicked: {
                if (!band.muted) band.saved = band.value;
                band.edit(band.muted ? band.saved : 0);
            }
        }
    }
    component Fader: Column {
        id: fader
        required property bool filter
        readonly property real ratio: filter ? (root.live.liveFilter + 1) / 2 : (root.live.liveTempoScale - 0.92) / 0.16
        spacing: 6
        function apply(q: real): void {
            const p = Math.min(1, Math.max(0, q));
            if (filter) {
                const v = Math.round((p * 2 - 1) * 100) / 100;
                root.live.setLiveControl({ filter: Math.abs(v) < 0.04 ? 0 : v });
            } else {
                root.live.setLiveControl({ tempoScale: Math.round(92 + p * 16) / 100 });
            }
        }
        Item {
            width: parent.width
            height: 22
            Label {
                width: parent.width * 0.36
                height: parent.height
                text: fader.filter ? Translation.tr("DJ filter") : Translation.tr("Speed")
            }
            Label {
                anchors.right: centerButton.left
                anchors.rightMargin: 6
                width: parent.width * 0.64 - centerButton.width - 6
                height: parent.height
                horizontalAlignment: Text.AlignRight
                font.pixelSize: 13
                color: Qt.alpha(root.ink, 0.8)
                text: fader.filter ? (sliders.filVal === 0 ? sliders.filterSub : sliders.filterTitle + " · " + sliders.filterSub)
                    : sliders.speedTitle + (sliders.baseBpmA > 0 ? " · " + Translation.tr("%1 BPM").arg(sliders.liveBpm) : "")
            }
            Button {
                id: centerButton
                anchors.right: parent.right
                anchors.verticalCenter: parent.verticalCenter
                height: 22
                width: 22
                iconPx: 15
                symbol: "tune"
                label: fader.filter ? Translation.tr("Center filter") : Translation.tr("Reset speed to 100%")
                bg: "transparent"
                onClicked: fader.apply(0.5)
            }
        }
        Rectangle {
            width: parent.width
            height: 40
            radius: 16
            color: root.track
            Rectangle {
                x: parent.width * Math.min(0.5, fader.ratio)
                width: parent.width * Math.abs(fader.ratio - 0.5)
                height: parent.height
                color: root.fill
            }
            Rectangle {
                x: (parent.width - width) * fader.ratio
                width: 14
                height: parent.height
                radius: 7
                color: root.track
                Rectangle {
                    anchors.centerIn: parent
                    width: 6
                    height: parent.height - 6
                    radius: 3
                    color: root.fill
                }
            }
            MouseArea {
                anchors.fill: parent
                activeFocusOnTab: true
                Accessible.role: Accessible.Slider
                Accessible.name: fader.filter ? Translation.tr("DJ filter") : Translation.tr("Speed")
                cursorShape: Qt.PointingHandCursor
                preventStealing: true
                onPressed: mouse => fader.apply(mouse.x / width)
                onPositionChanged: mouse => { if (pressed) fader.apply(mouse.x / width); }
                onDoubleClicked: fader.apply(0.5)
                onWheel: wheel => fader.apply(fader.ratio + (wheel.angleDelta.y > 0 ? 0.05 : -0.05))
                Keys.onLeftPressed: fader.apply(fader.ratio - 0.05)
                Keys.onRightPressed: fader.apply(fader.ratio + 0.05)
            }
        }
    }

    MouseArea { anchors.fill: parent }
    Flickable {
        anchors.fill: parent
        anchors.margins: 16
        contentWidth: width
        contentHeight: body.height
        boundsBehavior: Flickable.StopAtBounds
        clip: true
        Column {
            id: body
            width: parent.width
            spacing: 10
            Item {
                width: parent.width
                height: 40
                Label {
                    width: parent.width - 90
                    height: parent.height
                    text: Translation.tr("Live desk")
                    axes: MusicStyle.axesMixHeading
                    font.pixelSize: 24
                    font.letterSpacing: -0.8
                }
                Row {
                    anchors.right: parent.right
                    Button {
                        height: 40
                        bg: "transparent"
                        symbol: "restart_alt"
                        label: Translation.tr("Reset all")
                        onClicked: root.live.resetLiveControls()
                    }
                    Button {
                        height: 40
                        bg: "transparent"
                        symbol: "close"
                        label: Translation.tr("Close live desk")
                        onClicked: root.stage.toggleDesk()
                    }
                }
            }
            Button {
                width: parent.width
                height: 56
                corners: 20
                selected: true
                symbol: root.live.inTransition && !root.rejoin ? "stop" : "play_arrow"
                text: root.live.inTransition && !root.rejoin ? Translation.tr("Stop mixing") : Translation.tr("Mix now")
                onClicked: {
                    if (root.rejoin || !root.live.inTransition)
                        root.stage.overlay.mixNow(root.chosen);
                    else
                        MusicPlayer.next();
                }
            }
            Column {
                width: parent.width
                spacing: 6
                Label {
                    width: parent.width
                    height: 19
                    visible: root.chosen.length > 0
                    text: Translation.tr("Join with %1").arg(root.chosen === root.stage.overlay.preset
                        ? root.stage.preset : styles.styles.find(s => s.id === root.chosen)?.label || "")
                }
                Row {
                    width: parent.width
                    spacing: 4
                    Repeater {
                        model: styles.styles
                        Button {
                            id: choice
                            required property var modelData
                            required property int index
                            readonly property var curves: styles.curvesFor(modelData.curveId)
                            width: (parent.width - 24) / 7
                            height: 44
                            corners: selected ? 22 : index === 0 ? [22,6,6,22] : index === 6 ? [6,22,22,6] : 6
                            selected: root.chosen === modelData.id
                            label: modelData.label
                            bg: root.track
                            onClicked: root.selection = modelData.id
                            MixSeam {
                                anchors.centerIn: parent
                                width: Math.min(36, parent.width - 8)
                                height: 26
                                volA: choice.curves.volA
                                volB: choice.curves.volB
                                interp: choice.curves.interp
                                bars: choice.curves.bars
                                deckAColor: root.stage.pc
                                deckBColor: root.stage.tc
                                gapColor: choice.selected ? root.fill : root.track
                                cornerRadius: 8
                            }
                        }
                    }
                }
            }
            Row {
                width: parent.width
                spacing: 8
                Band { width: (parent.width - 16) / 3; key: "eqLow"; name: Translation.tr("Bass"); value: root.live.liveEqLow }
                Band { width: (parent.width - 16) / 3; key: "eqMid"; name: Translation.tr("Mids"); value: root.live.liveEqMid }
                Band { width: (parent.width - 16) / 3; key: "eqHigh"; name: Translation.tr("Treble"); value: root.live.liveEqHigh }
            }
            Fader { width: parent.width; filter: true }
            Fader { width: parent.width; filter: false }
            Grid {
                width: parent.width
                columns: 3
                spacing: 4
                Repeater {
                    model: effects.pads
                    Button {
                        required property var modelData
                        required property int index
                        width: (parent.width - 8) / 3
                        height: 52
                        symbol: modelData.icon
                        text: index === 5 ? Translation.tr("Brake") : modelData.title
                        corners: selected ? 26 : [index === 0 ? 22 : 6, index === 2 ? 22 : 6, index === 5 ? 22 : 6, index === 3 ? 22 : 6]
                        selected: root.live.liveFxPad === modelData.id
                        onClicked: root.live.setLiveControl({ fxPad: selected ? "none" : modelData.id })
                    }
                }
            }
            Label {
                width: parent.width
                height: 22
                font.pixelSize: 13
                color: Qt.alpha(root.ink, 0.77)
                text: Translation.tr("Just for now. Nothing here is saved")
            }
        }
    }
}
