pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Controls
import QtQuick.Layouts
import qs.services
import qs.music

// Filter and Speed bipolar horizontal sliders with centre detent, big readouts, and centre buttons.
Rectangle {
    id: root

    property real baseBpmA: 124

    readonly property real filVal: Math.round(MusicMix.playback.liveFilter * 100) // -100..100
    readonly property real spVal: Math.round(MusicMix.playback.liveTempoScale * 100) // 92..108
    readonly property int liveBpm: Math.round(root.baseBpmA * root.spVal / 100)

    readonly property string filterTitle: {
        if (Math.abs(root.filVal) < 3) return Translation.tr("Normal");
        return root.filVal < 0 ? Translation.tr("Muffled") : Translation.tr("No bass");
    }
    readonly property string filterSub: {
        if (Math.abs(root.filVal) < 3) return Translation.tr("no filter");
        const hz = root.filVal < 0
            ? 20000 * Math.pow(0.01, -root.filVal / 100)
            : 20 * Math.pow(150, root.filVal / 100);
        return hz >= 1000
            ? (MusicStyle.decimal((hz / 1000).toFixed(1)) + " kHz")
            : (Math.round(hz) + " Hz");
    }
    readonly property string speedTitle: {
        const diff = root.spVal - 100;
        const sign = diff > 0 ? "+" : (diff < 0 ? "−" : "");
        return sign + Math.abs(diff) + "%";
    }
    readonly property string speedSub: root.baseBpmA > 0
        ? Translation.tr("%1 BPM, same pitch").arg(root.liveBpm)
        : Translation.tr("Same pitch")

    radius: MusicStyle.radiusHuge
    color: MusicStyle.colLayer1
    implicitWidth: 444
    implicitHeight: 320

    ColumnLayout {
        anchors.fill: parent
        anchors.margins: 16
        spacing: 16

        // ── Filter ──────────────────────────────────────────────────────────
        ColumnLayout {
            Layout.fillWidth: true
            Layout.fillHeight: true
            spacing: 11

            RowLayout {
                Layout.fillWidth: true
                spacing: 10

                MusicText {
                    text: root.filterTitle
                    font.pixelSize: 30
                    axes: MusicStyle.axesMixNumber
                    lineHeightMode: Text.FixedHeight
                    lineHeight: 34
                    font.letterSpacing: -0.5
                    font.features: MusicStyle.tabular
                    color: MusicStyle.colOnSurface
                }

                MusicText {
                    Layout.fillWidth: true
                    text: root.filterSub
                    font.pixelSize: 14
                    font.weight: 600
                    font.features: MusicStyle.tabular
                    color: MusicStyle.colSubtext
                    elide: Text.ElideRight
                }

                AbstractButton {
                    id: filterCenterBtn
                    Layout.preferredWidth: 48
                    Layout.preferredHeight: 40
                    padding: 0
                    hoverEnabled: true
                    focusPolicy: Qt.TabFocus
                    activeFocusOnTab: true
                    Accessible.name: Translation.tr("Center filter")
                    onClicked: MusicMix.playback.setLiveControl({ filter: 0.0 })
                    HoverHandler { cursorShape: Qt.PointingHandCursor }
                    background: Rectangle {
                        radius: 20
                        color: filterCenterBtn.hovered ? MusicStyle.colSecondaryContainerHover : MusicStyle.colSecondaryContainer
                        Behavior on color { enabled: MusicStyle.animate; ColorAnimation { duration: 150 } }
                        MusicFocusRing { active: filterCenterBtn.visualFocus; radiusValue: 20 }
                    }
                    contentItem: Item {
                        MusicIcon {
                            anchors.centerIn: parent
                            symbol: "align_justify_center"
                            size: 20
                            filled: MusicStyle.mixIconFilled
                            color: MusicStyle.colOnSecondaryContainer
                        }
                    }
                }
            }

            // Bipolar horizontal track
            Item {
                id: filterTrack
                Layout.fillWidth: true
                Layout.preferredHeight: 56
                activeFocusOnTab: true
                Accessible.role: Accessible.Slider
                Accessible.name: Translation.tr("DJ filter")

                readonly property real q: (root.filVal + 100) / 200

                function applyX(xPos: real): void {
                    if (width <= 0) return;
                    const norm = Math.max(-1, Math.min(1, (xPos / width) * 2 - 1));
                    const snapped = Math.abs(norm) < 0.04 ? 0.0 : norm;
                    MusicMix.playback.setLiveControl({ filter: snapped });
                }

                Keys.onLeftPressed: MusicMix.playback.setLiveControl({ filter: Math.max(-1, MusicMix.playback.liveFilter - 0.05) })
                Keys.onRightPressed: MusicMix.playback.setLiveControl({ filter: Math.min(1, MusicMix.playback.liveFilter + 0.05) })

                Rectangle {
                    anchors.fill: parent
                    radius: 20
                    color: MusicStyle.colSurfaceHighest
                    clip: true

                    // Active fill from center
                    Rectangle {
                        x: Math.min(0.5, filterTrack.q) * parent.width
                        width: Math.abs(filterTrack.q - 0.5) * parent.width
                        anchors.top: parent.top
                        anchors.bottom: parent.bottom
                        color: MusicStyle.colPrimary
                    }

                    // Center detent tick
                    Rectangle {
                        x: Math.round(parent.width * 0.5 - 1)
                        anchors.top: parent.top
                        anchors.bottom: parent.bottom
                        anchors.topMargin: 16
                        anchors.bottomMargin: 16
                        width: 2
                        color: MusicStyle.colSubtext
                    }

                    // Handle slot (14px wide bg + 6px primary pill)
                    Rectangle {
                        x: filterTrack.q * (parent.width - 14)
                        anchors.top: parent.top
                        anchors.bottom: parent.bottom
                        width: 14
                        color: MusicStyle.colSurfaceHighest
                        Rectangle {
                            anchors.horizontalCenter: parent.horizontalCenter
                            anchors.top: parent.top
                            anchors.bottom: parent.bottom
                            anchors.topMargin: 4
                            anchors.bottomMargin: 4
                            width: 6
                            radius: 3
                            color: MusicStyle.colPrimary
                        }
                    }
                }

                MusicFocusRing {
                    active: filterTrack.activeFocus && MusicStore.keyboardNav
                    radiusValue: 20
                }

                MouseArea {
                    anchors.fill: parent
                    hoverEnabled: true
                    preventStealing: true
                    cursorShape: Qt.PointingHandCursor
                    onPressed: mouse => filterTrack.applyX(mouse.x)
                    onPositionChanged: mouse => { if (pressed) filterTrack.applyX(mouse.x); }
                    onWheel: wheel => {
                        const d = wheel.angleDelta.y > 0 ? 0.04 : -0.04;
                        MusicMix.playback.setLiveControl({ filter: Math.max(-1, Math.min(1, MusicMix.playback.liveFilter + d)) });
                        wheel.accepted = true;
                    }
                }
            }

            RowLayout {
                Layout.fillWidth: true
                MusicText {
                    text: Translation.tr("Muffle")
                    font.pixelSize: 13
                    lineHeightMode: Text.FixedHeight
                    lineHeight: 18
                    font.weight: 600
                    color: MusicStyle.colSubtext
                }
                Item { Layout.fillWidth: true }
                MusicText {
                    text: Translation.tr("Cut bass")
                    font.pixelSize: 13
                    lineHeightMode: Text.FixedHeight
                    lineHeight: 18
                    font.weight: 600
                    color: MusicStyle.colSubtext
                }
            }
        }

        // ── Speed ───────────────────────────────────────────────────────────
        ColumnLayout {
            Layout.fillWidth: true
            Layout.fillHeight: true
            spacing: 11

            RowLayout {
                Layout.fillWidth: true
                spacing: 10

                MusicText {
                    text: root.speedTitle
                    font.pixelSize: 30
                    axes: MusicStyle.axesMixNumber
                    lineHeightMode: Text.FixedHeight
                    lineHeight: 34
                    font.letterSpacing: -0.5
                    font.features: MusicStyle.tabular
                    color: MusicStyle.colOnSurface
                }

                MusicText {
                    Layout.fillWidth: true
                    text: root.speedSub
                    font.pixelSize: 14
                    font.weight: 600
                    font.features: MusicStyle.tabular
                    color: MusicStyle.colSubtext
                    elide: Text.ElideRight
                }

                AbstractButton {
                    id: speedCenterBtn
                    Layout.preferredWidth: 48
                    Layout.preferredHeight: 40
                    padding: 0
                    hoverEnabled: true
                    focusPolicy: Qt.TabFocus
                    activeFocusOnTab: true
                    Accessible.name: Translation.tr("Back to normal speed")
                    onClicked: MusicMix.playback.setLiveControl({ tempoScale: 1.0 })
                    HoverHandler { cursorShape: Qt.PointingHandCursor }
                    background: Rectangle {
                        radius: 20
                        color: speedCenterBtn.hovered ? MusicStyle.colSecondaryContainerHover : MusicStyle.colSecondaryContainer
                        Behavior on color { enabled: MusicStyle.animate; ColorAnimation { duration: 150 } }
                        MusicFocusRing { active: speedCenterBtn.visualFocus; radiusValue: 20 }
                    }
                    contentItem: Item {
                        MusicIcon {
                            anchors.centerIn: parent
                            symbol: "align_justify_center"
                            size: 20
                            filled: MusicStyle.mixIconFilled
                            color: MusicStyle.colOnSecondaryContainer
                        }
                    }
                }
            }

            // Bipolar horizontal track (92..108%)
            Item {
                id: speedTrack
                Layout.fillWidth: true
                Layout.preferredHeight: 56
                activeFocusOnTab: true
                Accessible.role: Accessible.Slider
                Accessible.name: Translation.tr("Speed")

                readonly property real q: Math.max(0, Math.min(1, (root.spVal - 92) / 16))

                function applyX(xPos: real): void {
                    if (width <= 0) return;
                    const norm = Math.max(0, Math.min(1, xPos / width));
                    const val = 0.92 + norm * 0.16;
                    const snapped = Math.abs(val - 1.0) < 0.004 ? 1.0 : Math.round(val * 100) / 100;
                    MusicMix.playback.setLiveControl({ tempoScale: snapped });
                }

                Keys.onLeftPressed: MusicMix.playback.setLiveControl({ tempoScale: Math.max(0.92, MusicMix.playback.liveTempoScale - 0.01) })
                Keys.onRightPressed: MusicMix.playback.setLiveControl({ tempoScale: Math.min(1.08, MusicMix.playback.liveTempoScale + 0.01) })

                Rectangle {
                    anchors.fill: parent
                    radius: 20
                    color: MusicStyle.colSurfaceHighest
                    clip: true

                    Rectangle {
                        x: Math.min(0.5, speedTrack.q) * parent.width
                        width: Math.abs(speedTrack.q - 0.5) * parent.width
                        anchors.top: parent.top
                        anchors.bottom: parent.bottom
                        color: MusicStyle.colPrimary
                    }

                    Rectangle {
                        x: Math.round(parent.width * 0.5 - 1)
                        anchors.top: parent.top
                        anchors.bottom: parent.bottom
                        anchors.topMargin: 16
                        anchors.bottomMargin: 16
                        width: 2
                        color: MusicStyle.colSubtext
                    }

                    Rectangle {
                        x: speedTrack.q * (parent.width - 14)
                        anchors.top: parent.top
                        anchors.bottom: parent.bottom
                        width: 14
                        color: MusicStyle.colSurfaceHighest
                        Rectangle {
                            anchors.horizontalCenter: parent.horizontalCenter
                            anchors.top: parent.top
                            anchors.bottom: parent.bottom
                            anchors.topMargin: 4
                            anchors.bottomMargin: 4
                            width: 6
                            radius: 3
                            color: MusicStyle.colPrimary
                        }
                    }
                }

                MusicFocusRing {
                    active: speedTrack.activeFocus && MusicStore.keyboardNav
                    radiusValue: 20
                }

                MouseArea {
                    anchors.fill: parent
                    hoverEnabled: true
                    preventStealing: true
                    cursorShape: Qt.PointingHandCursor
                    onPressed: mouse => speedTrack.applyX(mouse.x)
                    onPositionChanged: mouse => { if (pressed) speedTrack.applyX(mouse.x); }
                    onWheel: wheel => {
                        const d = wheel.angleDelta.y > 0 ? 0.01 : -0.01;
                        MusicMix.playback.setLiveControl({ tempoScale: Math.max(0.92, Math.min(1.08, MusicMix.playback.liveTempoScale + d)) });
                        wheel.accepted = true;
                    }
                }
            }

            RowLayout {
                Layout.fillWidth: true
                MusicText {
                    text: "−8%"
                    font.pixelSize: 13
                    lineHeightMode: Text.FixedHeight
                    lineHeight: 18
                    font.weight: 600
                    font.features: MusicStyle.tabular
                    color: MusicStyle.colSubtext
                }
                Item { Layout.fillWidth: true }
                MusicText {
                    text: "+8%"
                    font.pixelSize: 13
                    lineHeightMode: Text.FixedHeight
                    lineHeight: 18
                    font.weight: 600
                    font.features: MusicStyle.tabular
                    color: MusicStyle.colSubtext
                }
            }
        }
    }
}
