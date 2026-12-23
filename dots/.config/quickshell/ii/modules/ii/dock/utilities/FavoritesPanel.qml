import QtQuick
import qs
import qs.services
import qs.modules.common
import qs.modules.common.widgets
import qs.modules.ii.clock.components
import "../widgets"

/**
 * The favorites folder: the tile's icons fly into this grid (DockMorphPopup).
 * A click opens the site. Editing lives in Settings.
 */
Item {
    id: panel

    property var host: null
    property var popup: null
    readonly property var tile: panel.host?.tile ?? null
    readonly property var sites: panel.tile?.sites ?? []

    readonly property real iconSize: panel.popup?.cellIcon ?? 48
    readonly property real cellWidth: panel.popup?.cellWidth ?? 78
    readonly property real rowHeight: (panel.popup?.cellHeight ?? 70) + (panel.popup?.rowGap ?? 12)
    // The wide tile's row grows into a row, the square one's 2 x 2 into a grid.
    readonly property int columns: Math.max(1, (panel.tile?.wide ?? false) ? Math.min(4, panel.sites.length)
        : (panel.popup?.columnsFor(panel.sites.length) ?? 3))
    readonly property int rows: Math.ceil(panel.sites.length / panel.columns)
    readonly property real gridWidth: panel.columns * panel.cellWidth
    readonly property real headerHeight: 32
    readonly property real headerGap: 10
    readonly property real labelReveal: panel.popup?.labelReveal ?? 1

    implicitWidth: Math.max(panel.gridWidth, 176)
    implicitHeight: panel.headerHeight + panel.headerGap
        + (panel.sites.length > 0 ? panel.rows * panel.rowHeight - (panel.popup?.rowGap ?? 12) : emptyText.implicitHeight + 12)

    // The header keeps to the card's own corners while the card grows.
    Item {
        readonly property rect card: panel.popup?.liveRect ?? Qt.rect(0, 0, 0, 0)
        x: panel.popup ? card.x - panel.popup.cardX : 0
        y: panel.popup ? card.y - panel.popup.cardY : 0
        width: panel.popup ? Math.max(0, card.width - panel.popup.cardPadding * 2) : parent.width
        height: panel.headerHeight
        opacity: panel.labelReveal

        StyledText {
            anchors.left: parent.left
            anchors.leftMargin: 6
            anchors.right: editButton.left
            anchors.rightMargin: 8
            anchors.verticalCenter: parent.verticalCenter
            text: Translation.tr("Favorites")
            color: ClockStyle.colOnSurface
            font.pixelSize: ClockStyle.textNormal
            font.weight: Font.DemiBold
            elide: Text.ElideRight
        }
        RippleButton {
            id: editButton
            anchors.right: parent.right
            anchors.verticalCenter: parent.verticalCenter
            implicitWidth: panel.headerHeight
            implicitHeight: panel.headerHeight
            buttonRadius: Appearance.rounding.full
            colBackground: ClockStyle.colField
            colBackgroundHover: ClockStyle.colFieldHover
            colRipple: ClockStyle.colSurfaceActive
            onClicked: {
                panel.host?.closePanel();
                GlobalStates.openSettingsPage("dock", "widgets/DockUtilitiesConfig.qml");
            }
            contentItem: MaterialSymbol {
                anchors.centerIn: parent
                horizontalAlignment: Text.AlignHCenter
                verticalAlignment: Text.AlignVCenter
                text: "edit"
                iconSize: 16
                color: ClockStyle.colOnSurfaceVariant
            }
            StyledToolTip {
                text: Translation.tr("Edit favorites")
            }
        }
    }

    Repeater {
        model: panel.sites
        delegate: Item {
            id: cell
            required property var modelData
            required property int index

            // A short last row stays under the first columns, like a folder.
            x: (panel.width - panel.gridWidth) / 2 + (cell.index % panel.columns) * panel.cellWidth
                + (panel.cellWidth - panel.iconSize) / 2
            y: panel.headerHeight + panel.headerGap + Math.floor(cell.index / panel.columns) * panel.rowHeight
            width: panel.iconSize
            height: panel.iconSize
            opacity: flight.opacity

            DockMorphFlight {
                id: flight
                popup: panel.popup
                index: cell.index
                restX: cell.x
                restY: cell.y
                size: panel.iconSize
            }
            transform: [
                Scale {
                    xScale: flight.scale
                    yScale: flight.scale
                },
                Translate {
                    x: flight.x
                    y: flight.y
                }
            ]

            SiteIcon {
                anchors.fill: parent
                url: cell.modelData.url
                title: cell.modelData.title ?? ""
                // The tile's small cells fill more of their plate.
                iconScale: 0.62 + (1 - Math.max(0, Math.min(1, flight.progressSize))) * ((panel.tile?.wide ?? false) || panel.sites.length === 1 ? 0 : 0.18)
                scale: siteArea.pressed ? 0.92 : siteArea.containsMouse ? 1.06 : 1
                Behavior on scale {
                    animation: ClockStyle.motionFast.numberAnimation.createObject(this)
                }
            }
            StyledText {
                x: (panel.iconSize - width) / 2
                y: panel.iconSize + (panel.popup?.labelGap ?? 6)
                width: panel.cellWidth - 6
                horizontalAlignment: Text.AlignHCenter
                elide: Text.ElideRight
                text: cell.modelData.title || String(cell.modelData.url).replace(/^https?:\/\/(www\.)?/, "")
                color: ClockStyle.colOnSurface
                font.pixelSize: panel.popup?.labelPixelSize ?? ClockStyle.textSmall
                opacity: panel.labelReveal
            }
            MouseArea {
                id: siteArea
                anchors.fill: parent
                anchors.margins: -6
                anchors.bottomMargin: -(panel.popup?.labelGap ?? 6) - (panel.popup?.labelHeight ?? 16)
                hoverEnabled: true
                cursorShape: Qt.PointingHandCursor
                onClicked: {
                    panel.tile?.open(cell.modelData);
                    panel.host?.closePanel();
                }
            }
        }
    }

    StyledText {
        id: emptyText
        visible: panel.sites.length === 0
        x: 6
        y: panel.headerHeight + panel.headerGap
        opacity: panel.labelReveal
        text: Translation.tr("No favorites yet")
        color: ClockStyle.colOnSurfaceVariant
        font.pixelSize: ClockStyle.textNormal
    }
}
