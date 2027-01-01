pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Layouts
import qs.services
import qs.modules.common
import qs.modules.common.widgets
import ".."

/// The files that were copied or cut, here or in another app, with a button that pastes them in the
/// folder on the screen. Only there while there are some: it opens its place in the sidebar and
/// closes it again.
Item {
    id: deck
    required property var store
    property bool collapsed: false
    signal pasteRequested()

    readonly property var files: deck.store?.sidebarClipboard && Array.from(deck.store.clip?.paths ?? []).length > 0 ? deck.store.clip : null
    readonly property bool present: !!deck.files
    property var last: null // what it still shows on its way out
    readonly property real gap: 8
    onFilesChanged: {
        if (!deck.files)
            return;
        const other = deck.last && deck.shown > 0.5;
        deck.last = deck.files;
        if (other && !FileManagerStyle.reducedMotion)
            pop.restart();
    }

    property real shown: deck.present ? 1 : 0
    Behavior on shown {
        enabled: !FileManagerStyle.reducedMotion
        animation: FileManagerStyle.motionDefault.numberAnimation.createObject(this)
    }
    property real cardHeight: root.implicitHeight
    Behavior on cardHeight { // another number of files, or the sidebar folding
        enabled: !FileManagerStyle.reducedMotion && deck.shown > 0.99
        animation: FileManagerStyle.motionDefault.numberAnimation.createObject(this)
    }
    visible: deck.present || deck.shown > 0.001
    implicitHeight: Math.max(0, deck.shown) * (deck.cardHeight + deck.gap)
    clip: deck.shown < 0.999

    SequentialAnimation { // other files took the place of these
        id: pop
        NumberAnimation { target: root; property: "scale"; to: 0.96; duration: 90; easing.type: Easing.OutCubic }
        NumberAnimation { target: root; property: "scale"; to: 1; duration: 320; easing.type: Easing.OutBack; easing.overshoot: 2 }
    }

    Rectangle {
        id: root
        property alias store: deck.store
        property alias collapsed: deck.collapsed
        readonly property var paths: Array.from(deck.last?.paths ?? [])
        readonly property bool cut: deck.last?.op === "cut"
        readonly property bool canPaste: !root.store?.isVirtual(root.store.currentLocation)
        readonly property string what: paths.length === 1 ? nameOf(paths[0]) : Translation.tr("%1 items").arg(paths.length)
        readonly property string hint: canPaste ? (cut ? Translation.tr("Move here") : Translation.tr("Paste here")) : Translation.tr("Open a folder to paste")
        function nameOf(path: string): string {
            return path.slice(path.lastIndexOf("/") + 1);
        }

        y: deck.gap
        width: parent.width
        height: deck.cardHeight
        clip: true
        opacity: Math.max(0, Math.min(1, deck.shown * 1.6 - 0.6))
        transform: Scale { // on top of the pop's own
            origin.x: root.width / 2
            origin.y: root.height
            xScale: 0.9 + 0.1 * deck.shown
            yScale: xScale
        }
        implicitHeight: collapsed ? 56 : column.implicitHeight + 20
        radius: collapsed ? 20 : FileManagerStyle.radiusLarge
        color: FileManagerStyle.colSecondaryContainer

        RippleButton {
            id: small
            visible: root.collapsed
            anchors.fill: parent
            buttonRadius: root.radius
            padding: 0
            enabled: root.canPaste
            colBackground: "transparent"
            colBackgroundHover: Qt.alpha(FileManagerStyle.colOnSecondaryContainer, 0.1)
            onClicked: deck.pasteRequested()
            contentItem: Item {
                MaterialSymbol {
                    anchors.centerIn: parent
                    text: root.cut ? "content_cut" : "content_paste"
                    iconSize: 22
                    fill: 1
                    color: FileManagerStyle.colOnSecondaryContainer
                }
                StyledText {
                    anchors { horizontalCenter: parent.horizontalCenter; horizontalCenterOffset: 16; top: parent.top; topMargin: 6 }
                    text: String(root.paths.length)
                    font.pixelSize: 11
                    font.weight: Font.Bold
                    color: FileManagerStyle.colOnSecondaryContainer
                }
            }
            StyledToolTip { text: `${root.what} · ${root.hint}` }
        }

        ColumnLayout {
            id: column
            visible: !root.collapsed
            anchors { left: parent.left; right: parent.right; top: parent.top; margins: 10; leftMargin: 14 }
            spacing: 2

            RowLayout {
                Layout.fillWidth: true
                spacing: 8
                MaterialSymbol {
                    text: root.cut ? "content_cut" : "content_paste"
                    iconSize: 18
                    fill: 1
                    color: FileManagerStyle.colOnSecondaryContainer
                }
                StyledText {
                    Layout.fillWidth: true
                    text: root.cut ? Translation.tr("Cut") : Translation.tr("Copied")
                    font.pixelSize: 12
                    font.weight: Font.DemiBold
                    color: FileManagerStyle.colOnSecondaryContainer
                    opacity: 0.8
                }
                RippleButton {
                    implicitWidth: 28
                    implicitHeight: 28
                    buttonRadius: 14
                    padding: 0
                    colBackground: "transparent"
                    colBackgroundHover: Qt.alpha(FileManagerStyle.colOnSecondaryContainer, 0.12)
                    onClicked: root.store.clearClip()
                    contentItem: MaterialSymbol {
                        horizontalAlignment: Text.AlignHCenter
                        text: "close"
                        iconSize: 16
                        color: FileManagerStyle.colOnSecondaryContainer
                    }
                    StyledToolTip { text: Translation.tr("Clear") }
                }
            }
            Repeater {
                model: root.paths.slice(0, 3)
                StyledText {
                    required property string modelData
                    Layout.fillWidth: true
                    Layout.rightMargin: 4
                    text: root.nameOf(modelData)
                    elide: Text.ElideMiddle
                    font.pixelSize: 13
                    font.weight: Font.Medium
                    color: FileManagerStyle.colOnSecondaryContainer
                }
            }
            StyledText {
                visible: root.paths.length > 3
                text: Translation.tr("and %1 more").arg(root.paths.length - 3)
                font.pixelSize: 12
                color: FileManagerStyle.colOnSecondaryContainer
                opacity: 0.8
            }
            RippleButton {
                Layout.fillWidth: true
                Layout.topMargin: 6
                Layout.rightMargin: 4
                implicitHeight: 34
                buttonRadius: 17
                padding: 0
                enabled: root.canPaste
                opacity: enabled ? 1 : 0.6
                colBackground: FileManagerStyle.colPrimary
                colBackgroundHover: FileManagerStyle.colPrimaryHover
                onClicked: deck.pasteRequested()
                contentItem: StyledText {
                    horizontalAlignment: Text.AlignHCenter
                    verticalAlignment: Text.AlignVCenter
                    text: root.hint
                    elide: Text.ElideRight
                    font.pixelSize: 13
                    font.weight: Font.Bold
                    color: FileManagerStyle.colOnPrimary
                }
            }
        }
    }
}
