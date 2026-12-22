import QtQuick
import QtQuick.Layouts
import qs.modules.common.widgets
import qs.services
import qs.music

// Side sheet frame (§10.2): hi, r32, pad 18, column gap 14. Header: 48 Cookie9Sided shape +
// title 20/26 700 + owner 13 sub + close 44. Body fills and scrolls; footer stacks a dashed
// action above a full-width filled one.
Rectangle {
    id: root
    property string title: ""
    property string owner: ""
    property string symbol: "queue_music"
    default property alias body: bodyColumn.data
    property alias footer: footerColumn.data
    property bool scrollBody: true
    // Gap between body blocks; form sheets with captioned sections ask for more.
    property int bodySpacing: MusicStyle.sheetGap
    signal closeRequested()

    radius: MusicStyle.bannerRadius
    color: MusicStyle.colFloatingSurface

    ColumnLayout {
        anchors.fill: parent
        anchors.margins: MusicStyle.sheetPad
        spacing: MusicStyle.sheetGap
        RowLayout {
            Layout.fillWidth: true
            spacing: MusicStyle.gap
            MusicShapeIcon {
                size: MusicStyle.shortcutShape
                iconSize: MusicStyle.iconMedium
                shape: "Cookie9Sided"
                symbol: root.symbol
                backgroundColor: MusicStyle.colTertiaryContainer
                iconColor: MusicStyle.colOnTertiaryContainer
            }
            ColumnLayout {
                Layout.fillWidth: true
                spacing: 0
                MusicText {
                    Layout.fillWidth: true
                    text: root.title
                    elide: Text.ElideRight
                    color: MusicStyle.colOnSurface
                    font.pixelSize: MusicStyle.sheetTitleSize
                    font.weight: MusicStyle.textCardTitleWeight
                }
                MusicText {
                    Layout.fillWidth: true
                    visible: text.length > 0
                    text: root.owner
                    elide: Text.ElideRight
                    color: MusicStyle.colSubtext
                    font.pixelSize: MusicStyle.textSmallSize
                }
            }
            MusicIconButton {
                symbol: "close"
                label: Translation.tr("Close (Esc)")
                size: MusicStyle.iconButtonMedium
                kind: "tonal"
                onClicked: root.closeRequested()
            }
        }
        Flickable {
            id: flick
            Layout.fillWidth: true
            Layout.fillHeight: true
            clip: true
            contentHeight: bodyColumn.implicitHeight
            boundsBehavior: MusicStyle.scrollBounce ? Flickable.DragOverBounds : Flickable.StopAtBounds
            interactive: root.scrollBody && contentHeight > height
            TouchpadScrollHandler {
                flickable: flick
                forceEnabled: true
                bounce: MusicStyle.scrollBounce
                scrollAllowed: root.scrollBody
            }
            ColumnLayout {
                id: bodyColumn
                width: flick.width
                spacing: root.bodySpacing
            }
        }
        ColumnLayout {
            id: footerColumn
            Layout.fillWidth: true
            spacing: MusicStyle.gapSmall
        }
    }
}
