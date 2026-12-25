import QtQuick
import QtQuick.Layouts
import qs.monitor

/**
 * One card in the hardware overview grid or the all-disks grid.
 * Supports three proportions from the prototype: tall (spans 2 rows), horizontal (wide single row),
 * and compact/grid (single-row square or DisksPage 4-column card with usage bar).
 */
DynCard {
    id: root
    property string title: ""
    property string tag: ""
    property string art: ""
    property var cores: []
    property real level: 100
    property string note: ""
    property string name: ""
    property string about: ""
    property bool tall: false
    property bool horizontal: false
    property bool gridCard: false
    property int span: 2
    property bool showBar: false
    property real barValue: 0
    property color barColor: MonitorStyle.p
    property color textColor: MonitorStyle.tx

    readonly property bool roomy: root.tall || root.gridCard
    readonly property real padTop: root.roomy ? 22 : root.horizontal ? 18 : 16
    readonly property real padRight: root.roomy ? 24 : root.horizontal ? 22 : 18
    readonly property real padBottom: root.roomy ? 22 : root.horizontal ? 20 : 16
    readonly property real padLeft: root.roomy ? 24 : root.horizontal ? 22 : 18
    readonly property real nameSize: root.gridCard ? 28 : root.tall ? 30 : root.horizontal ? (root.span > 3 ? 23 : 21) : 18
    readonly property real nameLeading: root.nameSize * (root.roomy ? 1.05 : root.horizontal ? 1.1 : 1.12)

    base: MonitorStyle.l1
    radii: MonitorStyle.radiusCard
    lift: root.clickable
    clip: true

    ColumnLayout {
        anchors {
            fill: parent
            topMargin: root.padTop
            rightMargin: root.padRight
            bottomMargin: root.padBottom
            leftMargin: root.padLeft
        }
        spacing: 0

        // Top header: title on the left, live temperature / status / percentage on the right
        RowLayout {
            Layout.fillWidth: true
            Layout.fillHeight: false
            spacing: 8

            MText {
                Layout.fillWidth: true
                text: root.title
                size: 16
                leading: 22
                axes: MonitorStyle.axesStrong
                color: root.textColor
                elide: Text.ElideRight
            }
            MText {
                Layout.fillWidth: false
                visible: root.tag.length > 0
                text: root.tag
                size: 16
                leading: 22
                axes: MonitorStyle.axesValue
                color: root.textColor
            }
        }

        // Optional paragraph (used by the virtual machine card)
        MText {
            visible: root.note.length > 0
            Layout.fillWidth: true
            Layout.fillHeight: true
            Layout.topMargin: 18
            Layout.bottomMargin: 18
            text: root.note
            size: 19
            leading: 27
            axes: MonitorStyle.axesText
            color: root.textColor
            wrapMode: Text.WordWrap
            verticalAlignment: Text.AlignTop
        }

        // Horizontal body (wide single-row cards)
        RowLayout {
            visible: root.horizontal
            Layout.fillWidth: true
            Layout.fillHeight: true
            Layout.topMargin: 6
            spacing: 18

            PartArt {
                visible: root.art.length > 0
                Layout.fillWidth: false
                Layout.fillHeight: false
                Layout.preferredWidth: Math.round(Math.max(40, (root.width - root.padLeft - root.padRight)) * (root.span > 3 ? 0.38 : 0.42))
                Layout.preferredHeight: Math.min(112, Math.max(40, root.height - root.padTop - root.padBottom - 28))
                Layout.alignment: Qt.AlignVCenter
                art: root.art
                surface: root.base
                cores: root.cores
                level: root.level
            }

            ColumnLayout {
                Layout.fillWidth: true
                Layout.fillHeight: false
                Layout.alignment: Qt.AlignVCenter
                spacing: 0

                MText {
                    Layout.fillWidth: true
                    text: root.name
                    size: root.nameSize
                    leading: root.nameLeading
                    axes: MonitorStyle.axesWide
                    font.letterSpacing: root.nameSize * -0.03
                    color: root.textColor
                    wrapMode: Text.WordWrap
                    elide: Text.ElideNone
                }
                MText {
                    Layout.fillWidth: true
                    Layout.topMargin: 6
                    visible: root.about.length > 0
                    text: root.about
                    size: 15
                    leading: 19
                    axes: MonitorStyle.axesText
                    color: root.textColor
                    wrapMode: Text.WordWrap
                    elide: Text.ElideNone
                }
            }
        }

        // Vertical body (tall, compact, and disk-grid cards)
        ColumnLayout {
            visible: !root.horizontal
            Layout.fillWidth: true
            Layout.fillHeight: true
            spacing: 0

            PartArt {
                visible: root.note.length === 0 && root.art.length > 0
                Layout.fillWidth: true
                Layout.fillHeight: true
                Layout.topMargin: root.roomy ? 16 : 8
                Layout.bottomMargin: root.roomy ? 18 : 10
                art: root.art
                surface: root.base
                cores: root.cores
                level: root.level
            }

            MText {
                Layout.fillWidth: true
                text: root.name
                size: root.nameSize
                leading: root.nameLeading
                axes: MonitorStyle.axesWide
                font.letterSpacing: root.nameSize * -0.03
                color: root.textColor
                wrapMode: Text.WordWrap
                elide: Text.ElideNone
            }
            MText {
                Layout.fillWidth: true
                Layout.topMargin: 6
                visible: root.about.length > 0
                text: root.about
                size: 15
                leading: 19
                axes: MonitorStyle.axesText
                color: root.textColor
                wrapMode: Text.WordWrap
                elide: Text.ElideNone
            }

            // Matches CSS flex: 1 on both the note paragraph and the bottom block.
            Item {
                visible: root.note.length > 0
                Layout.fillHeight: true
            }
        }

        // Usage bar (DisksPage cards)
        Rectangle {
            visible: root.showBar
            Layout.fillWidth: true
            Layout.preferredHeight: 14
            Layout.topMargin: 14
            radius: 7
            color: MonitorStyle.hst

            Rectangle {
                anchors { left: parent.left; top: parent.top; bottom: parent.bottom }
                width: Math.max(0, Math.min(1, root.barValue / 100)) * parent.width
                radius: 7
                color: root.barColor

                Behavior on width {
                    enabled: !MonitorStyle.still
                    NumberAnimation { duration: MonitorStyle.slow }
                }
            }
        }
    }
}
