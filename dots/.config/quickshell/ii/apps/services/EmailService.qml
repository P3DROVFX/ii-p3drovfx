pragma Singleton
pragma ComponentBehavior: Bound

import QtQuick
import QtCore
import Quickshell
import Quickshell.Io
import qs.modules.common
import qs.modules.common.functions
import qs.services

/**
 * EmailService for the standalone Email app (qs -p apps/email.qml).
 * Shares the same keyring accounts and email-settings.ini as the shell's EmailService,
 * without pulling in shell-only singletons (GlobalStates, Network, Config widgets).
 */
Singleton {
    id: root

    signal attachmentDownloadFinished(string attachmentId, bool success, string path)
    signal emailSent(bool success, string errorMsg)
    signal triageActionResult(string actionId, bool ok, string message)

    // public state
    property bool authenticated: false
    readonly property bool loading: tokenRefresher.running || inboxFetcher.running || sentFetcher.running || trashFetcher.running || spamFetcher.running || starredFetcher.running || importantFetcher.running || purchasesFetcher.running || searchFetcher.running || labelFetcher.running || allInboxesFetcher.running
    property bool sendingEmail: emailSender.running
    property var accounts: [] // List of {email, avatar, refreshToken}
    property int activeAccountIndex: 0
    property string userEmail: ""
    property string userAvatar: ""
    property string currentEmailBody: ""
    property string currentEmailHtmlPath: ""
    property bool loadingEmailBody: false
    property ListModel currentEmailAttachments: ListModel {}

    // Tasks / Triage mode state (enabled by default)
    property bool tasksModeEnabled: true
    property var currentTriageCard: null
    property string currentTriageMessageId: ""
    property bool loadingTriageCard: false
    property bool enrichingTriageCard: false
    property var triageState: ({ snoozed: {}, paid: {} })
    property int triageStateVersion: 0

    property int maxEmails: 20
    property string historyId: ""
    property bool enableAllInboxes: false
    property bool enableUpdates: true
    property bool enablePromotions: true
    property bool enableSocials: true
    property int refreshIntervalMinutes: 1

    // The standalone app only exists while the window is open, so live refresh is always wanted.
    readonly property bool backgroundRefreshWanted: true

    property bool compactMode: false
    property bool stackingEnabled: true
    property bool authenticating: false
    property var enabledLabels: []
    property bool enableStarred: false
    property bool enableImportant: false
    property bool enablePurchases: false
    property bool enableSpam: true
    property bool enableSent: true
    property bool enableTrash: false
    property bool enableUnreadBadges: false
    property bool showSnippets: true
    property bool showAvatars: true
    property bool confirmDelete: true
    property int bodyFontSize: 14
    property bool semanticTimestampsEnabled: true
    property bool autoMarkAsRead: true
    property bool stayInSettingsAfterAccountSwitch: false
    property var navOrder: [
        { tab: "all_inboxes", icon: "all_inbox", label: "All Inboxes" },
        { tab: "inbox", icon: "inbox", label: "Inbox" },
        { tab: "starred", icon: "star", label: "Starred" },
        { tab: "sent", icon: "send", label: "Sent" },
        { tab: "trash", icon: "delete", label: "Trash" },
        { tab: "spam", icon: "report", label: "Spam" },
        { tab: "important", icon: "label_important", label: "Important" },
        { tab: "purchases", icon: "shopping_cart", label: "Purchases" }
    ]

    // Compose draft state
    property string composeDraftTo: ""
    property string composeDraftSubject: ""
    property string composeDraftBody: ""
    property var composeDraftAttachments: []
    property bool credentialsConfigured: false
    property string tempGmailClientId: ""
    property string tempGmailClientSecret: ""
    property bool gmailCredentialsTempLoaded: false

    function checkCredentials() {
        credentialsChecker.running = true;
    }

    function formatRelativeDate(timestamp) {
        if (!timestamp)
            return "";

        let date = new Date(timestamp * 1000);
        let today = new Date();

        if (!root.semanticTimestampsEnabled) {
            if (date.toDateString() === today.toDateString()) {
                return date.toLocaleTimeString(Qt.locale(), "HH:mm");
            }
            return date.toLocaleDateString(Qt.locale(), "MMM d");
        }

        let now = Math.floor(Date.now() / 1000);
        let diff = now - timestamp;

        if (diff < 0)
            return "Just now";
        if (diff < 60)
            return "Just now";
        if (diff < 3600)
            return Math.floor(diff / 60) + "m ago";
        if (diff < 86400)
            return Math.floor(diff / 3600) + "h ago";
        if (diff < 172800)
            return "Yesterday";

        if (date.getFullYear() === today.getFullYear()) {
            return date.toLocaleDateString(Qt.locale(), "MMM d");
        }
        return date.toLocaleDateString(Qt.locale(), "MMM d, yyyy");
    }

    Process {
        id: credentialsChecker
        command: ProcUtils.pdeath(["python3", Directories.scriptPath + "/email/check_credentials.py"])
        stdout: StdioCollector {
            onStreamFinished: {
                try {
                    const data = JSON.parse(text);
                    root.credentialsConfigured = data.configured;
                    root.credentialsCheckFailed = !data.configured;
                } catch (e) {
                    root.credentialsConfigured = false;
                    root.credentialsCheckFailed = true;
                }
            }
        }
    }

    property bool checkingCredentials: credentialsChecker.running
    property bool credentialsCheckFailed: false

    onMaxEmailsChanged: _startDebouncedSync()
    onEnableAllInboxesChanged: {
        _startDebouncedSync();
        if (enableAllInboxes)
            syncAllInboxes();
    }
    onEnableUpdatesChanged: {
        root.historyId = "";
        _startDebouncedSync();
    }
    onEnablePromotionsChanged: {
        root.historyId = "";
        _startDebouncedSync();
    }
    onEnableSocialsChanged: {
        root.historyId = "";
        _startDebouncedSync();
    }
    onEnableStarredChanged: _startDebouncedSync()
    onEnableImportantChanged: _startDebouncedSync()
    onEnablePurchasesChanged: _startDebouncedSync()
    onEnableSpamChanged: _startDebouncedSync()
    onEnableSentChanged: _startDebouncedSync()
    onEnableTrashChanged: _startDebouncedSync()
    onRefreshIntervalMinutesChanged: {
        _startDebouncedSync();
        if (autoRefreshTimer.running) {
            autoRefreshTimer.restart();
        }
    }

    Timer {
        id: debounceSyncTimer
        interval: 1000
        repeat: false
        onTriggered: {
            if (root.authenticated)
                root.syncAll();
        }
    }

    Timer {
        id: autoRefreshTimer
        interval: root.refreshIntervalMinutes * 60 * 1000
        running: root.authenticated && root.refreshIntervalMinutes > 0
        repeat: true
        onTriggered: root.syncAll()
    }

    Timer {
        id: retryRefreshTimer
        interval: 15000
        repeat: false
        onTriggered: {
            if (!root.authenticated && root._refreshToken !== "") {
                root._refreshAndFetch();
            }
        }
    }

    Settings {
        id: emailSettings
        location: `${Directories.state}/user/email-settings.ini`
        category: "EmailService"
        property alias maxEmails: root.maxEmails
        property alias enableAllInboxes: root.enableAllInboxes
        property alias enableUpdates: root.enableUpdates
        property alias enablePromotions: root.enablePromotions
        property alias enableSocials: root.enableSocials
        property alias refreshIntervalMinutes: root.refreshIntervalMinutes
        property alias enabledLabels: root.enabledLabels
        property alias enableStarred: root.enableStarred
        property alias enableImportant: root.enableImportant
        property alias enablePurchases: root.enablePurchases
        property alias enableSpam: root.enableSpam
        property alias enableSent: root.enableSent
        property alias enableTrash: root.enableTrash
        property alias enableUnreadBadges: root.enableUnreadBadges
        property alias compactMode: root.compactMode
        property alias stackingEnabled: root.stackingEnabled
        property alias tasksModeEnabled: root.tasksModeEnabled
        property alias historyId: root.historyId
        property alias showSnippets: root.showSnippets
        property alias showAvatars: root.showAvatars
        property alias confirmDelete: root.confirmDelete
        property alias bodyFontSize: root.bodyFontSize
        property alias stayInSettingsAfterAccountSwitch: root.stayInSettingsAfterAccountSwitch
        property alias autoMarkAsRead: root.autoMarkAsRead
        property alias navOrder: root.navOrder
        property alias credentialsConfigured: root.credentialsConfigured
        property alias activeAccountIndex: root.activeAccountIndex

        // Draft persistence
        property alias composeDraftTo: root.composeDraftTo
        property alias composeDraftSubject: root.composeDraftSubject
        property alias composeDraftBody: root.composeDraftBody
        property alias composeDraftAttachments: root.composeDraftAttachments
    }

    function _startDebouncedSync() {
        if (!authenticated)
            return;
        debounceSyncTimer.restart();
    }

    property ListModel inboxMessages: ListModel {}
    property ListModel allInboxesMessages: ListModel {}
    property ListModel sentMessages: ListModel {}
    property ListModel spamMessages: ListModel {}
    property ListModel starredMessages: ListModel {}
    property ListModel importantMessages: ListModel {}
    property ListModel purchasesMessages: ListModel {}
    property ListModel trashMessages: ListModel {}
    property ListModel searchMessagesModel: ListModel {}
    property ListModel labels: ListModel {}
    property ListModel currentThreadMessages: ListModel {}

    property int inboxUnreadCount: 0
    property int spamUnreadCount: 0
    property int sentUnreadCount: 0
    property int trashUnreadCount: 0
    property int starredUnreadCount: 0
    property int importantUnreadCount: 0
    property int purchasesUnreadCount: 0
    property var syncingLabels: ({})

    function _getBestToken() {
        let now = Math.floor(Date.now() / 1000);
        if (_accessToken !== "" && now < (_tokenExpiry - 30)) {
            return _accessToken;
        }
        return _refreshToken;
    }

    function decrementUnreadForModel(targetModel) {
        if (targetModel === inboxMessages)
            inboxUnreadCount = Math.max(0, inboxUnreadCount - 1);
        else if (targetModel === spamMessages)
            spamUnreadCount = Math.max(0, spamUnreadCount - 1);
        else if (targetModel === sentMessages)
            sentUnreadCount = Math.max(0, sentUnreadCount - 1);
        else if (targetModel === trashMessages)
            trashUnreadCount = Math.max(0, trashUnreadCount - 1);
        else if (targetModel === starredMessages)
            starredUnreadCount = Math.max(0, starredUnreadCount - 1);
        else if (targetModel === importantMessages)
            importantUnreadCount = Math.max(0, importantUnreadCount - 1);
        else if (targetModel === purchasesMessages)
            purchasesUnreadCount = Math.max(0, purchasesUnreadCount - 1);
    }

    // internal tokens
    property string _accessToken: ""
    property int _tokenExpiry: 0
    property string _refreshToken: ""

    // IPC (called by oauth_server.py after browser sign-in)
    IpcHandler {
        target: "gmail"
        function onAuthComplete(refreshToken: string, email: string, picture: string) {
            let newAccounts = [];
            if (root.accounts) {
                for (let i = 0; i < root.accounts.length; i++) {
                    newAccounts.push(root.accounts[i]);
                }
            }

            let foundIdx = -1;
            for (let i = 0; i < newAccounts.length; i++) {
                if (newAccounts[i].email === email) {
                    foundIdx = i;
                    break;
                }
            }

            if (foundIdx !== -1) {
                newAccounts[foundIdx].refreshToken = refreshToken;
                newAccounts[foundIdx].avatar = picture;
                root.activeAccountIndex = foundIdx;
            } else {
                newAccounts.push({
                    email: email,
                    avatar: picture,
                    refreshToken: refreshToken
                });
                root.activeAccountIndex = newAccounts.length - 1;
            }

            root.accounts = newAccounts;
            KeyringStorage.setNestedField(["gmail_accounts"], newAccounts);

            KeyringStorage.setNestedField(["gmail_refresh_token"], refreshToken);
            KeyringStorage.setNestedField(["gmail_user_email"], email);
            KeyringStorage.setNestedField(["gmail_user_avatar"], picture);

            _clearAccountData();
            _updateActiveAccount();
            root._refreshAndFetch();
        }
        function onTokenRefreshed(accessToken: string, expiresIn: int) {
            root._accessToken = accessToken;
            root._tokenExpiry = Math.floor(Date.now() / 1000) + expiresIn - 60;
            root.authenticated = true;
            root.syncAll();
        }
    }

    function _migrateNavOrder() {
        let foundAll = false;
        for (let i = 0; i < root.navOrder.length; i++) {
            if (root.navOrder[i].tab === "all_inboxes") {
                foundAll = true;
                break;
            }
        }
        if (!foundAll) {
            let newNav = root.navOrder.slice();
            newNav.unshift({
                tab: "all_inboxes",
                icon: "all_inbox",
                label: "All Inboxes"
            });
            root.navOrder = newNav;
        }
    }

    Timer {
        id: migrationTimer
        interval: 500
        repeat: false
        onTriggered: _migrateNavOrder()
    }

    Component.onCompleted: {
        migrationTimer.start();
        root.checkCredentials();
        if (KeyringStorage.loaded) {
            _tryInit();
        }
    }

    Connections {
        target: KeyringStorage
        function onLoadedChanged() {
            if (KeyringStorage.loaded && !root.authenticated)
                root._tryInit();
        }
    }

    function _tryInit() {
        const storedAccounts = KeyringStorage.keyringData["gmail_accounts"];

        if (Array.isArray(storedAccounts) && storedAccounts.length > 0) {
            root.accounts = storedAccounts;
            if (root.activeAccountIndex >= root.accounts.length) {
                root.activeAccountIndex = 0;
            }

            _updateActiveAccount();
            _refreshAndFetch();
            return;
        }

        const storedToken = KeyringStorage.keyringData["gmail_refresh_token"];
        const storedEmail = KeyringStorage.keyringData["gmail_user_email"];
        const storedAvatar = KeyringStorage.keyringData["gmail_user_avatar"];

        if (storedToken && storedToken !== "" && storedEmail) {
            let legacyAccount = {
                email: storedEmail,
                avatar: storedAvatar || "",
                refreshToken: storedToken
            };
            root.accounts = [legacyAccount];
            root.activeAccountIndex = 0;
            KeyringStorage.setNestedField(["gmail_accounts"], root.accounts);

            _updateActiveAccount();
            _refreshAndFetch();
        }
    }

    function _updateActiveAccount() {
        if (root.accounts && root.activeAccountIndex < root.accounts.length) {
            const acc = root.accounts[root.activeAccountIndex];
            root.userEmail = acc.email;
            root.userAvatar = acc.avatar;
            root._refreshToken = acc.refreshToken;
        } else {
            root.userEmail = "";
            root.userAvatar = "";
            root._refreshToken = "";
            root.authenticated = false;
        }
    }

    function _clearAccountData() {
        inboxMessages.clear();
        allInboxesMessages.clear();
        sentMessages.clear();
        spamMessages.clear();
        starredMessages.clear();
        importantMessages.clear();
        purchasesMessages.clear();
        trashMessages.clear();
        searchMessagesModel.clear();
        labels.clear();

        root._accessToken = "";
        root.historyId = "";
        root._pageTokens = ({});
        root.inboxUnreadCount = 0;
        root.spamUnreadCount = 0;
        root.sentUnreadCount = 0;
        root.trashUnreadCount = 0;
        root.starredUnreadCount = 0;
        root.importantUnreadCount = 0;
        root.purchasesUnreadCount = 0;
        root.syncingLabels = ({});
    }

    function switchAccount(index) {
        if (index < 0 || !root.accounts || index >= root.accounts.length)
            return;
        if (index === root.activeAccountIndex && root.authenticated)
            return;

        root.activeAccountIndex = index;
        _clearAccountData();
        _updateActiveAccount();
        _refreshAndFetch();
    }

    function startOAuth() {
        if (!credentialsConfigured)
            return;
        authProcess.running = false;
        root.authenticating = true;
        authProcess.running = true;
    }

    function removeAccount() {
        if (!root.accounts || root.accounts.length === 0)
            return;

        let newAccounts = [];
        for (let i = 0; i < root.accounts.length; i++) {
            if (i !== root.activeAccountIndex) {
                newAccounts.push(root.accounts[i]);
            }
        }

        root.accounts = newAccounts;
        KeyringStorage.setNestedField(["gmail_accounts"], newAccounts);

        if (newAccounts.length > 0) {
            root.activeAccountIndex = 0;
            switchAccount(0);
        } else {
            KeyringStorage.setNestedField(["gmail_refresh_token"], "");
            KeyringStorage.setNestedField(["gmail_user_email"], "");
            KeyringStorage.setNestedField(["gmail_user_avatar"], "");
            _accessToken = "";
            _refreshToken = "";
            userEmail = "";
            userAvatar = "";
            authenticated = false;
            inboxMessages.clear();
            sentMessages.clear();
            spamMessages.clear();
            labels.clear();
        }
    }

    function syncAll() {
        if (root._refreshToken && root._refreshToken !== "") {
            root._refreshAndFetch();
        }
    }

    function _refreshAndFetch() {
        if (_refreshToken === "")
            return;

        if (tokenRefresher.running)
            tokenRefresher.running = false;
        tokenRefresher.command = ProcUtils.pdeath(["python3", Directories.scriptPath + "/email/token_refresh.py", _refreshToken]);
        tokenRefresher.running = true;
    }

    Process {
        id: tokenRefresher
        command: ["echo", ""]
        stdout: StdioCollector {
            id: tokenOutput
            onStreamFinished: {
                if (text.length === 0) {
                    return;
                }
                try {
                    const data = JSON.parse(text);
                    root._accessToken = data.access_token;
                    root._tokenExpiry = Math.floor(Date.now() / 1000) + data.expires_in - 60;
                    root.authenticated = true;
                    root._startFetchAll();
                } catch (e) {
                    root.authenticated = false;
                    console.warn("[Gmail] Token parse error:", e);
                }
            }
        }
        onExited: (exitCode, exitStatus) => {
            if (exitCode !== 0) {
                if (!root.authenticated) {
                    retryRefreshTimer.start();
                }
            }
        }
    }

    Process {
        id: authProcess
        command: ProcUtils.pdeath(["python3", Directories.scriptPath + "/email/oauth_server.py"])
        onRunningChanged: {
            if (!running)
                root.authenticating = false;
        }
    }

    property string _fetchScript: Directories.scriptPath + "/email/fetch_emails.py"
    property var _pageTokens: ({})

    function _getToken(tab, pageIndex) {
        if (!_pageTokens[tab])
            _pageTokens[tab] = [""];
        if (pageIndex < _pageTokens[tab].length)
            return _pageTokens[tab][pageIndex];
        return "";
    }

    function _setNextToken(tab, pageIndex, token) {
        if (!_pageTokens[tab])
            _pageTokens[tab] = [""];
        if (token) {
            _pageTokens[tab][pageIndex + 1] = token;
        } else {
            _pageTokens[tab].length = pageIndex + 1;
        }
    }

    function hasNextPage(tab, pageIndex) {
        let t = tab.toLowerCase();
        if (!_pageTokens[t])
            return false;
        return _pageTokens[t].length > pageIndex + 1;
    }

    Process {
        id: allInboxesFetcher
        command: ["echo", "[]"]
        onRunningChanged: {
            if (running) {
                root.syncingLabels["all_inboxes"] = true;
                root.syncingLabelsChanged();
            } else {
                delete root.syncingLabels["all_inboxes"];
                root.syncingLabelsChanged();
            }
        }
        stdout: StdioCollector {
            onStreamFinished: {
                root._populateModel(root.allInboxesMessages, text, "all_inboxes", 0);
            }
        }
    }

    function syncAllInboxes() {
        if (!authenticated || !root.accounts || root.accounts.length === 0)
            return;

        if (allInboxesFetcher.running)
            allInboxesFetcher.running = false;
        allInboxesFetcher.command = ProcUtils.pdeath(["python3", Directories.scriptPath + "/email/fetch_all_accounts.py", JSON.stringify(root.accounts), maxEmails.toString()]);
        allInboxesFetcher.running = true;
    }

    function syncLabel(label, pageIndex = 0, force = false) {
        if (!authenticated || _refreshToken === "")
            return;

        let tab = label.toLowerCase();
        if (tab === "all_inboxes") {
            syncAllInboxes();
            return;
        }

        let targetModel = tab === "inbox" ? inboxMessages : tab === "sent" ? sentMessages : tab === "spam" ? spamMessages : tab === "starred" ? starredMessages : tab === "important" ? importantMessages : tab === "purchases" ? purchasesMessages : tab === "trash" ? trashMessages : searchMessagesModel;

        if (force || pageIndex !== 0) {
            targetModel.clear();
        }

        let hId = (force || targetModel.count === 0) ? "" : historyId;
        let token = _getToken(tab, pageIndex);
        let bestToken = _getBestToken();
        if (tab === "inbox") {
            let catFlags = (enableUpdates ? "1" : "0") + "," + (enablePromotions ? "1" : "0") + "," + (enableSocials ? "1" : "0");
            inboxFetcher.command = ProcUtils.pdeath(["python3", _fetchScript, bestToken, "INBOX", maxEmails.toString(), catFlags, token, hId]);
            inboxFetcher._currentTab = tab;
            inboxFetcher._currentPage = pageIndex;
            if (inboxFetcher.running)
                inboxFetcher.running = false;
            inboxFetcher.running = true;
        } else if (tab === "sent") {
            sentFetcher.command = ProcUtils.pdeath(["python3", _fetchScript, bestToken, "SENT", maxEmails.toString(), token, hId]);
            sentFetcher._currentTab = tab;
            sentFetcher._currentPage = pageIndex;
            if (sentFetcher.running)
                sentFetcher.running = false;
            sentFetcher.running = true;
        } else if (tab === "trash") {
            trashFetcher.command = ProcUtils.pdeath(["python3", _fetchScript, bestToken, "TRASH", maxEmails.toString(), token, hId]);
            trashFetcher._currentTab = tab;
            trashFetcher._currentPage = pageIndex;
            if (trashFetcher.running)
                trashFetcher.running = false;
            trashFetcher.running = true;
        } else if (tab === "spam") {
            spamFetcher.command = ProcUtils.pdeath(["python3", _fetchScript, bestToken, "SPAM", maxEmails.toString(), token, hId]);
            spamFetcher._currentTab = tab;
            spamFetcher._currentPage = pageIndex;
            if (spamFetcher.running)
                spamFetcher.running = false;
            spamFetcher.running = true;
        } else if (tab === "starred") {
            starredFetcher.command = ProcUtils.pdeath(["python3", _fetchScript, bestToken, "STARRED", maxEmails.toString(), token, hId]);
            starredFetcher._currentTab = tab;
            starredFetcher._currentPage = pageIndex;
            if (starredFetcher.running)
                starredFetcher.running = false;
            starredFetcher.running = true;
        } else if (tab === "important") {
            importantFetcher.command = ProcUtils.pdeath(["python3", _fetchScript, bestToken, "IMPORTANT", maxEmails.toString(), token, hId]);
            importantFetcher._currentTab = tab;
            importantFetcher._currentPage = pageIndex;
            if (importantFetcher.running)
                importantFetcher.running = false;
            importantFetcher.running = true;
        } else if (tab === "purchases") {
            purchasesFetcher.command = ProcUtils.pdeath(["python3", _fetchScript, bestToken, "CATEGORY_PURCHASES", maxEmails.toString(), token, hId]);
            purchasesFetcher._currentTab = tab;
            purchasesFetcher._currentPage = pageIndex;
            if (purchasesFetcher.running)
                purchasesFetcher.running = false;
            purchasesFetcher.running = true;
        } else if (tab.indexOf("label_") === 0) {
            for (let i = 0; i < labels.count; i++) {
                let lbl = labels.get(i);
                if ("label_" + lbl.id === label) {
                    searchMessages("label:" + lbl.name.replace(/ /g, '-'), pageIndex);
                    break;
                }
            }
        }
    }

    function _startFetchAll() {
        syncLabel("inbox");
        if (labelFetcher.running)
            labelFetcher.running = false;
        labelFetcher.command = ProcUtils.pdeath(["python3", Directories.scriptPath + "/email/fetch_labels.py", _getBestToken(), enabledLabels.join(",")]);
        labelFetcher.running = true;
    }

    Process {
        id: inboxFetcher
        property string _currentTab: "inbox"
        property int _currentPage: 0
        command: ["echo", "[]"]
        onRunningChanged: {
            if (running) {
                root.syncingLabels["fetcher"] = true;
                root.syncingLabelsChanged();
            } else {
                delete root.syncingLabels["fetcher"];
                root.syncingLabelsChanged();
            }
        }
        stdout: StdioCollector {
            onStreamFinished: root._populateModel(root.inboxMessages, text, inboxFetcher._currentTab, inboxFetcher._currentPage)
        }
    }

    Process {
        id: sentFetcher
        property string _currentTab: "sent"
        property int _currentPage: 0
        command: ["echo", "[]"]
        onRunningChanged: {
            if (running) {
                root.syncingLabels["fetcher"] = true;
                root.syncingLabelsChanged();
            } else {
                delete root.syncingLabels["fetcher"];
                root.syncingLabelsChanged();
            }
        }
        stdout: StdioCollector {
            onStreamFinished: root._populateModel(root.sentMessages, text, sentFetcher._currentTab, sentFetcher._currentPage)
        }
    }

    Process {
        id: trashFetcher
        property string _currentTab: "trash"
        property int _currentPage: 0
        command: ["echo", "[]"]
        onRunningChanged: {
            if (running) {
                root.syncingLabels["fetcher"] = true;
                root.syncingLabelsChanged();
            } else {
                delete root.syncingLabels["fetcher"];
                root.syncingLabelsChanged();
            }
        }
        stdout: StdioCollector {
            onStreamFinished: root._populateModel(root.trashMessages, text, trashFetcher._currentTab, trashFetcher._currentPage)
        }
    }

    Process {
        id: spamFetcher
        property string _currentTab: "spam"
        property int _currentPage: 0
        command: ["echo", "[]"]
        onRunningChanged: {
            if (running) {
                root.syncingLabels["fetcher"] = true;
                root.syncingLabelsChanged();
            } else {
                delete root.syncingLabels["fetcher"];
                root.syncingLabelsChanged();
            }
        }
        stdout: StdioCollector {
            onStreamFinished: root._populateModel(root.spamMessages, text, spamFetcher._currentTab, spamFetcher._currentPage)
        }
    }

    Process {
        id: starredFetcher
        property string _currentTab: "starred"
        property int _currentPage: 0
        command: ["echo", "[]"]
        onRunningChanged: {
            if (running) {
                root.syncingLabels["fetcher"] = true;
                root.syncingLabelsChanged();
            } else {
                delete root.syncingLabels["fetcher"];
                root.syncingLabelsChanged();
            }
        }
        stdout: StdioCollector {
            onStreamFinished: root._populateModel(root.starredMessages, text, starredFetcher._currentTab, starredFetcher._currentPage)
        }
    }

    Process {
        id: importantFetcher
        property string _currentTab: "important"
        property int _currentPage: 0
        command: ["echo", "[]"]
        onRunningChanged: {
            if (running) {
                root.syncingLabels["fetcher"] = true;
                root.syncingLabelsChanged();
            } else {
                delete root.syncingLabels["fetcher"];
                root.syncingLabelsChanged();
            }
        }
        stdout: StdioCollector {
            onStreamFinished: root._populateModel(root.importantMessages, text, importantFetcher._currentTab, importantFetcher._currentPage)
        }
    }

    Process {
        id: purchasesFetcher
        property string _currentTab: "purchases"
        property int _currentPage: 0
        command: ["echo", "[]"]
        onRunningChanged: {
            if (running) {
                root.syncingLabels["fetcher"] = true;
                root.syncingLabelsChanged();
            } else {
                delete root.syncingLabels["fetcher"];
                root.syncingLabelsChanged();
            }
        }
        stdout: StdioCollector {
            onStreamFinished: root._populateModel(root.purchasesMessages, text, purchasesFetcher._currentTab, purchasesFetcher._currentPage)
        }
    }

    Process {
        id: searchFetcher
        property string _currentTab: "search"
        property int _currentPage: 0
        command: ["echo", "[]"]
        stdout: StdioCollector {
            onStreamFinished: root._populateModel(root.searchMessagesModel, text, searchFetcher._currentTab, searchFetcher._currentPage)
        }
    }

    Process {
        id: labelFetcher
        command: ["echo", "{}"]
        stdout: StdioCollector {
            onStreamFinished: {
                try {
                    const data = JSON.parse(text);
                    root.labels.clear();
                    if (data.labels) {
                        data.labels.forEach(l => {
                            if (l.type === "user") {
                                root.labels.append({
                                    id: l.id,
                                    name: l.name,
                                    messagesUnread: l.messagesUnread || 0
                                });
                            } else if (l.type === "system") {
                                if (l.id === "INBOX")
                                    root.inboxUnreadCount = l.messagesUnread || 0;
                                else if (l.id === "SPAM")
                                    root.spamUnreadCount = l.messagesUnread || 0;
                                else if (l.id === "SENT")
                                    root.sentUnreadCount = l.messagesUnread || 0;
                                else if (l.id === "TRASH")
                                    root.trashUnreadCount = l.messagesUnread || 0;
                                else if (l.id === "STARRED")
                                    root.starredUnreadCount = l.messagesUnread || 0;
                                else if (l.id === "IMPORTANT")
                                    root.importantUnreadCount = l.messagesUnread || 0;
                                else if (l.id === "CATEGORY_PURCHASES")
                                    root.purchasesUnreadCount = l.messagesUnread || 0;
                            }
                        });
                    }
                } catch (e) {}
            }
        }
    }

    function _populateModel(targetModel, jsonText, tab, pageIndex) {
        if (!jsonText || jsonText.trim().length === 0) {
            targetModel.clear();
            return;
        }
        try {
            const res = JSON.parse(jsonText);

            if (res.noChange) {
                return;
            }

            const msgs = res.messages || [];

            if (res.historyId) {
                root.historyId = res.historyId;
            }

            const npt = res.nextPageToken || "";

            if (tab !== undefined && pageIndex !== undefined) {
                root._setNextToken(tab, pageIndex, npt);
            }

            if (targetModel.count === msgs.length) {
                let identical = true;
                for (let i = 0; i < msgs.length; i++) {
                    let oldItem = targetModel.get(i);
                    let newItem = msgs[i];

                    if (oldItem.id !== newItem.id || oldItem.unread !== (newItem.unread || false) || oldItem.starred !== (newItem.starred || false) || oldItem.subject !== (newItem.subject || "(no subject)") || oldItem.snippet !== (newItem.snippet || "")) {
                        identical = false;
                        break;
                    }
                }
                if (identical)
                    return;
            }

            targetModel.clear();

            var seenThreads = {};
            var threadCounts = {};
            var threadUnreadCounts = {};
            if (root.stackingEnabled) {
                for (var k = 0; k < msgs.length; k++) {
                    var mThread = msgs[k].threadId;
                    if (mThread) {
                        threadCounts[mThread] = (threadCounts[mThread] || 0) + 1;
                        if (msgs[k].unread) {
                            threadUnreadCounts[mThread] = (threadUnreadCounts[mThread] || 0) + 1;
                        }
                    }
                }
            }

            msgs.forEach(function (msg, index) {
                if (root.stackingEnabled && msg.threadId) {
                    if (seenThreads[msg.threadId])
                        return;
                    seenThreads[msg.threadId] = true;
                }

                var msgData = {
                    id: msg.id,
                    threadId: msg.threadId || "",
                    subject: msg.subject || "(no subject)",
                    from: msg.from || "",
                    date: msg.date || "",
                    snippet: msg.snippet || "",
                    unread: msg.unread || false,
                    starred: msg.starred || false,
                    timestamp: msg.timestamp || 0,
                    labelsString: (msg.labels || []).join(","),
                    icon: msg.icon || "person",
                    recipientAccount: msg.account || "",
                    isStack: root.stackingEnabled && threadCounts[msg.threadId] > 1,
                    stackCount: root.stackingEnabled ? (threadCounts[msg.threadId] || 1) : 1,
                    threadUnreadCount: root.stackingEnabled ? (threadUnreadCounts[msg.threadId] || 0) : 0,
                    triageServiceId: msg.triageServiceId || "",
                    triageServiceName: msg.triageServiceName || "",
                    triageServiceIcon: msg.triageServiceIcon || "",
                    triageKind: msg.triageKind || "generic",
                    triageBadge: msg.triageBadge || "Message",
                    triageShortTitle: msg.triageShortTitle || (msg.subject || "(no subject)")
                };
                targetModel.append(msgData);
            });
        } catch (e) {
            console.warn("[Gmail] Sync error:", e);
        }
    }

    Process {
        id: emailSender
        command: ["echo", ""]
        stdout: StdioCollector {
            onStreamFinished: {
                try {
                    const data = JSON.parse(text);
                    if (data.success) {
                        root.emailSent(true, "");
                    } else {
                        root.emailSent(false, data.error || "Unknown error");
                    }
                } catch (e) {
                    root.emailSent(false, "Parse error: " + e);
                }
            }
        }
        onExited: (exitCode, exitStatus) => {
            if (exitCode !== 0) {
                root.emailSent(false, "Process exited with code " + exitCode);
            }
        }
    }

    function sendEmail(to, subject, bodyHtml, attachments, threadId = "", inReplyTo = "", references = "", cc = "", bcc = "") {
        if (!authenticated || _refreshToken === "") {
            root.emailSent(false, "Not authenticated");
            return;
        }
        let cmd = ProcUtils.pdeath(["python3", Directories.scriptPath + "/email/send_email.py", _refreshToken, to, subject, bodyHtml]);
        if (cc)
            cmd.push("--cc", cc);
        if (bcc)
            cmd.push("--bcc", bcc);
        if (threadId)
            cmd.push("--thread-id", threadId);
        if (inReplyTo)
            cmd.push("--in-reply-to", inReplyTo);
        if (references)
            cmd.push("--references", references);

        if (attachments && attachments.length > 0) {
            cmd.push("--attachments");
            cmd = cmd.concat(attachments);
        }
        emailSender.command = cmd;
        emailSender.running = true;
    }

    function _ensureValidToken(callback) {
        let now = Math.floor(Date.now() / 1000);
        if (_accessToken !== "" && now < _tokenExpiry) {
            callback(_accessToken);
            return;
        }

        if (_refreshToken === "")
            return;

        let connection = null;
        connection = root.onAuthenticatedChanged.connect(() => {
            if (root.authenticated && root._accessToken !== "") {
                if (connection)
                    root.onAuthenticatedChanged.disconnect(connection);
                callback(root._accessToken);
            }
        });

        _refreshAndFetch();
    }

    function markAsRead(messageId) {
        _ensureValidToken(token => {
            const bodyStr = JSON.stringify({
                removeLabelIds: ["UNREAD"]
            });
            Quickshell.execDetached(["curl", "-s", "-X", "POST", "-H", "Authorization: Bearer " + token, "-H", "Content-Type: application/json", "-d", bodyStr, `https://gmail.googleapis.com/gmail/v1/users/me/messages/${messageId}/modify`]);
        });
    }

    function markThreadAsRead(threadId) {
        _ensureValidToken(token => {
            const bodyStr = JSON.stringify({
                removeLabelIds: ["UNREAD"]
            });
            Quickshell.execDetached(["curl", "-s", "-X", "POST", "-H", "Authorization: Bearer " + token, "-H", "Content-Type: application/json", "-d", bodyStr, `https://gmail.googleapis.com/gmail/v1/users/me/threads/${threadId}/modify`]);
        });

        var models = [inboxMessages, allInboxesMessages, sentMessages, spamMessages, starredMessages, importantMessages, purchasesMessages, searchMessagesModel, currentThreadMessages];
        for (var i = 0; i < models.length; i++) {
            var m = models[i];
            for (var j = 0; j < m.count; j++) {
                var item = m.get(j);
                if (item.threadId === threadId && item.unread) {
                    m.setProperty(j, "unread", false);
                    m.setProperty(j, "threadUnreadCount", 0);
                    root.decrementUnreadForModel(m);
                }
            }
        }
    }

    function toggleStarMessage(messageId, currentState) {
        _ensureValidToken(token => {
            const bodyStr = JSON.stringify(currentState ? {
                removeLabelIds: ["STARRED"]
            } : {
                addLabelIds: ["STARRED"]
            });
            Quickshell.execDetached(["curl", "-s", "-X", "POST", "-H", "Authorization: Bearer " + token, "-H", "Content-Type: application/json", "-d", bodyStr, `https://gmail.googleapis.com/gmail/v1/users/me/messages/${messageId}/modify`]);
        });

        var models = [inboxMessages, allInboxesMessages, sentMessages, spamMessages, starredMessages, importantMessages, purchasesMessages, searchMessagesModel, currentThreadMessages];
        for (var i = 0; i < models.length; i++) {
            var m = models[i];
            for (var j = 0; j < m.count; j++) {
                if (m.get(j).id === messageId) {
                    if (m === starredMessages && currentState) {
                        if (m.get(j).unread) {
                            root.decrementUnreadForModel(m);
                        }
                        m.remove(j);
                    } else {
                        m.setProperty(j, "starred", !currentState);
                    }
                    break;
                }
            }
        }
    }

    function trashMessage(messageId) {
        _ensureValidToken(token => {
            Quickshell.execDetached(["python3", Directories.scriptPath + "/email/delete_email.py", token, messageId, "trash"]);
        });
        _removeFromModels(messageId);
    }

    function deleteMessagePermanent(messageId) {
        _ensureValidToken(token => {
            Quickshell.execDetached(["python3", Directories.scriptPath + "/email/delete_email.py", token, messageId, "permanent"]);
        });
        _removeFromModels(messageId);
    }

    function restoreMessage(messageId) {
        _ensureValidToken(token => {
            Quickshell.execDetached(["python3", Directories.scriptPath + "/email/delete_email.py", token, messageId, "untrash"]);
        });
        _removeFromModels(messageId);
    }

    function _removeFromModels(messageId) {
        let models = [inboxMessages, allInboxesMessages, sentMessages, spamMessages, starredMessages, importantMessages, purchasesMessages, trashMessages, searchMessagesModel, currentThreadMessages];
        for (let m of models) {
            for (let i = 0; i < m.count; i++) {
                let item = m.get(i);
                if (item && item.id == messageId) {
                    if (item.unread) {
                        root.decrementUnreadForModel(m);
                    }
                    m.remove(i);
                    break;
                }
            }
        }
    }

    function searchMessages(query, pageIndex = 0) {
        if (_refreshToken === "")
            return;

        let token = _getToken("search", pageIndex);
        let bestToken = _getBestToken();

        searchFetcher.command = ProcUtils.pdeath(["python3", _fetchScript, bestToken, "SEARCH:" + query, maxEmails.toString(), token]);
        searchFetcher._currentTab = "search";
        searchFetcher._currentPage = pageIndex;
        searchFetcher.running = true;
    }

    Process {
        id: emailBodyFetcher
        command: ["echo", ""]
        stdout: StdioCollector {
            onStreamFinished: {
                try {
                    const data = JSON.parse(text);
                    root.currentEmailBody = data.body || "";
                    root.currentEmailHtmlPath = data.htmlPath || "";
                    root.currentEmailAttachments.clear();
                    const atts = data.attachments || [];
                    atts.forEach(a => {
                        root.currentEmailAttachments.append({
                            name: a.name || "",
                            mimeType: a.mimeType || "",
                            attachmentId: a.attachmentId || "",
                            icon: a.icon || "attach_file",
                            sizeLabel: a.sizeLabel || "",
                            eventInfo: a.eventInfo || null
                        });
                    });
                } catch (e) {
                    root.currentEmailBody = "";
                    root.currentEmailHtmlPath = "";
                    root.currentEmailAttachments.clear();
                    console.warn("[Gmail] Body parse error:", e);
                }
                root.loadingEmailBody = false;
            }
        }
        onExited: (exitCode, exitStatus) => {
            if (exitCode !== 0)
                root.loadingEmailBody = false;
        }
    }

    function fetchEmailBody(messageId) {
        currentEmailBody = "";
        loadingEmailBody = true;
        let bestToken = _getBestToken();
        emailBodyFetcher.command = ProcUtils.pdeath(["python3", Directories.scriptPath + "/email/fetch_email_body.py", bestToken, messageId]);
        emailBodyFetcher.running = true;
    }

    Process {
        id: emailAttachmentDownloader
        command: ["echo", ""]
        stdout: StdioCollector {
            onStreamFinished: {
                try {
                    const data = JSON.parse(text);
                    if (data.success) {
                        root.attachmentDownloadFinished(data.attachmentId || "", true, data.path);
                    } else {
                        root.attachmentDownloadFinished(data.attachmentId || "", false, "");
                    }
                } catch (e) {
                    console.warn("[Gmail] Download parse error:", e);
                }
            }
        }
    }

    function downloadAttachment(messageId, attachmentId, filename, targetDir) {
        if (_refreshToken === "")
            return;
        var bestToken = _getBestToken();
        var cmd = ProcUtils.pdeath(["python3", Directories.scriptPath + "/email/download_email_attachment.py", bestToken, messageId, attachmentId, filename]);
        if (targetDir) {
            cmd.push(targetDir);
        }
        emailAttachmentDownloader.command = cmd;
        emailAttachmentDownloader.running = true;
    }

    Process {
        id: threadFetcher
        command: ["echo", ""]
        stdout: StdioCollector {
            onStreamFinished: {
                try {
                    var data = JSON.parse(text);
                    if (data && data.length > 0) {
                        root.currentThreadMessages.clear();
                        data.reverse();
                        for (var i = 0; i < data.length; i++) {
                            var msg = data[i];
                            root.currentThreadMessages.append({
                                id: msg.id,
                                threadId: msg.threadId,
                                from: msg.from,
                                subject: msg.subject,
                                date: msg.date,
                                snippet: msg.snippet,
                                body: msg.body,
                                attachments: msg.attachments || [],
                                unread: msg.unread,
                                starred: msg.starred,
                                timestamp: msg.timestamp,
                                labelsString: (msg.labels || []).join(",")
                            });
                        }
                    }
                } catch (e) {
                    root.currentThreadMessages.clear();
                    console.warn("[Gmail] Thread parse error:", e);
                }
                root.loadingEmailBody = false;
            }
        }
        onExited: function (exitCode, exitStatus) {
            if (exitCode !== 0)
                root.loadingEmailBody = false;
        }
    }

    function fetchThread(threadId) {
        currentThreadMessages.clear();
        loadingEmailBody = true;
        var bestToken = _getBestToken();
        threadFetcher.command = ProcUtils.pdeath(["python3", Directories.scriptPath + "/email/fetch_thread.py", bestToken, threadId]);
        threadFetcher.running = true;
    }

    // ─── Tasks / Triage Card Pipeline ────────────────────────────────────────

    property var _triageCardCache: ({})
    property string _pendingTriageActionId: ""
    property var _pendingTriageActionMeta: null

    function isSnoozed(messageId) {
        if (!messageId || !root.triageState || !root.triageState.snoozed)
            return false;
        const until = Number(root.triageState.snoozed[messageId] || 0);
        return until > Math.floor(Date.now() / 1000);
    }

    function isPaid(messageId) {
        if (!messageId || !root.triageState || !root.triageState.paid)
            return false;
        return Boolean(root.triageState.paid[messageId]);
    }

    Process {
        id: triageStateProc
        command: ProcUtils.pdeath(["python3", Directories.scriptPath + "/email/triage_action.py", "list-state"])
        stdout: StdioCollector {
            onStreamFinished: {
                try {
                    const res = JSON.parse(text);
                    if (res.ok && res.state) {
                        root.triageState = res.state;
                        root.triageStateVersion++;
                    }
                } catch (e) {
                    console.warn("[EmailTriage] state parse error:", e);
                }
            }
        }
    }

    function loadTriageState() {
        triageStateProc.running = false;
        triageStateProc.command = ProcUtils.pdeath(["python3", Directories.scriptPath + "/email/triage_action.py", "list-state"]);
        triageStateProc.running = true;
    }

    Process {
        id: triageCardFetcher
        command: ["echo", ""]
        stdout: StdioCollector {
            onStreamFinished: {
                try {
                    const res = JSON.parse(text);
                    if (res.ok && res.card) {
                        const card = res.card;
                        if (card.messageId === root.currentTriageMessageId) {
                            root.currentTriageCard = card;
                            root._triageCardCache[card.messageId] = card;
                            if (card.enrichment) {
                                root.enrichTriageCard(card);
                            }
                        }
                    }
                } catch (e) {
                    console.warn("[EmailTriage] card parse error:", e);
                }
                root.loadingTriageCard = false;
            }
        }
        onExited: function (exitCode) {
            if (exitCode !== 0)
                root.loadingTriageCard = false;
        }
    }

    function fetchTriageCard(messageId, forceRefresh = false) {
        if (!messageId) {
            root.currentTriageMessageId = "";
            root.currentTriageCard = null;
            root.loadingTriageCard = false;
            return;
        }
        root.currentTriageMessageId = messageId;
        if (!forceRefresh && root._triageCardCache[messageId]) {
            root.currentTriageCard = root._triageCardCache[messageId];
            root.loadingTriageCard = false;
            if (root.currentTriageCard.enrichment && !root.currentTriageCard._enriched) {
                root.enrichTriageCard(root.currentTriageCard);
            }
            return;
        }
        root.loadingTriageCard = true;
        const bestToken = _getBestToken();
        let cmd = ProcUtils.pdeath(["python3", Directories.scriptPath + "/email/triage_parser.py", "fetch", bestToken, messageId]);
        if (forceRefresh)
            cmd.push("--no-cache");
        triageCardFetcher.running = false;
        triageCardFetcher.command = cmd;
        triageCardFetcher.running = true;
    }

    Process {
        id: triageEnricher
        property string targetMessageId: ""
        command: ["echo", ""]
        stdout: StdioCollector {
            onStreamFinished: {
                try {
                    const res = JSON.parse(text);
                    if (res.ok && res.enriched && res.data && root.currentTriageCard && root.currentTriageCard.messageId === triageEnricher.targetMessageId) {
                        let merged = JSON.parse(JSON.stringify(root.currentTriageCard));
                        merged._enriched = true;
                        const d = res.data;
                        if (res.type === "github_pr") {
                            if (d.title) merged.title = d.title;
                            if (d.author) merged.payload.author = d.author;
                            merged.payload.additions = d.additions;
                            merged.payload.deletions = d.deletions;
                            merged.payload.changedFiles = d.changedFiles;
                            merged.payload.commits = d.commits;
                            merged.payload.baseBranch = d.baseBranch;
                            merged.payload.headBranch = d.headBranch;
                            merged.payload.ciState = d.ciState;
                            if (d.prUrl) merged.payload.prUrl = d.prUrl;
                            merged.payload.reviewDecision = d.reviewDecision;
                            merged.payload.ghAuthenticated = true;
                        } else if (res.type === "github_comment") {
                            merged.payload.ghAuthenticated = Boolean(d.ghAuthenticated);
                        } else if (res.type === "calendar_day") {
                            merged.payload.timelineEvents = d.timelineEvents || [];
                            merged.payload.clashes = d.clashes || [];
                        }
                        root.currentTriageCard = merged;
                        root._triageCardCache[merged.messageId] = merged;
                    }
                } catch (e) {
                    console.warn("[EmailTriage] enrich parse error:", e);
                }
                root.enrichingTriageCard = false;
            }
        }
        onExited: function (exitCode) {
            if (exitCode !== 0)
                root.enrichingTriageCard = false;
        }
    }

    function enrichTriageCard(card) {
        if (!card || !card.enrichment)
            return;
        const enr = card.enrichment;
        let args = null;
        if (enr.type === "github_pr" && enr.repo && enr.prNumber) {
            args = ["python3", Directories.scriptPath + "/email/triage_enrich.py", "github_pr", enr.repo, String(enr.prNumber)];
        } else if (enr.type === "github_comment" && enr.repo && enr.prNumber) {
            args = ["python3", Directories.scriptPath + "/email/triage_enrich.py", "github_comment", enr.repo, String(enr.prNumber)];
        } else if (enr.type === "calendar_day" && enr.isoDate && enr.startTime && enr.endTime) {
            args = ["python3", Directories.scriptPath + "/email/triage_enrich.py", "calendar_day", enr.isoDate, enr.startTime, enr.endTime, enr.title || ""];
        }
        if (!args)
            return;
        root.enrichingTriageCard = true;
        triageEnricher.targetMessageId = card.messageId;
        triageEnricher.running = false;
        triageEnricher.command = ProcUtils.pdeath(args);
        triageEnricher.running = true;
    }

    Process {
        id: triageActionProc
        command: ["echo", ""]
        stdout: StdioCollector {
            onStreamFinished: {
                let ok = false;
                let msg = "";
                try {
                    const res = JSON.parse(text);
                    ok = Boolean(res.ok);
                    msg = res.message || res.error || "";
                    if (res.state) {
                        root.triageState = res.state;
                        root.triageStateVersion++;
                    }
                } catch (e) {
                    msg = String(e);
                }
                root.triageActionResult(root._pendingTriageActionId, ok, msg);
            }
        }
        onExited: function (exitCode) {
            if (exitCode !== 0 && root._pendingTriageActionId !== "") {
                // Error already emitted by stdout if JSON printed; fallback handled cleanly
            }
        }
    }

    function _runTriageActionCmd(actionId, argv) {
        root._pendingTriageActionId = actionId;
        triageActionProc.running = false;
        triageActionProc.command = ProcUtils.pdeath(argv);
        triageActionProc.running = true;
    }

    function snoozeMessage(messageId, minutes = 180) {
        if (!messageId) return;
        _runTriageActionCmd("snooze", ["python3", Directories.scriptPath + "/email/triage_action.py", "snooze", messageId, String(minutes)]);
    }

    function unsnoozeMessage(messageId) {
        if (!messageId) return;
        _runTriageActionCmd("unsnooze", ["python3", Directories.scriptPath + "/email/triage_action.py", "unsnooze", messageId]);
    }

    function markBillPaid(messageId) {
        if (!messageId) return;
        _runTriageActionCmd("mark_paid", ["python3", Directories.scriptPath + "/email/triage_action.py", "mark-paid", messageId]);
        root.markAsRead(messageId);
    }

    function runTriageAction(action, extraText = "") {
        if (!action) return;
        const h = action.handler || "";
        const card = root.currentTriageCard;
        const msgId = card ? card.messageId : "";

        if (h === "mark_read") {
            if (msgId) root.markAsRead(msgId);
            root.triageActionResult(action.id || "mark_read", true, "Marked as read");
        } else if (h === "open_url" && action.url) {
            _runTriageActionCmd(action.id || "open_url", ["python3", Directories.scriptPath + "/email/triage_action.py", "open-url", action.url]);
        } else if (h === "open_url_and_read" && action.url) {
            if (msgId) root.markAsRead(msgId);
            _runTriageActionCmd(action.id || "open_url_and_read", ["python3", Directories.scriptPath + "/email/triage_action.py", "open-url", action.url]);
        } else if (h === "copy_text" && action.copyText) {
            _runTriageActionCmd(action.id || "copy_text", ["python3", Directories.scriptPath + "/email/triage_action.py", "copy", action.copyText]);
        } else if (h === "mark_paid") {
            root.markBillPaid(msgId);
        } else if (h === "gh_approve" && action.repo && action.prNumber) {
            _runTriageActionCmd(action.id || "gh_approve", ["python3", Directories.scriptPath + "/email/triage_action.py", "gh-approve", action.repo, String(action.prNumber)]);
        } else if (h === "gh_react" && action.repo && action.prNumber) {
            _runTriageActionCmd(action.id || "gh_react", ["python3", Directories.scriptPath + "/email/triage_action.py", "gh-react", action.repo, String(action.prNumber), action.reaction || "+1"]);
        } else if (h === "gh_comment" && extraText.trim().length > 0) {
            if (action.repo && action.prNumber && (!card || !card.payload || card.payload.ghAuthenticated !== false)) {
                _runTriageActionCmd("gh_comment", ["python3", Directories.scriptPath + "/email/triage_action.py", "gh-comment", action.repo, String(action.prNumber), extraText.trim()]);
            } else if (card && card.payload && card.payload.replyTo) {
                root.sendEmail(card.payload.replyTo, "Re: " + (card.title || ""), extraText.trim(), [], card.threadId || "", card.payload.inReplyTo || "");
                root.triageActionResult("gh_comment", true, "Reply sent via email");
            } else {
                root.triageActionResult("gh_comment", false, "No reply target available");
            }
        }
    }
}
