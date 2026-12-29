import QtQuick
import QtQuick.Controls
import QtQuick.Layouts
import Quickshell.Widgets
import qs.services
import qs.music

// Home style option (§9.21): r32, pad 14, gap 10; 112 miniature drawn with rectangles
// (A: rail + block grid + bar; B: hero + dock), mark + name + description.
AbstractButton {
    id: root
    property string styleId: "rail"
    property string name: ""
    property string description: ""
    property bool selected: false
    readonly property color fg: selected ? MusicStyle.colOnPrimaryContainer : MusicStyle.colOnSurface
    checkable: false
    hoverEnabled: true
    Accessible.role: Accessible.RadioButton
    Accessible.checked: selected
    Accessible.name: name
    padding: MusicStyle.styleOptionPad
    HoverHandler { cursorShape: Qt.PointingHandCursor }
    background: Rectangle {
        radius: MusicStyle.bannerRadius
        color: root.selected ? MusicStyle.colPrimaryContainer : root.hovered ? MusicStyle.colSurfaceHigh : MusicStyle.colLayer2
        MusicFocusRing {
            active: root.visualFocus
            radiusValue: parent.radius
        }
    }
    contentItem: ColumnLayout {
        spacing: MusicStyle.gapSmall
        // Miniature, all from rectangles.
        Rectangle {
            Layout.fillWidth: true
            implicitHeight: MusicStyle.styleMiniHeight
            radius: MusicStyle.quickRowRadius
            color: MusicStyle.colBackground
            clip: true
            readonly property real u: width / 20
            Item {
                anchors.fill: parent
                anchors.margins: parent.u / 2
                visible: root.styleId === "rail"
                Rectangle { width: parent.width / 5; height: parent.height; radius: parent.width / 40; color: MusicStyle.colLayer1 }
                Grid {
                    x: parent.width / 4
                    columns: 3
                    spacing: parent.width / 40
                    Repeater {
                        model: 6
                        Rectangle {
                            width: parent.parent.width * 0.23
                            height: parent.parent.height * 0.32
                            radius: width / 8
                            color: index % 2 ? MusicStyle.colSecondaryContainer : MusicStyle.colLayer2
                        }
                    }
                }
                Rectangle {
                    anchors.bottom: parent.bottom
                    x: parent.width / 4
                    width: parent.width * 0.75
                    height: parent.height * 0.18
                    radius: height / 2
                    color: MusicStyle.colLayer2
                }
            }
            Item {
                anchors.fill: parent
                anchors.margins: parent.u / 2
                visible: root.styleId === "dock"
                Rectangle { width: parent.width * 0.55; height: parent.height * 0.18; radius: height / 4; color: MusicStyle.colPrimary }
                Rectangle { y: parent.height * 0.25; width: parent.width * 0.4; height: parent.height * 0.1; radius: height / 2; color: MusicStyle.colSubtext; opacity: 0.4 }
                Rectangle { x: parent.width * 0.65; width: parent.width * 0.35; height: parent.height * 0.6; radius: width / 3; color: MusicStyle.colTertiaryContainer }
                Rectangle {
                    anchors.bottom: parent.bottom
                    anchors.horizontalCenter: parent.horizontalCenter
                    width: parent.width * 0.6
                    height: parent.height * 0.2
                    radius: height / 2
                    color: MusicStyle.colPrimaryContainer
                }
            }
            // Home C · Immersive: top nav pill + full-bleed hero + card strip + floating player pill.
            Item {
                anchors.fill: parent
                anchors.margins: parent.u / 2
                visible: root.styleId === "immersive"
                Rectangle {
                    anchors.top: parent.top
                    anchors.horizontalCenter: parent.horizontalCenter
                    width: parent.width * 0.54
                    height: parent.height * 0.14
                    radius: height / 2
                    color: MusicStyle.colLayer1
                    Rectangle {
                        x: 2; anchors.verticalCenter: parent.verticalCenter
                        width: parent.width * 0.28; height: parent.height - 4; radius: height / 2
                        color: MusicStyle.colPrimary
                    }
                }
                Rectangle {
                    y: parent.height * 0.20
                    width: parent.width
                    height: parent.height * 0.36
                    radius: parent.width / 22
                    gradient: Gradient {
                        orientation: Gradient.Horizontal
                        GradientStop { position: 0; color: MusicStyle.colLayer2 }
                        GradientStop { position: 0.6; color: MusicStyle.colSecondaryContainer }
                        GradientStop { position: 1; color: MusicStyle.colTertiaryContainer }
                    }
                }
                Row {
                    y: parent.height * 0.61
                    width: parent.width
                    spacing: parent.width * 0.03
                    Repeater {
                        model: 4
                        Rectangle {
                            width: (parent.width - parent.spacing * 3) / 4
                            height: parent.parent.height * 0.17
                            radius: width / 6
                            color: index % 2 ? MusicStyle.colSecondaryContainer : MusicStyle.colLayer2
                        }
                    }
                }
                Rectangle {
                    anchors.bottom: parent.bottom
                    anchors.horizontalCenter: parent.horizontalCenter
                    width: parent.width * 0.68
                    height: parent.height * 0.16
                    radius: height / 2
                    color: MusicStyle.colSurfaceHighest
                }
            }
            // Now Playing, classic: cover shape beside title lines, transport, queue panel.
            Item {
                anchors.centerIn: parent
                width: Math.min(parent.width, parent.height * MusicStyle.styleMiniAspect) - parent.u
                height: parent.height - parent.u
                visible: root.styleId === "np-classic"
                Rectangle { y: parent.height * 0.12; width: parent.height * 0.62; height: width; radius: width / 3; color: MusicStyle.colTertiaryContainer }
                Rectangle { x: parent.width * 0.3; y: parent.height * 0.2; width: parent.width * 0.32; height: parent.height * 0.14; radius: height / 3; color: MusicStyle.colPrimary }
                Rectangle { x: parent.width * 0.3; y: parent.height * 0.44; width: parent.width * 0.24; height: parent.height * 0.14; radius: height / 2; color: MusicStyle.colPrimaryContainer }
                Rectangle { x: parent.width * 0.3; y: parent.height * 0.66; width: parent.width * 0.32; height: parent.height * 0.06; radius: height / 2; color: MusicStyle.colOutline }
                Rectangle { x: parent.width * 0.7; width: parent.width * 0.3; height: parent.height; radius: parent.width / 30; color: MusicStyle.colLayer1 }
            }
            // Now Playing, cover: the cover fills the page and fades down; giant title, grid.
            Item {
                anchors.fill: parent
                visible: root.styleId === "np-cover"
                Rectangle {
                    width: parent.width
                    height: parent.height
                    radius: MusicStyle.quickRowRadius
                    gradient: Gradient {
                        GradientStop { position: 0; color: MusicStyle.colTertiaryContainer }
                        GradientStop { position: 0.45; color: MusicStyle.colTertiaryContainer }
                        GradientStop { position: 0.75; color: MusicStyle.colSecondaryContainer }
                    }
                }
                Item {
                    anchors.centerIn: parent
                    width: Math.min(parent.width, parent.height * MusicStyle.styleMiniAspect) - parent.parent.u
                    height: parent.height - parent.parent.u
                    Rectangle { y: parent.height * 0.38; width: parent.width * 0.46; height: parent.height * 0.17; radius: height / 3; color: MusicStyle.colOnSecondaryContainer }
                    Rectangle { y: parent.height * 0.66; width: parent.height * 0.32; height: width; radius: width / 3.5; color: MusicStyle.colOnSecondaryContainer }
                    Rectangle { x: parent.height * 0.36; y: parent.height * 0.66; width: parent.width * 0.36 - parent.height * 0.36; height: parent.height * 0.14; radius: height / 3; color: MusicStyle.colSurfaceHighest; opacity: 0.8 }
                    Rectangle { x: parent.height * 0.36; y: parent.height * 0.84; width: parent.width * 0.36 - parent.height * 0.36; height: parent.height * 0.14; radius: height / 3; color: MusicStyle.colSurfaceHighest; opacity: 0.6 }
                    Rectangle { x: parent.width * 0.7; width: parent.width * 0.3; height: parent.height; radius: parent.width / 30; color: MusicStyle.colLayer1; opacity: 0.9 }
                }
            }
            // Now Playing, clean: centered cover inside progress ring, centered title, pill controls, side lyrics.
            Item {
                anchors.centerIn: parent
                width: Math.min(parent.width, parent.height * MusicStyle.styleMiniAspect) - parent.u
                height: parent.height - parent.u
                visible: root.styleId === "np-clean"
                Rectangle {
                    x: parent.width * 0.35 - width / 2
                    y: parent.height * 0.08
                    width: parent.height * 0.50
                    height: width
                    radius: width / 2
                    color: "transparent"
                    border.width: 2
                    border.color: MusicStyle.colPrimary
                    Rectangle {
                        anchors.centerIn: parent
                        width: parent.width * 0.76
                        height: width
                        radius: width / 3
                        color: MusicStyle.colTertiaryContainer
                    }
                }
                Rectangle {
                    x: parent.width * 0.35 - width / 2
                    y: parent.height * 0.66
                    width: parent.width * 0.34
                    height: parent.height * 0.10
                    radius: height / 2
                    color: MusicStyle.colOnSecondaryContainer
                }
                Row {
                    x: parent.width * 0.35 - width / 2
                    y: parent.height * 0.82
                    spacing: 3
                    Rectangle { width: parent.parent.height * 0.14; height: parent.parent.height * 0.14; radius: height / 2; color: MusicStyle.colSecondaryContainer }
                    Rectangle { width: parent.parent.height * 0.24; height: parent.parent.height * 0.14; radius: height / 3; color: MusicStyle.colPrimary }
                    Rectangle { width: parent.parent.height * 0.14; height: parent.parent.height * 0.14; radius: height / 2; color: MusicStyle.colSecondaryContainer }
                }
                Rectangle { x: parent.width * 0.7; width: parent.width * 0.3; height: parent.height; radius: parent.width / 30; color: MusicStyle.colLayer1 }
            }
            // Now Playing, marquee: a vivid page, two lines of title, lit up to the handle.
            Rectangle {
                id: marqueeMini
                anchors.fill: parent
                visible: root.styleId === "np-marquee"
                radius: MusicStyle.quickRowRadius
                color: MusicStyle.marqueeBg
                readonly property real pad: height * 0.12
                readonly property real line: height * 0.3
                Rectangle { x: parent.pad; y: parent.pad; width: parent.width * 0.62; height: parent.line; radius: height / 3; color: MusicStyle.marqueeInk }
                Rectangle { x: parent.width - parent.pad - width; y: parent.pad; width: parent.width * 0.16; height: parent.line; radius: height / 3; color: MusicStyle.colTertiaryContainer }
                Rectangle { x: parent.pad; y: parent.pad * 1.6 + parent.line; width: parent.width * 0.34; height: parent.line; radius: height / 3; color: MusicStyle.marqueeInk }
                Rectangle { x: parent.pad + parent.width * 0.36; y: parent.pad * 1.3 + parent.line; width: 3; height: parent.line + parent.pad * 0.6; radius: 1.5; color: MusicStyle.marqueeInk }
                Rectangle { x: parent.pad + parent.width * 0.38 + 3; y: parent.pad * 1.6 + parent.line; width: parent.width - x - parent.pad; height: parent.line; radius: height / 3; color: MusicStyle.marqueeDim }
                Rectangle { anchors.horizontalCenter: parent.horizontalCenter; y: parent.height - height - parent.pad * 0.6; width: parent.width * 0.3; height: parent.height * 0.12; radius: height / 2; color: MusicStyle.marqueeWell }
            }
            // Now Playing, relief: the map itself, drawn once at a third of its size.
            Loader {
                id: reliefMini
                anchors.fill: parent
                active: root.styleId === "np-relief"
                sourceComponent: ClippingRectangle {
                    id: land
                    radius: MusicStyle.quickRowRadius
                    color: MusicStyle.reliefBase
                    readonly property real pad: height * 0.12
                    ReliefCover { id: miniCover; coverUrl: MusicPlayer.current?.coverUrl || "" }
                    ReliefMap {
                        width: land.width * 3
                        height: land.height * 3
                        scale: 1 / 3
                        transformOrigin: Item.TopLeft
                        cover: miniCover.texture
                        peak: Qt.vector2d(width * 0.72, height * 0.44)
                        peakRadius: height * 0.3
                        focusRadius: height * 0.5
                        calm: Qt.vector4d(width * 0.2, height * 0.4, width * 0.3, height * 0.4)
                        footStart: height
                    }
                    Rectangle { x: land.pad; y: land.height * 0.26; width: land.width * 0.36; height: land.height * 0.17; radius: height / 3; color: MusicStyle.reliefInk }
                    Rectangle { x: land.pad; y: land.height * 0.47; width: land.width * 0.26; height: land.height * 0.17; radius: height / 3; color: MusicStyle.reliefInk }
                    Rectangle { x: land.pad; y: land.height - land.pad - height; width: land.width - land.pad * 2; height: 3; radius: 1.5; color: MusicStyle.reliefInk }
                }
            }
            // Now Playing, curtain: bars hanging from the top, the playing one solid and longest.
            Item {
                id: curtainMini
                anchors.fill: parent
                visible: root.styleId === "np-curtain"
                Repeater {
                    model: [0.42, 0.52, 0.47, 0.58, 0.5, 0.66, 0.5, 0.44, 0.55, 0.4]
                    Rectangle {
                        required property real modelData
                        required property int index
                        x: index * (width + 3)
                        width: (curtainMini.width - 27) / 10
                        height: curtainMini.height * modelData
                        topLeftRadius: index === 0 ? MusicStyle.quickRowRadius : 0
                        topRightRadius: index === 9 ? MusicStyle.quickRowRadius : 0
                        bottomLeftRadius: width / 2
                        bottomRightRadius: width / 2
                        color: index === 5 ? MusicStyle.colPrimary : index < 5 ? MusicStyle.colTertiaryContainer : MusicStyle.colSecondaryContainer
                    }
                }
                Rectangle { x: parent.width * 0.05; y: parent.height * 0.76; width: parent.width * 0.4; height: parent.height * 0.14; radius: height / 2; color: MusicStyle.colOnSurface }
                Rectangle { x: parent.width * 0.7; y: parent.height * 0.74; width: parent.width * 0.25; height: parent.height * 0.18; radius: height / 2; color: MusicStyle.colPrimary }
            }
        }
        RowLayout {
            spacing: MusicStyle.gap
            Loader {
                sourceComponent: root.selected ? mark : dot
                Component {
                    id: mark
                    MusicShapeIcon {
                        size: MusicStyle.styleMark
                        shape: "Cookie9Sided"
                        symbol: "check"
                        backgroundColor: MusicStyle.colOnPrimaryContainer
                        iconColor: MusicStyle.colPrimaryContainer
                    }
                }
                Component {
                    id: dot
                    Rectangle {
                        width: MusicStyle.styleMark
                        height: width
                        radius: width / 2
                        color: MusicStyle.colSurfaceHighest
                    }
                }
            }
            ColumnLayout {
                Layout.fillWidth: true
                spacing: 0
                MusicText {
                    Layout.fillWidth: true
                    text: root.name
                    elide: Text.ElideRight
                    color: root.fg
                    font.pixelSize: MusicStyle.genreTileTextSize
                    font.weight: MusicStyle.textCardTitleWeight
                }
                MusicText {
                    Layout.fillWidth: true
                    text: root.description
                    wrapMode: Text.Wrap
                    color: root.fg
                    opacity: 0.85
                    font.pixelSize: MusicStyle.textCaptionSize
                }
            }
        }
    }
}
