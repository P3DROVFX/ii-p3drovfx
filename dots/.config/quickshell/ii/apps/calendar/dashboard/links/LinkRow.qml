import QtQuick
import QtQuick.Layouts
import qs.services
import qs.modules.common
import qs.modules.common.widgets
import qs.calendar.dashboard
import qs.calendar.dashboard.components
import "LinkTypes.js" as Types

/**
 * A linked item in a sheet: shape 40 on sc + type icon, title 15/650,
 * "<detail> · <App>" 12/500, open button with "Open in <App>" and a context
 * menu "Remove link". Grouped radii 12/4 by position, on hst.
 */
RippleButton {
    id: row

    property var link: null
    property int position: 0
    property int count: 1
    property var menu: null
    property bool selectable: false
    property bool selected: false
    signal removeRequested()
    signal toggleRequested()

    // Fields that win over the resolver's (picker results not yet linked).
    property var override: null
    // Appended to the subtitle, e.g. "same space".
    property string extra: ""
    readonly property var info: Object.assign(LinkResolver.resolve(row.link), row.override ?? {})
    readonly property string appName: LinkResolver.appName(row.info.type)
    readonly property real topR: row.position === 0 ? 12 : 4
    readonly property real bottomR: row.position === row.count - 1 ? 12 : 4
    readonly property var shapes: [MaterialShape.Shape.Cookie9Sided, MaterialShape.Shape.Cookie6Sided, MaterialShape.Shape.Clover4Leaf, MaterialShape.Shape.Burst]

    implicitHeight: Math.max(DashboardStyle.linkRowHeight, body.implicitHeight + 12)
    topLeftRadius: row.topR
    topRightRadius: row.topR
    bottomLeftRadius: row.bottomR
    bottomRightRadius: row.bottomR
    toggled: row.selected
    colBackground: DashboardStyle.hst
    colBackgroundHover: DashboardStyle.hstHover
    colBackgroundToggled: DashboardStyle.sc
    colBackgroundToggledHover: DashboardStyle.scHover
    colRipple: DashboardStyle.hstActive
    colRippleToggled: DashboardStyle.scActive
    Accessible.name: row.info.title + ", " + row.info.subtitle
    onClicked: row.selectable ? row.toggleRequested() : (row.info.exists !== false ? LinkOpener.open(row.link) : null)
    altAction: () => {
        if (row.menu && !row.selectable)
            row.menu.openAtItem(row, [[{ icon: "link_off", label: Translation.tr("Remove link"), danger: true, onClick: () => row.removeRequested() }]], { align: "right", width: 220 });
    }

    contentItem: RowLayout {
        id: body
        anchors.fill: parent
        anchors.leftMargin: 8
        anchors.rightMargin: 6
        anchors.topMargin: 6
        anchors.bottomMargin: 6
        spacing: 12

        ShapeIcon {
            size: DashboardStyle.rowShape
            shape: row.selected ? MaterialShape.Shape.Cookie12Sided : row.shapes[Types.ORDER.indexOf(row.info.type) % row.shapes.length]
            color: row.selected ? DashboardStyle.tc : DashboardStyle.sc
            symbol: row.info.icon
            iconSize: 20
            iconColor: row.selected ? DashboardStyle.ontc : DashboardStyle.onsc
        }

        ColumnLayout {
            Layout.fillWidth: true
            spacing: 0

            DText {
                Layout.fillWidth: true
                text: row.info.title
                size: DashboardStyle.bodySize
                lineHeightPx: 20
                weight: DashboardStyle.weightTitle
                color: row.info.exists === false ? DashboardStyle.sub : (row.selected ? DashboardStyle.onsc : DashboardStyle.tx)
                font.strikeout: row.info.exists === false
            }

            DText {
                Layout.fillWidth: true
                text: row.info.exists === false ? Translation.tr("Item not found") : [row.info.detail ?? row.info.subtitle, row.appName, row.extra].filter(part => part).join(" · ")
                size: DashboardStyle.smallSize
                lineHeightPx: 16
                weight: DashboardStyle.weightMedium
                color: row.selected ? DashboardStyle.onsc : DashboardStyle.sub
            }
        }

        IconButton {
            visible: !row.selectable && row.info.exists !== false
            size: 40
            iconSize: 20
            symbol: "open_in_new"
            fg: DashboardStyle.sub
            tooltip: Translation.tr("Open in %1").arg(row.appName)
            onClicked: LinkOpener.open(row.link)
        }

        Rectangle {
            visible: row.selectable
            implicitWidth: 40
            implicitHeight: 40
            radius: 20
            color: row.selected ? DashboardStyle.p : DashboardStyle.l1

            MaterialSymbol {
                anchors.centerIn: parent
                text: row.selected ? "check" : "add"
                iconSize: 22
                color: row.selected ? DashboardStyle.onp : DashboardStyle.tx
            }
        }
    }
}
