import QtQuick
import QtQuick.Layouts
import qs.services
import qs.music

// Destructive confirmation (§10.3): full-window scrim (click = Cancel), 420 box, hi, r32,
// pad 24, gap 12. Cancel (dashed, initial focus) + danger action. Tab stays inside, Esc cancels.
Item {
    id: root
    property var spec: null
    readonly property bool open: !!spec
    anchors.fill: parent
    z: 40
    visible: open

    function show(s) {
        spec = s;
        Qt.callLater(() => cancelButton.forceActiveFocus());
    }
    function close() { spec = null; }

    Rectangle {
        anchors.fill: parent
        color: MusicStyle.colScrim
        MouseArea {
            anchors.fill: parent
            onClicked: root.close()
        }
    }
    Rectangle {
        id: box
        anchors.centerIn: parent
        width: Math.min(MusicStyle.dialogWidth, root.width - MusicStyle.windowPadding * 2)
        implicitHeight: col.implicitHeight + MusicStyle.dialogPadding * 2
        radius: MusicStyle.bannerRadius
        color: MusicStyle.colFloatingSurface
        Accessible.role: Accessible.Dialog
        Accessible.name: root.spec?.title || ""
        Keys.onEscapePressed: root.close()
        MouseArea { anchors.fill: parent }
        ColumnLayout {
            id: col
            anchors.left: parent.left
            anchors.right: parent.right
            anchors.top: parent.top
            anchors.margins: MusicStyle.dialogPadding
            spacing: MusicStyle.gap
            MusicShapeIcon {
                size: MusicStyle.dialogShape
                iconSize: MusicStyle.dialogIcon
                shape: "Cookie9Sided"
                symbol: root.spec?.icon || "help"
                backgroundColor: root.spec?.danger ? MusicStyle.colErrorContainer : MusicStyle.colTertiaryContainer
                iconColor: root.spec?.danger ? MusicStyle.colOnErrorContainer : MusicStyle.colOnTertiaryContainer
            }
            MusicText {
                Layout.fillWidth: true
                text: root.spec?.title || ""
                wrapMode: Text.Wrap
                color: MusicStyle.colOnSurface
                font.pixelSize: MusicStyle.dialogTitleSize
                font.weight: MusicStyle.textCardTitleWeight
                lineHeightMode: Text.FixedHeight
                lineHeight: MusicStyle.dialogTitleLineHeight
            }
            MusicText {
                Layout.fillWidth: true
                text: root.spec?.body || ""
                wrapMode: Text.Wrap
                color: MusicStyle.colSubtext
                font.pixelSize: MusicStyle.dialogBodySize
                lineHeightMode: Text.FixedHeight
                lineHeight: MusicStyle.dialogBodyLineHeight
            }
            Rectangle {
                Layout.fillWidth: true
                visible: !!root.spec?.extraText
                implicitHeight: extra.implicitHeight + MusicStyle.gap * 2
                radius: MusicStyle.trackGroupRadius
                color: MusicStyle.colSurfaceHighest
                MusicText {
                    id: extra
                    anchors.fill: parent
                    anchors.margins: MusicStyle.gap
                    text: root.spec?.extraText || ""
                    wrapMode: Text.Wrap
                    color: MusicStyle.colOnSurface
                    font.pixelSize: MusicStyle.textBodySize
                }
            }
            RowLayout {
                Layout.fillWidth: true
                Layout.topMargin: MusicStyle.gapSmall
                spacing: MusicStyle.gapSmall
                Item { Layout.fillWidth: true }
                MusicDashedButton {
                    id: cancelButton
                    label: Translation.tr("Cancel")
                    KeyNavigation.tab: actionButton
                    KeyNavigation.backtab: actionButton
                    onClicked: root.close()
                }
                MusicButton {
                    id: actionButton
                    kind: root.spec?.danger === false ? "error" : "danger"
                    symbol: root.spec?.actionIcon || ""
                    label: root.spec?.action || ""
                    KeyNavigation.tab: cancelButton
                    KeyNavigation.backtab: cancelButton
                    onClicked: {
                        const run = root.spec?.run;
                        root.close();
                        if (typeof run === "function") run();
                    }
                }
            }
        }
    }
}
