import QtQuick
import QtQuick.Layouts
import qs.modules.common
import qs.modules.common.widgets
import qs.calendar.dashboard
import qs.calendar.dashboard.components

/**
 * A 52-px row of the Space cards on l2, grouped corners 23/6 by position:
 * a shape (or a date block), title 14/650, subtitle 12 and a trailing icon.
 */
RippleButton {
    id: row

    property int position: 0
    property int count: 1
    property string title: ""
    property string subtitle: ""
    property Component artwork: null
    property string symbol: ""
    property var shape: MaterialShape.Shape.Circle
    property real shapeSize: 36
    property color shapeColor: DashboardStyle.sc
    property color iconColor: DashboardStyle.onsc
    // Date block instead of the shape: day number + weekday caption.
    property var date: null
    property bool highlight: false
    property string trailing: ""
    property color trailingColor: DashboardStyle.sub
    property real trailingFill: 0
    property bool dot: false

    readonly property real topR: row.position === 0 ? DashboardStyle.radiusGroupOuter : DashboardStyle.radiusGroupInner
    readonly property real bottomR: row.position === row.count - 1 ? DashboardStyle.radiusGroupOuter : DashboardStyle.radiusGroupInner

    Layout.fillWidth: true
    implicitHeight: 52
    topLeftRadius: row.topR
    topRightRadius: row.topR
    bottomLeftRadius: row.bottomR
    bottomRightRadius: row.bottomR
    colBackground: DashboardStyle.l2
    colBackgroundHover: DashboardStyle.l2Hover
    colRipple: DashboardStyle.l2Active
    Accessible.name: row.title + (row.subtitle ? ", " + row.subtitle : "")

    contentItem: RowLayout {
        anchors.fill: parent
        anchors.leftMargin: row.date ? 6 : 8
        anchors.rightMargin: 12
        spacing: 12

        Rectangle {
            visible: row.date !== null
            implicitWidth: 40
            implicitHeight: 40
            radius: 12
            color: row.highlight ? DashboardStyle.pc : DashboardStyle.sc

            Column {
                anchors.centerIn: parent

                DText {
                    anchors.horizontalCenter: parent.horizontalCenter
                    text: row.date ? String(row.date.getDate()) : ""
                    size: 16
                    lineHeightPx: 17
                    weight: DashboardStyle.weightBold
                    color: row.highlight ? DashboardStyle.onpc : DashboardStyle.onsc
                    elide: Text.ElideNone
                }

                DText {
                    anchors.horizontalCenter: parent.horizontalCenter
                    text: row.date ? DashboardFormat.weekdayShort(row.date).replace(".", "").toUpperCase() : ""
                    size: 10
                    weight: DashboardStyle.weightBold
                    color: row.highlight ? DashboardStyle.onpc : DashboardStyle.onsc
                    elide: Text.ElideNone
                }
            }
        }

        Loader {
            visible: !!row.artwork
            Layout.preferredWidth: row.shapeSize
            Layout.preferredHeight: row.shapeSize
            sourceComponent: row.artwork
        }

        ShapeIcon {
            visible: row.date === null && !row.artwork
            size: row.shapeSize
            shape: row.shape
            color: row.shapeColor
            symbol: row.symbol
            iconSize: 18
            iconColor: row.iconColor
        }

        ColumnLayout {
            Layout.fillWidth: true
            spacing: 0

            DText {
                Layout.fillWidth: true
                text: row.title
                size: 14
                lineHeightPx: 19
                weight: DashboardStyle.weightTitle
            }

            DText {
                Layout.fillWidth: true
                visible: text.length > 0
                text: row.subtitle
                size: 12
                lineHeightPx: 16
                weight: DashboardStyle.weightMedium
                color: DashboardStyle.sub
            }
        }

        Rectangle {
            visible: row.dot
            implicitWidth: 10
            implicitHeight: 10
            radius: 5
            color: DashboardStyle.p
        }

        MaterialSymbol {
            visible: row.trailing.length > 0
            text: row.trailing
            iconSize: 18
            fill: row.trailingFill
            color: row.trailingColor
        }
    }
}
