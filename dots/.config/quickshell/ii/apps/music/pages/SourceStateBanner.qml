pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Layouts
import qs.services
import qs.music

// Status banners shared across Local and Server pages:
// - Server offline / auth / no-cache tonal M3E banner with real reconnect & feedback
// - Partial catalog banner with force refresh
// - Local scanning banner (progress indicator)
// - General source error banner
Column {
    id: root
    spacing: MusicStyle.gapSmall

    readonly property bool isOffline: MusicSources.isServer && MusicSources.currentOffline
    readonly property bool isPartial: MusicSources.isServer && !isOffline && MusicSources.partial
    readonly property bool isScanning: MusicSources.local && MusicSources.scanning
    readonly property string rawError: String(MusicSources.error || "").trim()
    readonly property bool hasCache: MusicSources.hasCatalogCache
    readonly property bool isReconnecting: MusicSources.reconnecting && MusicSources.reconnectingServerId === MusicSources.current
    readonly property bool isAuthError: MusicSources.currentAuthError
        || (!MusicSources.offlineReason && !MusicSources.lastErrorCode && rawError.length > 0 && /auth|unauthori|expired|session|login|token|401|403|cred/i.test(rawError))
    readonly property bool isNetworkError: !isAuthError && (MusicSources.currentNetworkError
        || (!MusicSources.offlineReason && !MusicSources.lastErrorCode && rawError.length > 0 && /network|offline|timeout|connect|unreachable|refused|dns|socket/i.test(rawError)))
    readonly property bool hasError: !MusicSources.online && !isOffline && rawError.length > 0
    readonly property bool active: isOffline || isPartial || isScanning || hasError
    readonly property string cachedAtText: formatCachedAt(MusicSources.cachedAt)
    readonly property bool offlineUseErrorTone: isOffline && (isAuthError || !hasCache)

    visible: active

    function formatCachedAt(epochSeconds): string {
        const sec = Number(epochSeconds || 0);
        if (!Number.isFinite(sec) || sec <= 0) return "";
        const d = new Date(sec * 1000);
        if (isNaN(d.getTime())) return "";
        return Qt.formatDateTime(d, Qt.locale(), Locale.ShortFormat);
    }

    function reconnectCurrent(): void {
        const sid = MusicSources.current;
        if (MusicSources.isServer && sid.startsWith("jf-")) {
            MusicSources.reconnect(sid, res => {
                if (res?.cancelled || res?.error === "cancelled" || sid !== MusicSources.current)
                    return;
                if (!res?.ok) {
                    const msg = MusicSources.formatError(res?.error) || Translation.tr("Could not reconnect to server");
                    MusicStore.toast(msg, "cloud_off", "error", "", null);
                    return;
                }
                if (res.stillOffline || res?.data?.offline === true) {
                    const reason = String(res.offlineReason || res?.data?.offlineReason || MusicSources.offlineReason || "").trim();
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
            return;
        }
        MusicSources.refresh(res => {
            if (res?.error === "cancelled" || sid !== MusicSources.current)
                return;
            if (!res?.ok) {
                const msg = MusicSources.formatError(res?.error) || Translation.tr("Could not refresh source");
                MusicStore.toast(msg, "error", "error", "", null);
            } else if (res?.data?.offline === true) {
                const reason = String(res?.data?.offlineReason || MusicSources.offlineReason || "").trim();
                const msg = MusicSources.formatError(reason) || Translation.tr("Server is still offline");
                MusicStore.toast(msg, "cloud_off", "error", "", null);
            } else if (res?.data?.partial === true) {
                MusicStore.toast(Translation.tr("Library partially loaded"), "sync_problem", "info", "", null);
            }
        }, { force: true });
    }

    function refreshCatalog(): void {
        const sid = MusicSources.current;
        MusicSources.loadCatalog(sid, res => {
            if (res?.error === "cancelled" || sid !== MusicSources.current)
                return;
            if (!res?.ok) {
                const msg = MusicSources.formatError(res?.error) || Translation.tr("Could not refresh library");
                MusicStore.toast(msg, "error", "error", "", null);
            } else if (res?.data?.offline === true) {
                const reason = String(res?.data?.offlineReason || MusicSources.offlineReason || "").trim();
                const msg = MusicSources.formatError(reason) || Translation.tr("Server is still offline");
                MusicStore.toast(msg, "cloud_off", "error", "", null);
            } else if (res?.data?.partial === true) {
                MusicStore.toast(Translation.tr("Library partially loaded"), "sync_problem", "info", "", null);
            } else {
                MusicStore.toast(Translation.tr("Library refreshed"), "check", "info", "", null);
            }
        }, { force: true });
    }

    // Offline / expired / no-cache server banner
    Rectangle {
        id: offlineBanner
        width: parent.width
        visible: root.isOffline
        radius: MusicStyle.bannerRadius
        color: root.offlineUseErrorTone ? MusicStyle.colErrorContainer : MusicStyle.colSecondaryContainer
        implicitHeight: offlineRow.implicitHeight + MusicStyle.gap * 2

        readonly property color fg: root.offlineUseErrorTone
            ? MusicStyle.colOnErrorContainer
            : MusicStyle.colOnSecondaryContainer

        RowLayout {
            id: offlineRow
            anchors.left: parent.left
            anchors.right: parent.right
            anchors.verticalCenter: parent.verticalCenter
            anchors.margins: MusicStyle.gap
            spacing: MusicStyle.gap

            MusicIcon {
                symbol: root.isAuthError ? "lock_reset" : (root.hasCache ? "cloud_off" : "wifi_off")
                size: MusicStyle.iconLarge
                color: offlineBanner.fg
            }
            ColumnLayout {
                Layout.fillWidth: true
                spacing: 2
                MusicText {
                    Layout.fillWidth: true
                    text: root.isAuthError
                        ? (root.hasCache
                            ? Translation.tr("Session expired · showing saved library")
                            : Translation.tr("Session expired"))
                        : (root.hasCache
                            ? Translation.tr("Server offline · showing saved library")
                            : Translation.tr("Server unavailable · no saved library"))
                    textFormat: Text.PlainText
                    wrapMode: Text.Wrap
                    color: offlineBanner.fg
                    font.pixelSize: MusicStyle.textBodySize
                    font.weight: MusicStyle.textLabelWeight
                }
                MusicText {
                    Layout.fillWidth: true
                    text: {
                        const parts = [];
                        if (MusicSources.name.length > 0)
                            parts.push(MusicSources.name);
                        if (root.hasCache && root.cachedAtText.length > 0)
                            parts.push(Translation.tr("Saved on %1").arg(root.cachedAtText));
                        if (root.isAuthError)
                            parts.push(MusicSources.formatError(MusicSources.offlineReason || MusicSources.lastErrorCode)
                                || Translation.tr("Sign in again to reconnect."));
                        else if (root.hasCache)
                            parts.push(Translation.tr("Only metadata is cached. Remote audio is unavailable while offline."));
                        else
                            parts.push(MusicSources.formatError(MusicSources.offlineReason || MusicSources.lastErrorCode)
                                || Translation.tr("Check your connection and try again."));
                        return parts.join(" · ");
                    }
                    textFormat: Text.PlainText
                    wrapMode: Text.Wrap
                    color: offlineBanner.fg
                    font.pixelSize: MusicStyle.textSmallSize
                }
            }
            MusicButton {
                kind: root.offlineUseErrorTone ? "tonal" : "filled"
                symbol: root.isAuthError ? "settings" : "refresh"
                busy: !root.isAuthError && root.isReconnecting
                label: root.isAuthError
                    ? Translation.tr("Sign in")
                    : (root.isReconnecting ? Translation.tr("Reconnecting…") : Translation.tr("Reconnect"))
                size: MusicStyle.buttonHeightSmall
                onClicked: {
                    if (root.isAuthError && MusicSources.isServer)
                        MusicSources.addServer(MusicSources.current);
                    else
                        root.reconnectCurrent();
                }
            }
        }
    }

    // Partial catalog banner (server online, some playlists failed to refresh)
    Rectangle {
        width: parent.width
        visible: root.isPartial
        radius: MusicStyle.bannerRadius
        color: MusicStyle.colTertiaryContainer
        implicitHeight: partialRow.implicitHeight + MusicStyle.gap * 2

        RowLayout {
            id: partialRow
            anchors.left: parent.left
            anchors.right: parent.right
            anchors.verticalCenter: parent.verticalCenter
            anchors.margins: MusicStyle.gap
            spacing: MusicStyle.gap

            MusicIcon {
                symbol: "sync_problem"
                size: MusicStyle.iconLarge
                color: MusicStyle.colOnTertiaryContainer
            }
            ColumnLayout {
                Layout.fillWidth: true
                spacing: 2
                MusicText {
                    Layout.fillWidth: true
                    text: Translation.tr("Library partially loaded")
                    textFormat: Text.PlainText
                    wrapMode: Text.Wrap
                    color: MusicStyle.colOnTertiaryContainer
                    font.pixelSize: MusicStyle.textBodySize
                    font.weight: MusicStyle.textLabelWeight
                }
                MusicText {
                    Layout.fillWidth: true
                    text: root.cachedAtText.length > 0
                        ? Translation.tr("Some playlists could not be updated. Previous entries saved on %1 were kept.").arg(root.cachedAtText)
                        : Translation.tr("Some playlists could not be updated. Previous saved entries were kept.")
                    textFormat: Text.PlainText
                    wrapMode: Text.Wrap
                    color: MusicStyle.colOnTertiaryContainer
                    font.pixelSize: MusicStyle.textSmallSize
                }
            }
            MusicButton {
                kind: "tonal"
                symbol: "refresh"
                busy: MusicSources.loading
                label: MusicSources.loading ? Translation.tr("Refreshing…") : Translation.tr("Refresh")
                size: MusicStyle.buttonHeightSmall
                onClicked: root.refreshCatalog()
            }
        }
    }

    // Local scanning banner
    Rectangle {
        width: parent.width
        visible: root.isScanning
        radius: MusicStyle.bannerRadius
        color: MusicStyle.colLayer1
        implicitHeight: scanCol.implicitHeight + MusicStyle.gap * 2

        ColumnLayout {
            id: scanCol
            anchors.left: parent.left
            anchors.right: parent.right
            anchors.verticalCenter: parent.verticalCenter
            anchors.margins: MusicStyle.gap
            spacing: MusicStyle.gapSmall

            RowLayout {
                Layout.fillWidth: true
                spacing: MusicStyle.gapSmall
                MusicIcon {
                    symbol: "sync"
                    size: MusicStyle.iconMedium
                    color: MusicStyle.colPrimary
                    RotationAnimation on rotation {
                        running: root.isScanning
                        loops: Animation.Infinite
                        from: 0
                        to: 360
                        duration: 1200
                    }
                }
                MusicText {
                    Layout.fillWidth: true
                    text: Translation.tr("Scanning files")
                    textFormat: Text.PlainText
                    color: MusicStyle.colOnSurface
                    font.pixelSize: MusicStyle.textLabelSize
                    font.weight: MusicStyle.textLabelWeight
                }
                MusicText {
                    visible: MusicSources.scanTotal > 0 || MusicSources.scanCurrent > 0
                    text: MusicSources.scanTotal > 0
                        ? Translation.tr("%1 / %2").arg(MusicSources.scanCurrent).arg(MusicSources.scanTotal)
                        : String(MusicSources.scanCurrent)
                    textFormat: Text.PlainText
                    color: MusicStyle.colSubtext
                    font.pixelSize: MusicStyle.textSmallSize
                    font.features: MusicStyle.tabular
                }
            }

            Rectangle {
                Layout.fillWidth: true
                height: 4
                radius: 2
                color: MusicStyle.colLayer2
                clip: true
                readonly property bool determinate: MusicSources.scanTotal > 0
                Rectangle {
                    id: scanBar
                    readonly property real progress: parent.determinate
                        ? Math.max(0, Math.min(1, MusicSources.scanCurrent / MusicSources.scanTotal))
                        : 0
                    x: parent.determinate ? 0 : scanAnimX
                    property real scanAnimX: 0
                    width: parent.determinate ? parent.width * progress : parent.width * 0.35
                    height: parent.height
                    radius: 2
                    color: MusicStyle.colPrimary
                    SequentialAnimation on scanAnimX {
                        running: root.isScanning && MusicSources.scanTotal <= 0
                        loops: Animation.Infinite
                        NumberAnimation {
                            from: -scanBar.width
                            to: scanBar.parent ? scanBar.parent.width : 400
                            duration: 1400
                            easing.type: Easing.InOutCubic
                        }
                    }
                }
            }

            MusicText {
                Layout.fillWidth: true
                text: Translation.tr("You can keep listening meanwhile. Songs appear as they are read.")
                textFormat: Text.PlainText
                wrapMode: Text.Wrap
                color: MusicStyle.colSubtext
                font.pixelSize: MusicStyle.textSmallSize
            }
        }
    }

    // Generic source error banner
    Rectangle {
        width: parent.width
        visible: root.hasError
        radius: MusicStyle.bannerRadius
        color: MusicStyle.colErrorContainer
        implicitHeight: errRow.implicitHeight + MusicStyle.gap * 2

        RowLayout {
            id: errRow
            anchors.left: parent.left
            anchors.right: parent.right
            anchors.verticalCenter: parent.verticalCenter
            anchors.margins: MusicStyle.gap
            spacing: MusicStyle.gap

            MusicIcon {
                symbol: root.isAuthError ? "lock_reset" : (root.isNetworkError ? "wifi_off" : "error")
                size: MusicStyle.iconLarge
                color: MusicStyle.colOnErrorContainer
            }
            ColumnLayout {
                Layout.fillWidth: true
                spacing: 2
                MusicText {
                    Layout.fillWidth: true
                    text: root.isAuthError
                        ? Translation.tr("Session expired")
                        : (root.isNetworkError ? Translation.tr("Network unavailable") : root.rawError)
                    textFormat: Text.PlainText
                    wrapMode: Text.Wrap
                    color: MusicStyle.colOnErrorContainer
                    font.pixelSize: MusicStyle.textBodySize
                    font.weight: MusicStyle.textLabelWeight
                }
                MusicText {
                    Layout.fillWidth: true
                    visible: root.isAuthError || root.isNetworkError
                    text: root.rawError
                    textFormat: Text.PlainText
                    wrapMode: Text.Wrap
                    color: MusicStyle.colOnErrorContainer
                    font.pixelSize: MusicStyle.textSmallSize
                }
            }
            MusicButton {
                kind: "tonal"
                symbol: root.isAuthError ? "settings" : "refresh"
                busy: (root.isNetworkError && MusicSources.isServer) ? root.isReconnecting : MusicSources.loading
                label: root.isAuthError
                    ? Translation.tr("Sign in")
                    : (root.isNetworkError
                        ? (root.isReconnecting ? Translation.tr("Reconnecting…") : Translation.tr("Reconnect"))
                        : Translation.tr("Try again"))
                size: MusicStyle.buttonHeightSmall
                onClicked: {
                    if (root.isAuthError && MusicSources.isServer)
                        MusicSources.addServer(MusicSources.current);
                    else if (root.isNetworkError && MusicSources.isServer)
                        root.reconnectCurrent();
                    else
                        root.refreshCatalog();
                }
            }
        }
    }
}
