pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Layouts
import Quickshell
import Quickshell.Widgets
import qs.services
import qs.modules.common
import qs.modules.common.functions
import qs.modules.common.widgets
import ".."
import "../FileManagerFormat.js" as Fmt

/**
 * Home Hero Bento Block matching Home.tsx:Hero.
 *
 * Features Cookie12 + Clover8 ornaments, time-of-day greeting with real OS username,
 * live date, real free disk space + active transfers summary, global search form,
 * quick navigation pills (Downloads/Pictures/Projects), and Customize Home button.
 */
ClippingRectangle {
    id: root

    required property var store
    property int paneIndex: 0

    readonly property string rawUser: String(Quickshell.env("USER") ?? "user")
    readonly property string displayUser: rawUser.length > 0 ? (rawUser.charAt(0).toUpperCase() + rawUser.slice(1)) : "User"
    readonly property string greeting: {
        const h = new Date().getHours();
        if (h < 12) return Translation.tr("Good morning");
        if (h < 18) return Translation.tr("Good afternoon");
        return Translation.tr("Good evening");
    }
    readonly property string todayLabel: Qt.formatDate(new Date(), "dddd, d MMMM")

    readonly property real freeDiskBytes: {
        let sum = 0;
        const list = FileManagerService.roots ?? [];
        for (let i = 0; i < list.length; i++) {
            const r = list[i];
            if (r.type === "disk" && r.mounted !== false && Number(r.total ?? 0) > 0)
                sum += Math.max(0, Number(r.total ?? 0) - Number(r.used ?? 0));
        }
        return sum;
    }

    readonly property int runningTransfers: {
        let c = 0;
        const list = TransferService.transfers ?? [];
        for (let i = 0; i < list.length; i++) {
            if (list[i].status === "running")
                c++;
        }
        return c;
    }

    readonly property int starredCount: (root.store?.starredPaths ?? []).length

    radius: 28
    color: FileManagerStyle.colPrimaryContainer

    // Decorative clipped M3E shape ornaments
    MaterialShape {
        shape: MaterialShape.Shape.Cookie12Sided
        implicitSize: 380
        color: Qt.alpha(FileManagerStyle.colOnPrimaryContainer, 0.07)
        anchors.top: parent.top
        anchors.right: parent.right
        anchors.topMargin: -90
        anchors.rightMargin: -105
    }

    MaterialShape {
        shape: MaterialShape.Shape.Clover8Leaf
        implicitSize: 165
        color: Qt.alpha(FileManagerStyle.colOnPrimaryContainer, 0.05)
        anchors.bottom: parent.bottom
        anchors.right: parent.right
        anchors.bottomMargin: -72
        anchors.rightMargin: 130
    }

    ColumnLayout {
        anchors.fill: parent
        anchors.margins: 24
        spacing: 0

        // Date row
        Row {
            spacing: 8
            opacity: 0.82

            MaterialSymbol {
                anchors.verticalCenter: parent.verticalCenter
                text: "wb_twilight"
                iconSize: 18
                color: FileManagerStyle.colOnPrimaryContainer
            }

            StyledText {
                anchors.verticalCenter: parent.verticalCenter
                text: root.todayLabel
                font.pixelSize: 13
                font.weight: Font.DemiBold
                color: FileManagerStyle.colOnPrimaryContainer
            }
        }

        // Expressive greeting
        Row {
            Layout.topMargin: 10
            spacing: 8

            StyledText {
                text: `${root.greeting},`
                font.family: FileManagerStyle.fontTitle
                font.pixelSize: root.width > 640 ? 50 : 38
                font.variableAxes: FileManagerStyle.axesDisplay
                color: FileManagerStyle.colOnPrimaryContainer
            }

            StyledText {
                text: `${root.displayUser}.`
                font.family: FileManagerStyle.fontTitle
                font.pixelSize: root.width > 640 ? 50 : 38
                font.italic: true
                font.weight: Font.Light
                color: FileManagerStyle.colOnPrimaryContainer
            }
        }

        // Real summary paragraph
        StyledText {
            Layout.fillWidth: true
            Layout.maximumWidth: 560
            Layout.topMargin: 8
            wrapMode: Text.WordWrap
            opacity: 0.90
            textFormat: Text.RichText
            text: Translation.tr("You have <b>%1 free</b> on your drives, <b>%2 starred</b> items and <b>%3 %4</b> in progress.")
                .arg(Fmt.fmtSize(root.freeDiskBytes, 1))
                .arg(root.starredCount)
                .arg(root.runningTransfers)
                .arg(root.runningTransfers === 1 ? Translation.tr("transfer") : Translation.tr("transfers"))
            font.pixelSize: 14
            color: FileManagerStyle.colOnPrimaryContainer
        }

        Item { Layout.fillHeight: true }

        // Bottom bar: Global Search + Quick Nav Pills + Customize Home
        RowLayout {
            Layout.fillWidth: true
            spacing: 8

            // Global search pill
            Rectangle {
                Layout.fillWidth: true
                Layout.maximumWidth: 360
                implicitHeight: 46
                radius: 23
                color: Qt.alpha(FileManagerStyle.colOnPrimaryContainer, heroSearch.activeFocus ? 0.17 : 0.11)

                RowLayout {
                    anchors.fill: parent
                    anchors.leftMargin: 16
                    anchors.rightMargin: 10
                    spacing: 8

                    MaterialSymbol {
                        text: "search"
                        iconSize: 20
                        color: FileManagerStyle.colOnPrimaryContainer
                    }

                    TextInput {
                        id: heroSearch
                        Layout.fillWidth: true
                        Layout.fillHeight: true
                        verticalAlignment: TextInput.AlignVCenter
                        color: FileManagerStyle.colOnPrimaryContainer
                        selectionColor: FileManagerStyle.colPrimary
                        selectedTextColor: FileManagerStyle.colOnPrimary
                        font.family: FileManagerStyle.fontMain
                        font.pixelSize: 14
                        font.weight: Font.Medium
                        clip: true

                        HoverHandler {
                            cursorShape: Qt.IBeamCursor
                        }

                        onAccepted: {
                            const q = text.trim();
                            if (q.length === 0) return;
                            root.store.navigate(root.store.homePath, root.paneIndex);
                            root.store.setPane({ query: q }, root.paneIndex);
                        }

                        StyledText {
                            anchors.fill: parent
                            verticalAlignment: Text.AlignVCenter
                            visible: heroSearch.text.length === 0
                            text: Translation.tr("Search everything…")
                            font.pixelSize: 14
                            color: Qt.alpha(FileManagerStyle.colOnPrimaryContainer, 0.62)
                        }
                    }

                    Rectangle {
                        visible: root.width > 480
                        implicitHeight: 22
                        implicitWidth: kbdLbl.implicitWidth + 14
                        radius: 11
                        color: Qt.alpha(FileManagerStyle.colOnPrimaryContainer, 0.13)

                        StyledText {
                            id: kbdLbl
                            anchors.centerIn: parent
                            text: "Ctrl F"
                            font.pixelSize: 11
                            font.weight: Font.Bold
                            color: FileManagerStyle.colOnPrimaryContainer
                        }
                    }
                }
            }

            // Quick nav pills (shown when card has comfortable width)
            Repeater {
                model: root.width > 680 ? [
                    { icon: "download", label: Translation.tr("Downloads"), path: FileUtils.trimFileProtocol(Directories.downloads) },
                    { icon: "image", label: Translation.tr("Pictures"), path: FileUtils.trimFileProtocol(Directories.pictures) },
                    { icon: "code_blocks", label: Translation.tr("Projects"), path: root.store.homePath + "/Projects" }
                ] : []

                delegate: RippleButton {
                    id: qNav
                    required property var modelData
                    implicitHeight: 46
                    implicitWidth: qNavRow.implicitWidth + 28
                    buttonRadius: 23
                    padding: 0
                    colBackground: Qt.alpha(FileManagerStyle.colOnPrimaryContainer, 0.11)
                    colBackgroundHover: Qt.alpha(FileManagerStyle.colOnPrimaryContainer, 0.18)
                    onClicked: root.store.navigate(modelData.path, root.paneIndex)

                    contentItem: Item {
                        anchors.fill: parent
                        Row {
                            id: qNavRow
                            anchors.centerIn: parent
                            spacing: 7
                            MaterialSymbol { anchors.verticalCenter: parent.verticalCenter; text: qNav.modelData.icon; iconSize: 19; fill: 1; color: FileManagerStyle.colOnPrimaryContainer }
                            StyledText { anchors.verticalCenter: parent.verticalCenter; text: qNav.modelData.label; font.pixelSize: 13; font.weight: Font.DemiBold; color: FileManagerStyle.colOnPrimaryContainer }
                        }
                    }
                }
            }

            // Customize home button
            RippleButton {
                implicitWidth: 46
                implicitHeight: 46
                buttonRadius: 16
                padding: 0
                colBackground: FileManagerStyle.colOnPrimaryContainer
                colBackgroundHover: Qt.alpha(FileManagerStyle.colOnPrimaryContainer, 0.90)
                onClicked: root.store.setEditHome(!root.store.editHome)

                contentItem: MaterialSymbol {
                    anchors.centerIn: parent
                    text: "dashboard_customize"
                    iconSize: 22
                    color: FileManagerStyle.colPrimaryContainer
                }

                StyledToolTip { text: Translation.tr("Customize home") }
            }
        }
    }
}
