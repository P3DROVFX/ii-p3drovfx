pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Layouts
import Quickshell
import qs.services
import qs.music

// 20 Preferências — Fontes: startup source selector, local folders & scan settings,
// Jellyfin and OpenSubsonic servers, streaming quality & playback reporting, online account summary.
MusicPage {
    id: root
    model: []

    readonly property string homeDir: Quickshell.env("HOME") || ""
    property string reconnectingId: ""
    property string removingFolderPath: ""
    property bool busySettings: false

    readonly property var startupOptions: {
        const opts = [
            { id: "last", symbol: "history", label: Translation.tr("Last used source"), isDefault: true },
            { id: "online", symbol: "public", label: Translation.tr("Online"), isDefault: false },
            { id: "local", symbol: "hard_drive", label: Translation.tr("Local"), isDefault: false }
        ];
        const srvs = MusicSources.servers || [];
        for (const s of srvs) {
            if (!s || !s.id) continue;
            opts.push({
                id: String(s.id),
                symbol: "dns",
                label: Translation.tr("Server %1").arg(String(s.name || s.url || s.id)),
                isDefault: false
            });
        }
        return opts;
    }

    readonly property var qualityItems: [
        { id: "original", label: Translation.tr("Original") },
        { id: "320", label: "320 kbps" },
        { id: "128", label: "128 kbps" }
    ]

    function shortenPath(raw: string): string {
        const p = String(raw || "");
        if (root.homeDir && p === root.homeDir)
            return "~";
        if (root.homeDir && p.startsWith(root.homeDir + "/"))
            return "~" + p.slice(root.homeDir.length);
        return p;
    }

    function formatCount(n: int): string {
        const count = Math.max(0, Math.round(Number(n || 0)));
        const num = count.toLocaleString(Qt.locale(), "f", 0);
        return count === 1
            ? Translation.tr("1 song")
            : Translation.tr("%1 songs").arg(num);
    }

    function friendlyError(raw: string): string {
        const code = String(raw || "").trim();
        switch (code) {
        case "network_error":
        case "connection_error":
        case "connection_refused":
        case "offline":
            return Translation.tr("Could not connect. Check the network and try again.");
        case "timeout":
            return Translation.tr("The connection took too long to answer.");
        case "invalid_url":
            return Translation.tr("Invalid address. Use http:// or https:// with the port.");
        case "unauthorized":
        case "auth_failed":
        case "invalid_credentials":
            return Translation.tr("Invalid username or password.");
        case "not_found":
            return Translation.tr("Item not found.");
        case "invalid_request":
            return Translation.tr("Invalid request. Check the details and try again.");
        case "server_error":
            return Translation.tr("The server returned an error. Try again.");
        default:
            return Translation.tr("Could not update the sources. Try again.");
        }
    }

    function saveSetting(key: string, value): void {
        const next = Object.assign({}, MusicSources.settings || ({}));
        next[key] = value;
        root.busySettings = true;
        MusicSources.mutate({ op: "sourceSettings", settings: next }, res => {
            root.busySettings = false;
            if (!res.ok) {
                MusicStore.toast(Translation.tr("Could not save source setting"), "error", "error", "", null);
            }
        });
    }

    function removeFolder(path: string): void {
        if (!path) return;
        root.removingFolderPath = path;
        MusicSources.mutate({ op: "sourceRemoveFolder", path: path }, res => {
            root.removingFolderPath = "";
            if (!res.ok) {
                MusicStore.toast(Translation.tr("Could not remove folder"), "error", "error", "", null);
                return;
            }
            MusicStore.toast(Translation.tr("Folder removed"), "check", "info", "", null);
        });
    }

    function scanNow(): void {
        MusicSources.mutate({ op: "sourceScan" }, res => {
            if (!res.ok) {
                MusicStore.toast(Translation.tr("Could not start scan"), "error", "error", "", null);
                return;
            }
            MusicStore.toast(Translation.tr("Library scan started"), "refresh", "info", "", null);
        });
    }

    function reconnectServer(serverId: string): void {
        if (!serverId) return;
        if (root.reconnectingId === serverId || (MusicSources.reconnecting && MusicSources.reconnectingServerId === serverId)) return;
        root.reconnectingId = serverId;
        MusicSources.reconnect(serverId, res => {
            if (root.reconnectingId === serverId)
                root.reconnectingId = "";
            if (res?.cancelled || res?.error === "cancelled")
                return;
            if (!res?.ok) {
                const msg = MusicSources.formatError(res?.error) || Translation.tr("Could not reconnect to server");
                MusicStore.toast(msg, "cloud_off", "error", "", null);
                // Trying again cannot fix a refused sign-in: open it, with the server filled in.
                if (MusicSources.isAuthErrorCode(res?.error))
                    MusicSources.addServer(serverId);
                return;
            }
            const srv = MusicSources.serverById(serverId);
            if (!srv) {
                MusicStore.toast(Translation.tr("The requested server or resource was not found."), "cloud_off", "error", "", null);
            } else if (res.stillOffline || res?.data?.offline === true || srv.offline) {
                const reason = String(res.offlineReason || res?.data?.offlineReason || (MusicSources.current === serverId ? MusicSources.offlineReason : "") || "").trim();
                const msg = MusicSources.formatError(reason) || Translation.tr("Server is still offline");
                MusicStore.toast(msg, "cloud_off", "error", "", null);
            } else if (res.refreshPending) {
                MusicStore.toast(Translation.tr("Reconnected, but the library refresh is pending"), "sync_problem", "info", "", null);
            } else if (res.partial || res?.data?.partial === true) {
                MusicStore.toast(Translation.tr("Reconnected, but the library is only partially loaded"), "sync_problem", "info", "", null);
            } else {
                MusicStore.toast(Translation.tr("Server reconnected"), "check", "info", "", null);
            }
        });
    }

    function confirmRemoveServer(server): void {
        if (!server || !server.id) return;
        const label = String(server.name || server.url || server.id);
        MusicStore.confirm({
            icon: "delete",
            danger: true,
            title: Translation.tr("Remove server?"),
            body: Translation.tr("Disconnects %1 from ii Music. Your files on the server are not changed.").arg(label),
            actionIcon: "delete",
            action: Translation.tr("Remove"),
            run: () => {
                MusicSources.mutate({ op: "sourceRemoveServer", serverId: server.id }, res => {
                    if (!res.ok) {
                        MusicStore.toast(Translation.tr("Could not remove server"), "error", "error", "", null);
                        return;
                    }
                    MusicStore.toast(Translation.tr("Server removed"), "check", "info", "", null);
                });
            }
        });
    }

    function openServerMenu(server, anchorItem): void {
        if (!server || !server.id) return;
        const isCurrent = MusicSources.current === server.id;
        const groups = [
            [
                {
                    icon: isCurrent ? "check" : "open_in_new",
                    label: isCurrent ? Translation.tr("Current source") : Translation.tr("Switch to server"),
                    run: () => { if (!isCurrent) MusicSources.select(server.id); }
                },
                {
                    icon: "edit",
                    label: Translation.tr("Edit server"),
                    run: () => MusicSources.addServer(server.id)
                },
                {
                    icon: "refresh",
                    label: Translation.tr("Reconnect"),
                    run: () => root.reconnectServer(server.id)
                }
            ],
            [
                {
                    icon: "delete",
                    label: Translation.tr("Remove server"),
                    danger: true,
                    run: () => root.confirmRemoveServer(server)
                }
            ]
        ];
        MusicStore.openActions(groups, anchorItem);
    }

    Component.onCompleted: MusicSources.refresh(null, { skipCatalog: true })

    header: Column {
        width: root.width

        Component {
            id: startupOptionsComponent
            ColumnLayout {
                spacing: MusicStyle.gapTiny

                MusicText {
                    Layout.fillWidth: true
                    Layout.bottomMargin: MusicStyle.gapTiny
                    text: Translation.tr("On app start")
                    color: MusicStyle.colSubtext
                    font.pixelSize: MusicStyle.textCaptionSize
                    font.weight: MusicStyle.textCaptionWeight
                    font.letterSpacing: MusicStyle.textCaptionTracking
                    font.capitalization: Font.AllUppercase
                }

                Repeater {
                    model: root.startupOptions
                    delegate: Rectangle {
                        id: optRow
                        required property var modelData
                        required property int index
                        readonly property bool selected: (MusicSources.startup || "last") === modelData.id
                        readonly property bool isFirst: index === 0
                        readonly property bool isLast: index === root.startupOptions.length - 1

                        Layout.fillWidth: true
                        implicitHeight: 46
                        topLeftRadius: isFirst ? MusicStyle.radiusRow : MusicStyle.radiusTiny
                        topRightRadius: topLeftRadius
                        bottomLeftRadius: isLast ? MusicStyle.radiusRow : MusicStyle.radiusTiny
                        bottomRightRadius: bottomLeftRadius
                        readonly property bool focused: optRow.activeFocus && MusicStore.keyboardNav
                        color: selected
                            ? MusicStyle.colSecondaryContainer
                            : optMouse.pressed ? MusicStyle.colLayer2Active
                            : (optMouse.containsMouse || optRow.focused ? MusicStyle.colLayer2Hover : MusicStyle.colLayer2)
                        Behavior on color {
                            enabled: MusicStyle.animate
                            ColorAnimation { duration: MusicStyle.motionFast.duration }
                        }
                        activeFocusOnTab: true
                        Keys.onReturnPressed: MusicSources.startup = optRow.modelData.id
                        Keys.onSpacePressed: MusicSources.startup = optRow.modelData.id

                        Accessible.role: Accessible.RadioButton
                        Accessible.name: optRow.modelData.label
                        Accessible.checked: optRow.selected

                        MusicFocusRing {
                            active: optRow.focused
                            radiusValue: optRow.topLeftRadius
                        }

                        RowLayout {
                            anchors.fill: parent
                            anchors.leftMargin: MusicStyle.gap
                            anchors.rightMargin: MusicStyle.gap
                            spacing: MusicStyle.gapSmall

                            Rectangle {
                                Layout.preferredWidth: 18
                                Layout.preferredHeight: 18
                                radius: 9
                                color: "transparent"
                                border.width: 2
                                border.color: optRow.selected ? MusicStyle.colOnSecondaryContainer : MusicStyle.colOutline

                                Rectangle {
                                    anchors.centerIn: parent
                                    visible: optRow.selected
                                    width: 8
                                    height: 8
                                    radius: 4
                                    color: MusicStyle.colOnSecondaryContainer
                                }
                            }

                            MusicIcon {
                                symbol: optRow.modelData.symbol
                                size: MusicStyle.iconSmall
                                color: optRow.selected ? MusicStyle.colOnSecondaryContainer : MusicStyle.colSubtext
                            }

                            MusicText {
                                Layout.fillWidth: true
                                text: optRow.modelData.label
                                elide: Text.ElideRight
                                color: optRow.selected ? MusicStyle.colOnSecondaryContainer : MusicStyle.colOnSurface
                                font.pixelSize: MusicStyle.textLabelSize
                                font.weight: optRow.selected ? Font.DemiBold : Font.Medium
                            }

                            MusicText {
                                visible: !!optRow.modelData.isDefault
                                text: Translation.tr("Default")
                                color: optRow.selected ? MusicStyle.colOnSecondaryContainer : MusicStyle.colSubtext
                                font.pixelSize: MusicStyle.textSmallSize
                                font.weight: Font.Medium
                                opacity: optRow.selected ? 0.85 : 1
                            }
                        }

                        MouseArea {
                            id: optMouse
                            anchors.fill: parent
                            hoverEnabled: true
                            cursorShape: Qt.PointingHandCursor
                            onClicked: MusicSources.startup = optRow.modelData.id
                        }
                    }
                }
            }
        }

        MusicHero {
            id: hero
            width: parent.width
            spec: MusicStyle.heroSpec.preferences
            caption: Translation.tr("App settings · Sources")
            title: Translation.tr("Sources")
            meta: Translation.tr("Where your music comes from. The interface is the same in all three: Home, Library, search and player just switch content.")
            side: startupOptionsComponent
        }

        Loader {
            width: parent.width
            visible: hero.narrow
            active: hero.narrow
            sourceComponent: startupOptionsComponent
        }

        Item {
            width: 1
            height: MusicStyle.gapLarge
            visible: hero.narrow
        }

        MusicStatusRow {
            width: parent.width
            visible: MusicSources.error.length > 0
            symbol: "sync_problem"
            text: MusicSources.formatError(MusicSources.lastErrorCode) || MusicSources.error
            actionLabel: Translation.tr("Try again")
            onRetry: MusicSources.refresh()
        }

        GridLayout {
            width: parent.width
            columns: root.width < MusicStyle.narrowBreakpoint ? 1 : 2
            columnSpacing: MusicStyle.gap
            rowSpacing: MusicStyle.gap

            // Left column: Local folders
            ColumnLayout {
                Layout.fillWidth: true
                Layout.preferredWidth: 5
                Layout.alignment: Qt.AlignTop
                spacing: MusicStyle.gap

                MusicPane {
                    Layout.fillWidth: true
                    title: Translation.tr("Local folders")
                    description: Translation.tr("Read only from this computer. Nothing is uploaded.")

                    ColumnLayout {
                        Layout.fillWidth: true
                        spacing: MusicStyle.rowGap

                        Rectangle {
                            Layout.fillWidth: true
                            visible: (MusicSources.folders || []).length === 0
                            implicitHeight: emptyFolderText.implicitHeight + MusicStyle.gap * 2
                            radius: MusicStyle.trackGroupRadius
                            color: MusicStyle.colLayer2

                            MusicText {
                                id: emptyFolderText
                                anchors.fill: parent
                                anchors.margins: MusicStyle.gap
                                text: Translation.tr("No folders added yet. Choose a folder with your music files.")
                                wrapMode: Text.Wrap
                                color: MusicStyle.colSubtext
                                font.pixelSize: MusicStyle.textSmallSize
                            }
                        }

                        Repeater {
                            model: MusicSources.folders || []
                            delegate: Rectangle {
                                id: folderRow
                                required property var modelData
                                required property int index
                                readonly property bool offline: Boolean(modelData?.offline)
                                readonly property bool isFirst: index === 0
                                readonly property bool isLast: index === (MusicSources.folders || []).length - 1
                                readonly property string folderPath: String(modelData?.path || "")

                                Layout.fillWidth: true
                                implicitHeight: Math.max(MusicStyle.formRowMinHeight - 8, folderRowLayout.implicitHeight + MusicStyle.gap * 2)
                                topLeftRadius: isFirst ? MusicStyle.trackGroupRadius : MusicStyle.trackInnerRadius
                                topRightRadius: topLeftRadius
                                bottomLeftRadius: isLast ? MusicStyle.trackGroupRadius : MusicStyle.trackInnerRadius
                                bottomRightRadius: bottomLeftRadius
                                color: MusicStyle.colLayer2

                                RowLayout {
                                    id: folderRowLayout
                                    anchors.fill: parent
                                    anchors.leftMargin: MusicStyle.formRowPad
                                    anchors.rightMargin: MusicStyle.gapSmall
                                    spacing: MusicStyle.gap

                                    MusicIcon {
                                        symbol: folderRow.offline ? "usb" : "folder"
                                        size: MusicStyle.iconMedium
                                        color: folderRow.offline ? MusicStyle.colSubtext : MusicStyle.colOnSurface
                                    }

                                    ColumnLayout {
                                        Layout.fillWidth: true
                                        spacing: 2

                                        MusicText {
                                            Layout.fillWidth: true
                                            text: root.shortenPath(folderRow.folderPath)
                                            elide: Text.ElideMiddle
                                            color: MusicStyle.colOnSurface
                                            font.pixelSize: MusicStyle.textLabelSize
                                            font.weight: MusicStyle.textLabelWeight
                                        }

                                        Flow {
                                            Layout.fillWidth: true
                                            spacing: MusicStyle.gapSmall

                                            MusicText {
                                                text: root.formatCount(folderRow.modelData?.count || 0)
                                                color: MusicStyle.colSubtext
                                                font.pixelSize: MusicStyle.textSmallSize
                                                font.features: MusicStyle.tabular
                                                height: MusicStyle.badgeHeight
                                                verticalAlignment: Text.AlignVCenter
                                            }

                                            MusicBadge {
                                                visible: folderRow.offline
                                                variant: "error"
                                                text: Translation.tr("Drive disconnected")
                                            }
                                        }
                                    }

                                    MusicIconButton {
                                        symbol: "delete"
                                        kind: "text"
                                        size: MusicStyle.iconButtonSmall
                                        label: Translation.tr("Remove folder")
                                        enabled: root.removingFolderPath !== folderRow.folderPath
                                        onClicked: root.removeFolder(folderRow.folderPath)
                                    }
                                }
                            }
                        }
                    }

                    RowLayout {
                        Layout.fillWidth: true
                        Layout.topMargin: MusicStyle.gapSmall
                        Layout.bottomMargin: MusicStyle.gapSmall
                        spacing: MusicStyle.gapSmall

                        MusicDashedButton {
                            Layout.fillWidth: true
                            Layout.preferredWidth: 1
                            stretch: true
                            symbol: "create_new_folder"
                            label: Translation.tr("Add folder")
                            onClicked: MusicSources.addFolder()
                        }

                        MusicButton {
                            Layout.fillWidth: true
                            Layout.preferredWidth: 1
                            stretch: true
                            kind: "tonal"
                            symbol: "refresh"
                            busy: MusicSources.scanning
                            label: MusicSources.scanning ? Translation.tr("Scanning…") : Translation.tr("Scan now")
                            onClicked: root.scanNow()
                        }
                    }

                    ColumnLayout {
                        Layout.fillWidth: true
                        spacing: MusicStyle.rowGap

                        MusicSwitchRow {
                            Layout.fillWidth: true
                            first: true
                            last: false
                            symbol: "visibility"
                            title: Translation.tr("Watch folders for changes")
                            description: Translation.tr("New, removed or renamed files appear without scanning again.")
                            checked: Boolean(MusicSources.settings?.watch ?? true)
                            enabledSwitch: !root.busySettings
                            onToggled: value => root.saveSetting("watch", value)
                        }

                        MusicSwitchRow {
                            Layout.fillWidth: true
                            first: false
                            last: false
                            symbol: "lyrics"
                            title: Translation.tr("Read lyrics from files")
                            description: Translation.tr("Uses the .lrc next to the track or lyrics embedded in tags.")
                            checked: Boolean(MusicSources.settings?.lyrics ?? true)
                            enabledSwitch: !root.busySettings
                            onToggled: value => root.saveSetting("lyrics", value)
                        }

                        MusicSwitchRow {
                            Layout.fillWidth: true
                            first: false
                            last: false
                            symbol: "image"
                            title: Translation.tr("Use folder image as cover")
                            description: Translation.tr("cover.jpg or folder.jpg when the file has no cover.")
                            checked: Boolean(MusicSources.settings?.covers ?? true)
                            enabledSwitch: !root.busySettings
                            onToggled: value => root.saveSetting("covers", value)
                        }

                        MusicSwitchRow {
                            Layout.fillWidth: true
                            first: false
                            last: true
                            symbol: "timer"
                            title: Translation.tr("Ignore files shorter than 30 s")
                            description: Translation.tr("Jingles and test clips stay out of the library.")
                            checked: Boolean(MusicSources.settings?.skipShort ?? true)
                            enabledSwitch: !root.busySettings
                            onToggled: value => root.saveSetting("skipShort", value)
                        }
                    }
                }
            }

            // Right column: Servers + Online account
            ColumnLayout {
                Layout.fillWidth: true
                Layout.preferredWidth: 4
                Layout.alignment: Qt.AlignTop
                spacing: MusicStyle.gap

                MusicPane {
                    Layout.fillWidth: true
                    title: Translation.tr("Servers")
                    description: Translation.tr("Each server has its own Library, Likes and History.")

                    ColumnLayout {
                        Layout.fillWidth: true
                        spacing: MusicStyle.rowGap

                        Repeater {
                            model: MusicSources.servers || []
                            delegate: Rectangle {
                                id: srvRow
                                required property var modelData
                                required property int index
                                readonly property bool offline: Boolean(modelData?.offline)
                                readonly property bool isActive: MusicSources.current === String(modelData?.id || "")
                                readonly property bool isFirst: index === 0
                                readonly property bool isLast: index === (MusicSources.servers || []).length - 1
                                readonly property string srvId: String(modelData?.id || "")
                                readonly property string srvName: String(modelData?.name || modelData?.url || srvId)
                                readonly property string srvUser: String(modelData?.username || "")

                                Layout.fillWidth: true
                                implicitHeight: Math.max(MusicStyle.formRowMinHeight, srvLayout.implicitHeight + MusicStyle.gap * 2)
                                topLeftRadius: isFirst ? MusicStyle.trackGroupRadius : MusicStyle.trackInnerRadius
                                topRightRadius: topLeftRadius
                                bottomLeftRadius: isLast ? MusicStyle.trackGroupRadius : MusicStyle.trackInnerRadius
                                bottomRightRadius: bottomLeftRadius
                                color: !srvRow.offline && srvRow.isActive
                                    ? MusicStyle.colSecondaryContainer
                                    : MusicStyle.colLayer2

                                RowLayout {
                                    id: srvLayout
                                    anchors.fill: parent
                                    anchors.leftMargin: MusicStyle.formRowPad
                                    anchors.rightMargin: MusicStyle.gapSmall
                                    spacing: MusicStyle.gap

                                    MusicShapeIcon {
                                        size: MusicStyle.formRowShape
                                        iconSize: MusicStyle.iconSmall
                                        shape: !srvRow.offline ? "Cookie9Sided" : "Circle"
                                        symbol: srvRow.offline ? "cloud_off" : "dns"
                                        backgroundColor: !srvRow.offline && srvRow.isActive
                                            ? MusicStyle.colOnSecondaryContainer
                                            : MusicStyle.colSurfaceHighest
                                        iconColor: !srvRow.offline && srvRow.isActive
                                            ? MusicStyle.colSecondaryContainer
                                            : MusicStyle.colSubtext
                                    }

                                    ColumnLayout {
                                        Layout.fillWidth: true
                                        spacing: 2

                                        MusicText {
                                            Layout.fillWidth: true
                                            text: srvRow.srvName
                                            elide: Text.ElideRight
                                            color: !srvRow.offline && srvRow.isActive
                                                ? MusicStyle.colOnSecondaryContainer
                                                : MusicStyle.colOnSurface
                                            font.pixelSize: MusicStyle.textLabelSize
                                            font.weight: MusicStyle.textLabelWeight
                                        }

                                        MusicText {
                                            Layout.fillWidth: true
                                            text: {
                                                const parts = [MusicSources.serverTypeName(srvRow.modelData)];
                                                if (srvRow.srvUser) parts.push(srvRow.srvUser);
                                                parts.push(srvRow.offline ? Translation.tr("offline") : Translation.tr("connected"));
                                                return parts.join(" · ");
                                            }
                                            wrapMode: Text.Wrap
                                            color: !srvRow.offline && srvRow.isActive
                                                ? MusicStyle.colOnSecondaryContainer
                                                : MusicStyle.colSubtext
                                            opacity: !srvRow.offline && srvRow.isActive ? 0.85 : 1
                                            font.pixelSize: MusicStyle.textSmallSize
                                        }
                                    }

                                    MusicButton {
                                        visible: !srvRow.offline
                                        kind: "tonal"
                                        size: MusicStyle.iconButtonSmall
                                        symbol: "edit"
                                        label: Translation.tr("Edit")
                                        onClicked: MusicSources.addServer(srvRow.srvId)
                                    }

                                    MusicButton {
                                        visible: srvRow.offline
                                        kind: "tonal"
                                        size: MusicStyle.iconButtonSmall
                                        symbol: "refresh"
                                        busy: root.reconnectingId === srvRow.srvId || (MusicSources.reconnecting && MusicSources.reconnectingServerId === srvRow.srvId)
                                        label: (root.reconnectingId === srvRow.srvId || (MusicSources.reconnecting && MusicSources.reconnectingServerId === srvRow.srvId))
                                            ? Translation.tr("Reconnecting…")
                                            : Translation.tr("Reconnect")
                                        onClicked: root.reconnectServer(srvRow.srvId)
                                    }

                                    MusicIconButton {
                                        id: srvMoreBtn
                                        symbol: "more_vert"
                                        kind: "text"
                                        size: MusicStyle.iconButtonSmall
                                        label: Translation.tr("Server options")
                                        onClicked: root.openServerMenu(srvRow.modelData, srvMoreBtn)
                                    }
                                }
                            }
                        }
                    }

                    MusicDashedButton {
                        Layout.fillWidth: true
                        Layout.topMargin: MusicStyle.gapSmall
                        stretch: true
                        symbol: "add"
                        label: Translation.tr("Add server")
                        onClicked: MusicSources.addServer("")
                    }

                    ColumnLayout {
                        Layout.fillWidth: true
                        Layout.topMargin: MusicStyle.gap
                        spacing: MusicStyle.gapSmall

                        MusicText {
                            Layout.fillWidth: true
                            text: Translation.tr("Streaming quality")
                            color: MusicStyle.colSubtext
                            font.pixelSize: MusicStyle.textCaptionSize
                            font.weight: MusicStyle.textCaptionWeight
                            font.letterSpacing: MusicStyle.textCaptionTracking
                            font.capitalization: Font.AllUppercase
                        }

                        MusicSegmented {
                            id: qualitySegmented
                            items: root.qualityItems
                            selectedId: String(MusicSources.settings?.quality || "original")
                            onSelected: id => root.saveSetting("quality", id)
                        }

                        MusicText {
                            Layout.fillWidth: true
                            text: Translation.tr("Other than original, the server transcodes before streaming.")
                            wrapMode: Text.Wrap
                            color: MusicStyle.colSubtext
                            font.pixelSize: MusicStyle.textSmallSize
                        }
                    }

                    MusicSwitchRow {
                        Layout.fillWidth: true
                        Layout.topMargin: MusicStyle.gapSmall
                        symbol: "sync"
                        title: Translation.tr("Report what plays to the server")
                        description: Translation.tr("Updates play counts, history and Continue listening across other apps connected to the server.")
                        checked: Boolean(MusicSources.settings?.report)
                        enabledSwitch: !root.busySettings
                        onToggled: value => root.saveSetting("report", value)
                    }
                }

                MusicPane {
                    Layout.fillWidth: true
                    title: Translation.tr("Online")
                    description: Translation.tr("Streaming service account")

                    MusicFormRow {
                        Layout.fillWidth: true
                        symbol: "account_circle"
                        title: MusicStore.signedIn
                            ? (MusicStore.profile?.accountName || Translation.tr("Connected"))
                            : Translation.tr("Guest")
                        description: {
                            if (!MusicStore.signedIn)
                                return Translation.tr("Sign in to use the online service");
                            const handle = String(MusicStore.profile?.channelHandle || "").trim();
                            return handle
                                ? Translation.tr("%1 · connected").arg(handle)
                                : Translation.tr("Connected");
                        }
                        MusicButton {
                            kind: "tonal"
                            size: MusicStyle.iconButtonMedium
                            symbol: "arrow_forward"
                            label: MusicStore.signedIn ? Translation.tr("View account") : Translation.tr("Sign in")
                            onClicked: {
                                if (!MusicSources.online)
                                    MusicSources.select("online", true);
                                if (MusicStore.signedIn)
                                    MusicNav.go("account");
                                else
                                    MusicStore.signIn();
                            }
                        }
                    }
                }
            }
        }

        Item { width: 1; height: MusicStyle.gapLarge }
    }
}
