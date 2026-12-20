import QtQuick
import QtQuick.Controls
import QtQuick.Layouts
import qs.services
import qs.music

// Dock style option for Preferences: the real dock in that style, drawn on a page-sized
// stage and scaled into the card (a sample track when nothing plays), then mark + name +
// description. Chosen = container fill + check shape, like the Home style options.
AbstractButton {
    id: root
    property string styleId: "stacked"
    property string name: ""
    property string description: ""
    property bool selected: false
    readonly property color fg: selected ? MusicStyle.colOnPrimaryContainer : MusicStyle.colOnSurface
    hoverEnabled: true
    Accessible.role: Accessible.RadioButton
    Accessible.checked: selected
    Accessible.name: name
    padding: MusicStyle.styleOptionPad
    HoverHandler { cursorShape: Qt.PointingHandCursor }
    background: Rectangle {
        radius: MusicStyle.bannerRadius
        color: root.selected ? MusicStyle.colPrimaryContainer : root.hovered ? MusicStyle.colSurfaceHigh : MusicStyle.colLayer2
        Behavior on color {
            enabled: MusicStyle.animate
            ColorAnimation { duration: MusicStyle.motionFast.duration }
        }
        MusicFocusRing {
            active: root.visualFocus
            radiusValue: parent.radius
        }
    }
    contentItem: ColumnLayout {
        spacing: MusicStyle.gapSmall
        Rectangle {
            id: box
            Layout.fillWidth: true
            implicitHeight: MusicStyle.dockPreviewHeight
            radius: MusicStyle.quickRowRadius
            color: MusicStyle.colBackground
            clip: true
            // A page-wide stage, scaled to the box: the dock keeps its real proportions.
            Item {
                readonly property real k: box.width / MusicStyle.dockPreviewStage
                width: MusicStyle.dockPreviewStage
                height: box.height / Math.max(k, 0.01)
                scale: k
                transformOrigin: Item.TopLeft
                enabled: false
                MusicDockHost {
                    anchors.horizontalCenter: parent.horizontalCenter
                    anchors.verticalCenter: parent.verticalCenter
                    width: parent.width - MusicStyle.dockSideMargin
                    height: implicitHeight
                    style: root.styleId
                    preview: true
                }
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
