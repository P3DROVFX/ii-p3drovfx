pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Controls
import QtQuick.Layouts
import qs.services
import qs.modules.common
import qs.modules.common.widgets
import ".."

/**
 * Push-layout M3E Right Side Sheet for connecting to Samba (smb://) & SFTP (sftp://).
 *
 * Uses M3ESideSheetSlot (identical open/close animation & lazy Loader to DetailsPanel),
 * M3EChip (dashed unselected outline), and IBeamCursor on all text inputs.
 */
M3ESideSheetSlot {
    id: root

    required property var store

    open: !!(root.store?.connectServerOpen)
    sheetWidth: 352
    layoutGap: 12

    Loader {
        id: sheetLoader
        anchors.fill: parent
        active: root.shouldMount
        sourceComponent: sheetContent
    }

    Component {
        id: sheetContent

        Rectangle {
            id: panel
            property string protocol: "smb" // "smb" | "sftp"
            property bool anonymous: false
            property bool rememberServer: true
            property bool connecting: false
            property string errorText: ""

            radius: 28
            color: FileManagerStyle.colSurfaceLow
            clip: true

            function normalizedUri(): string {
                let raw = uriField.text.trim();
                if (!raw)
                    return "";
                if (!raw.startsWith("smb://") && !raw.startsWith("sftp://")) {
                    raw = (panel.protocol === "sftp" ? "sftp://" : "smb://") + raw;
                }
                return raw;
            }

            function connectNow(overrideUri, overrideUser, overrideDomain): void {
                const uri = overrideUri ? String(overrideUri).trim() : panel.normalizedUri();
                if (!uri) {
                    panel.errorText = Translation.tr("Enter a server address.");
                    return;
                }
                if (!uri.startsWith("smb://") && !uri.startsWith("sftp://")) {
                    panel.errorText = Translation.tr("Only smb:// and sftp:// addresses are supported.");
                    return;
                }
                const proto = uri.startsWith("sftp://") ? "sftp" : "smb";
                const user = overrideUser !== undefined ? String(overrideUser) : userField.text.trim();
                const dom = overrideDomain !== undefined ? String(overrideDomain) : domainField.text.trim();
                const pass = overrideUri ? "" : passField.text;
                const anon = proto === "smb" && !overrideUri && panel.anonymous;

                panel.errorText = "";
                panel.connecting = true;
                FileManagerService.mountNetwork(uri, user, dom, pass, anon, res => {
                    panel.connecting = false;
                    if (res && res.ok) {
                        if (panel.rememberServer) {
                            const cleanLabel = uri.replace(/^smb:\/\//, "").replace(/^sftp:\/\//, "");
                            root.store.addSavedServer(uri, cleanLabel, proto, user, dom);
                        }
                        root.store.connectServerOpen = false;
                        if (res.mount && res.mount.length > 0) {
                            root.store.navigate(res.mount);
                        }
                        root.store.showToast(Translation.tr("Connected to %1").arg(uri), proto === "sftp" ? "terminal" : "lan", "", null);
                    } else {
                        panel.errorText = String(res?.error ?? Translation.tr("Connection failed"));
                    }
                });
            }

            ColumnLayout {
                anchors.fill: parent
                anchors.margins: 18
                spacing: 14

                // Header (matches DetailsPanel top bar)
                RowLayout {
                    Layout.fillWidth: true
                    spacing: 10

                    Rectangle {
                        implicitWidth: 32
                        implicitHeight: 32
                        radius: 16
                        color: FileManagerStyle.colPrimaryContainer

                        MaterialSymbol {
                            anchors.centerIn: parent
                            text: "dns"
                            iconSize: 17
                            color: FileManagerStyle.colOnPrimaryContainer
                        }
                    }

                    ColumnLayout {
                        Layout.fillWidth: true
                        spacing: 0
                        StyledText {
                            text: Translation.tr("Network")
                            font.pixelSize: 11
                            font.weight: Font.Bold
                            color: FileManagerStyle.colPrimary
                        }
                        StyledText {
                            Layout.fillWidth: true
                            text: Translation.tr("Connect to server")
                            elide: Text.ElideRight
                            font.pixelSize: 16
                            font.weight: Font.Bold
                            font.variableAxes: FileManagerStyle.axesRound
                            color: FileManagerStyle.colOnSurface
                        }
                    }

                    RippleButton {
                        implicitWidth: 32
                        implicitHeight: 32
                        buttonRadius: 16
                        colBackground: FileManagerStyle.colSurfaceContainer
                        colBackgroundHover: FileManagerStyle.colSurfaceHigh
                        onClicked: root.store.connectServerOpen = false
                        contentItem: Item {
                            MaterialSymbol {
                                anchors.centerIn: parent
                                text: "close"
                                iconSize: 17
                                color: FileManagerStyle.colOnSurfaceVariant
                            }
                        }
                    }
                }

                // Protocol chips (M3EChip with dashed unselected outline)
                Flow {
                    Layout.fillWidth: true
                    spacing: 8

                    M3EChip {
                        label: "Samba (SMB)"
                        symbol: "lan"
                        selected: panel.protocol === "smb"
                        onClicked: {
                            panel.protocol = "smb";
                            panel.errorText = "";
                        }
                    }

                    M3EChip {
                        label: "SFTP (SSH)"
                        symbol: "terminal"
                        selected: panel.protocol === "sftp"
                        onClicked: {
                            panel.protocol = "sftp";
                            panel.errorText = "";
                        }
                    }
                }

                // Server URI field
                ColumnLayout {
                    Layout.fillWidth: true
                    spacing: 6

                    StyledText {
                        text: Translation.tr("Server address")
                        font.pixelSize: 12
                        font.weight: Font.Bold
                        color: FileManagerStyle.colSubtext
                    }

                    Rectangle {
                        Layout.fillWidth: true
                        implicitHeight: 42
                        radius: 14
                        color: FileManagerStyle.colSurfaceContainer

                        HoverHandler {
                            cursorShape: Qt.IBeamCursor
                        }

                        TextInput {
                            id: uriField
                            anchors.fill: parent
                            anchors.leftMargin: 14
                            anchors.rightMargin: 14
                            verticalAlignment: TextInput.AlignVCenter
                            font.pixelSize: 13
                            font.family: Appearance.font.family.monospace
                            color: FileManagerStyle.colOnSurface
                            selectionColor: FileManagerStyle.colPrimaryContainer
                            selectedTextColor: FileManagerStyle.colOnPrimaryContainer
                            clip: true
                            onAccepted: panel.connectNow()

                            StyledText {
                                anchors.fill: parent
                                verticalAlignment: Text.AlignVCenter
                                visible: uriField.text.length === 0
                                text: panel.protocol === "smb" ? "smb://192.168.1.10/share" : "sftp://user@host:22/path"
                                font.pixelSize: 13
                                font.family: Appearance.font.family.monospace
                                color: FileManagerStyle.colSubtext
                                opacity: 0.7
                            }
                        }
                    }
                }

                // Credentials
                ColumnLayout {
                    Layout.fillWidth: true
                    spacing: 8
                    visible: !(panel.protocol === "smb" && panel.anonymous)

                    RowLayout {
                        Layout.fillWidth: true
                        spacing: 8

                        Rectangle {
                            Layout.fillWidth: true
                            implicitHeight: 40
                            radius: 14
                            color: FileManagerStyle.colSurfaceContainer

                            HoverHandler {
                                cursorShape: Qt.IBeamCursor
                            }

                            TextInput {
                                id: userField
                                anchors.fill: parent
                                anchors.leftMargin: 14
                                anchors.rightMargin: 14
                                verticalAlignment: TextInput.AlignVCenter
                                font.pixelSize: 13
                                color: FileManagerStyle.colOnSurface
                                selectionColor: FileManagerStyle.colPrimaryContainer
                                selectedTextColor: FileManagerStyle.colOnPrimaryContainer
                                clip: true
                                onAccepted: panel.connectNow()

                                StyledText {
                                    anchors.fill: parent
                                    verticalAlignment: Text.AlignVCenter
                                    visible: userField.text.length === 0
                                    text: Translation.tr("Username (optional)")
                                    font.pixelSize: 12
                                    color: FileManagerStyle.colSubtext
                                    opacity: 0.7
                                }
                            }
                        }

                        Rectangle {
                            visible: panel.protocol === "smb"
                            Layout.preferredWidth: 104
                            implicitHeight: 40
                            radius: 14
                            color: FileManagerStyle.colSurfaceContainer

                            HoverHandler {
                                cursorShape: Qt.IBeamCursor
                            }

                            TextInput {
                                id: domainField
                                anchors.fill: parent
                                anchors.leftMargin: 12
                                anchors.rightMargin: 12
                                verticalAlignment: TextInput.AlignVCenter
                                font.pixelSize: 13
                                color: FileManagerStyle.colOnSurface
                                selectionColor: FileManagerStyle.colPrimaryContainer
                                selectedTextColor: FileManagerStyle.colOnPrimaryContainer
                                clip: true
                                onAccepted: panel.connectNow()

                                StyledText {
                                    anchors.fill: parent
                                    verticalAlignment: Text.AlignVCenter
                                    visible: domainField.text.length === 0
                                    text: Translation.tr("Domain")
                                    font.pixelSize: 12
                                    color: FileManagerStyle.colSubtext
                                    opacity: 0.7
                                }
                            }
                        }
                    }

                    Rectangle {
                        Layout.fillWidth: true
                        implicitHeight: 40
                        radius: 14
                        color: FileManagerStyle.colSurfaceContainer

                        HoverHandler {
                            cursorShape: Qt.IBeamCursor
                        }

                        TextInput {
                            id: passField
                            anchors.fill: parent
                            anchors.leftMargin: 14
                            anchors.rightMargin: 14
                            verticalAlignment: TextInput.AlignVCenter
                            echoMode: TextInput.Password
                            font.pixelSize: 13
                            color: FileManagerStyle.colOnSurface
                            selectionColor: FileManagerStyle.colPrimaryContainer
                            selectedTextColor: FileManagerStyle.colOnPrimaryContainer
                            clip: true
                            onAccepted: panel.connectNow()

                            StyledText {
                                anchors.fill: parent
                                verticalAlignment: Text.AlignVCenter
                                visible: passField.text.length === 0
                                text: Translation.tr("Password (optional)")
                                font.pixelSize: 12
                                color: FileManagerStyle.colSubtext
                                opacity: 0.7
                                elide: Text.ElideRight
                            }
                        }
                    }
                }

                // Option chips (M3EChip with dashed unselected outline)
                Flow {
                    Layout.fillWidth: true
                    spacing: 8

                    M3EChip {
                        visible: panel.protocol === "smb"
                        label: Translation.tr("Anonymous")
                        symbol: panel.anonymous ? "check" : "person_off"
                        selected: panel.anonymous
                        onClicked: panel.anonymous = !panel.anonymous
                    }

                    M3EChip {
                        label: Translation.tr("Remember")
                        symbol: panel.rememberServer ? "bookmark" : "bookmark_border"
                        selected: panel.rememberServer
                        onClicked: panel.rememberServer = !panel.rememberServer
                    }
                }

                // Error message
                Rectangle {
                    visible: panel.errorText.length > 0
                    Layout.fillWidth: true
                    implicitHeight: errLbl.implicitHeight + 18
                    radius: 14
                    color: FileManagerStyle.colErrorContainer

                    StyledText {
                        id: errLbl
                        anchors.fill: parent
                        anchors.margins: 9
                        text: panel.errorText
                        wrapMode: Text.WordWrap
                        font.pixelSize: 12
                        color: FileManagerStyle.colOnErrorContainer
                    }
                }

                // Connecting indicator
                M3EWavyProgressBar {
                    visible: panel.connecting
                    Layout.fillWidth: true
                    value: 0.65
                    running: panel.connecting
                    indicatorColor: FileManagerStyle.colPrimary
                    trackColor: FileManagerStyle.colSurfaceHighest
                }

                // Connect primary button
                RippleButton {
                    Layout.fillWidth: true
                    implicitHeight: 42
                    buttonRadius: 21
                    enabled: !panel.connecting
                    colBackground: FileManagerStyle.colPrimary
                    colBackgroundHover: FileManagerStyle.colPrimaryHover
                    onClicked: panel.connectNow()

                    contentItem: Item {
                        Row {
                            anchors.centerIn: parent
                            spacing: 8
                            MaterialSymbol {
                                anchors.verticalCenter: parent.verticalCenter
                                text: "link"
                                iconSize: 18
                                color: FileManagerStyle.colOnPrimary
                            }
                            StyledText {
                                anchors.verticalCenter: parent.verticalCenter
                                text: panel.connecting ? Translation.tr("Connecting…") : Translation.tr("Connect")
                                font.pixelSize: 14
                                font.weight: Font.Bold
                                font.variableAxes: FileManagerStyle.axesRound
                                color: FileManagerStyle.colOnPrimary
                            }
                        }
                    }
                }

                // Saved / Recent servers
                StyledText {
                    visible: (root.store?.savedServers ?? []).length > 0
                    Layout.topMargin: 4
                    text: Translation.tr("Saved servers")
                    font.pixelSize: 12
                    font.weight: Font.Bold
                    color: FileManagerStyle.colSubtext
                }

                ListView {
                    Layout.fillWidth: true
                    Layout.fillHeight: true
                    clip: true
                    spacing: 6
                    model: root.store?.savedServers ?? []

                    delegate: Rectangle {
                        required property var modelData
                        width: ListView.view.width
                        height: 50
                        radius: 16
                        color: FileManagerStyle.colSurfaceContainer

                        RowLayout {
                            anchors.fill: parent
                            anchors.leftMargin: 12
                            anchors.rightMargin: 8
                            spacing: 8

                            MaterialSymbol {
                                text: modelData.protocol === "sftp" ? "terminal" : "lan"
                                iconSize: 18
                                color: FileManagerStyle.colPrimary
                            }

                            ColumnLayout {
                                Layout.fillWidth: true
                                spacing: 1
                                StyledText {
                                    Layout.fillWidth: true
                                    text: String(modelData.label || modelData.uri)
                                    elide: Text.ElideRight
                                    font.pixelSize: 13
                                    font.weight: Font.DemiBold
                                    color: FileManagerStyle.colOnSurface
                                }
                                StyledText {
                                    Layout.fillWidth: true
                                    text: String(modelData.uri)
                                    elide: Text.ElideRight
                                    font.pixelSize: 11
                                    color: FileManagerStyle.colSubtext
                                }
                            }

                            RippleButton {
                                implicitWidth: 32
                                implicitHeight: 32
                                buttonRadius: 16
                                enabled: !panel.connecting
                                colBackground: FileManagerStyle.colPrimaryContainer
                                colBackgroundHover: FileManagerStyle.colPrimaryContainerHover
                                onClicked: panel.connectNow(modelData.uri, modelData.username || "", modelData.domain || "")
                                contentItem: Item {
                                    MaterialSymbol {
                                        anchors.centerIn: parent
                                        text: "arrow_forward"
                                        iconSize: 16
                                        color: FileManagerStyle.colOnPrimaryContainer
                                    }
                                }
                            }

                            RippleButton {
                                implicitWidth: 28
                                implicitHeight: 28
                                buttonRadius: 14
                                colBackground: "transparent"
                                colBackgroundHover: FileManagerStyle.colSurfaceHigh
                                onClicked: root.store.removeSavedServer(modelData.uri)
                                contentItem: Item {
                                    MaterialSymbol {
                                        anchors.centerIn: parent
                                        text: "delete_outline"
                                        iconSize: 15
                                        color: FileManagerStyle.colSubtext
                                    }
                                }
                            }
                        }
                    }
                }
            }
        }
    }
}
