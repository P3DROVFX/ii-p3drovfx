import QtQuick
import QtQuick.Layouts
import qs.services
import qs.monitor

/// Reusable side sheet: badge + title + close button header, scrolling body, optional pinned footer.
Rectangle {
    id: root
    property string shape: MonitorStyle.shapes.cookie9
    property string icon: ""
    property color badgeColor: MonitorStyle.p
    property color badgeIconColor: MonitorStyle.onp
    property string title: ""
    property string subtitle: ""
    property real bodySpacing: 0
    default property alias content: bodyCol.data
    property alias footer: footerCol.data
    signal closeRequested

    radius: MonitorStyle.radiusCard
    color: MonitorStyle.hi

    ColumnLayout {
        anchors.fill: parent
        anchors.margins: 18
        spacing: 0

        RowLayout {
            Layout.fillWidth: true
            Layout.fillHeight: false
            spacing: 12

            ShapeBadge {
                Layout.fillWidth: false
                shape: root.shape
                icon: root.icon
                size: 48
                iconSize: 24
                color: root.badgeColor
                iconColor: root.badgeIconColor
            }

            ColumnLayout {
                Layout.fillWidth: true
                Layout.fillHeight: false
                spacing: 0

                MText {
                    Layout.fillWidth: true
                    text: root.title
                    size: 24
                    leading: 28
                    axes: MonitorStyle.axesWide
                    color: MonitorStyle.tx
                }
                MText {
                    visible: root.subtitle.length > 0
                    Layout.fillWidth: true
                    text: root.subtitle
                    size: 14
                    leading: 18
                    axes: MonitorStyle.axesText
                    color: MonitorStyle.sub
                }
            }

            IconButton {
                Layout.preferredWidth: 44
                Layout.preferredHeight: 44
                Layout.fillHeight: false
                icon: "close"
                base: MonitorStyle.hst
                label: Translation.tr("Close panel")
                onClicked: {
                    root.closeRequested();
                    MonitorStore.closeSheet();
                }
            }
        }

        Flickable {
            id: flick
            Layout.fillWidth: true
            Layout.fillHeight: true
            contentWidth: width
            contentHeight: bodyCol.implicitHeight
            clip: true
            boundsBehavior: Flickable.StopAtBounds

            ColumnLayout {
                id: bodyCol
                width: flick.width
                spacing: root.bodySpacing
            }
        }

        ColumnLayout {
            id: footerCol
            Layout.fillWidth: true
            Layout.fillHeight: false
            visible: footerCol.children.length > 0
            spacing: 0
        }
    }
}
