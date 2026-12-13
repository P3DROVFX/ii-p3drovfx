import QtQuick
import QtQuick.Layouts
import qs.services
import qs.modules.common
import qs.modules.common.widgets
import qs.calendar.dashboard

/**
 * Side sheet layout: header (shape 48 on pc + icon 24, title 22/26 650,
 * subtitle 13, close 44 on hst), a scrolling body (default slot, gap 12) and
 * a footer slot. Padding 18, gap 14. The sheet surface itself is the host's.
 */
Item {
    id: root

    property var shape: MaterialShape.Shape.Cookie12Sided
    property string symbol: ""
    property string title: ""
    property string subtitle: ""
    property alias titleItem: titleText
    property bool editableTitle: false
    property bool showBack: false
    default property alias content: body.data
    property alias footer: footerSlot.data
    property alias flickable: flick
    property real bodySpacing: 12
    signal closeRequested()
    signal backRequested()
    signal titleEdited(string text)

    function editTitle(): void {
        if (!root.editableTitle)
            return;
        titleEditor.text = root.title;
        titleEditor.visible = true;
        titleEditor.forceActiveFocus();
        titleEditor.selectAll();
    }

    Accessible.role: Accessible.Dialog
    Accessible.name: root.title

    ColumnLayout {
        anchors.fill: parent
        anchors.margins: DashboardStyle.sheetPadding
        spacing: DashboardStyle.sheetGap

        RowLayout {
            Layout.fillWidth: true
            spacing: 12

            IconButton {
                Layout.alignment: Qt.AlignTop
                visible: root.showBack
                symbol: "arrow_back"
                bg: "transparent"
                tooltip: Translation.tr("Back")
                onClicked: root.backRequested()
            }

            ShapeIcon {
                Layout.alignment: Qt.AlignTop
                size: DashboardStyle.sheetShape
                shape: root.shape
                color: DashboardStyle.pc
                symbol: root.symbol
                iconSize: 24
                iconColor: DashboardStyle.onpc
            }

            ColumnLayout {
                Layout.fillWidth: true
                spacing: 0

                Item {
                    Layout.fillWidth: true
                    implicitHeight: titleText.implicitHeight

                    DText {
                        id: titleText
                        width: parent.width
                        visible: !titleEditor.visible
                        text: root.title
                        size: DashboardStyle.sheetTitleSize
                        lineHeightPx: DashboardStyle.sheetTitleLine
                        weight: DashboardStyle.weightTitle
                        wrapMode: Text.Wrap
                        maximumLineCount: 3
                        Accessible.role: Accessible.Heading

                        MouseArea {
                            anchors.fill: parent
                            enabled: root.editableTitle
                            cursorShape: root.editableTitle ? Qt.IBeamCursor : Qt.ArrowCursor
                            onDoubleClicked: root.editTitle()
                        }
                    }

                    TextInput {
                        id: titleEditor
                        visible: false
                        width: parent.width
                        color: DashboardStyle.tx
                        font.family: Appearance.font.family.main
                        font.pixelSize: DashboardStyle.sheetTitleSize
                        font.variableAxes: ({ "wght": DashboardStyle.weightTitle, "wdth": 100 })
                        selectionColor: DashboardStyle.tint(DashboardStyle.p, 30)
                        wrapMode: TextInput.Wrap
                        Keys.onReturnPressed: titleEditor.commit()
                        Keys.onEscapePressed: event => {
                            titleEditor.visible = false;
                            event.accepted = true;
                        }
                        onActiveFocusChanged: if (!activeFocus && visible) commit()
                        function commit() {
                            const text = titleEditor.text.trim();
                            titleEditor.visible = false;
                            if (text.length > 0 && text !== root.title)
                                root.titleEdited(text);
                        }
                    }
                }

                DText {
                    Layout.fillWidth: true
                    visible: text.length > 0
                    text: root.subtitle
                    size: DashboardStyle.metaSize
                    lineHeightPx: 18
                    color: DashboardStyle.sub
                }
            }

            IconButton {
                Layout.alignment: Qt.AlignTop
                symbol: "close"
                bg: DashboardStyle.hst
                tooltip: Translation.tr("Close") + " (Esc)"
                onClicked: root.closeRequested()
            }
        }

        Flickable {
            id: flick
            Layout.fillWidth: true
            Layout.fillHeight: true
            contentWidth: width
            contentHeight: body.implicitHeight
            boundsBehavior: Flickable.StopAtBounds
            clip: true

            ColumnLayout {
                id: body
                width: flick.width
                spacing: root.bodySpacing
            }
        }

        Item {
            id: footerSlot
            Layout.fillWidth: true
            implicitHeight: childrenRect.height
            visible: children.length > 0
        }
    }
}
