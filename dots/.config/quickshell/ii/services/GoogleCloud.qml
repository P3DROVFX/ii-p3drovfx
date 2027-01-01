pragma Singleton
pragma ComponentBehavior: Bound
import QtQuick
import Quickshell
import qs.modules.common.functions
import qs.modules.common.utils

Singleton {
    id: root

    property var keyContent: ({})
    property string keyProjectId: keyContent?.project_id ?? ""
    property bool keyError: false
    property bool keyReady: false
    property string token: ""
    property date tokenExpiry: new Date(0)
    property bool tokenError: false
    property bool tokenReady: false
    readonly property string projectId: keyProjectId

    readonly property bool loaded: keyReady && tokenReady

    readonly property string tokenForKeyScriptPath: FileUtils.trimFileProtocol(Quickshell.shellPath("services/gCloud/token-from-key-venv.sh"))

    function load() {
        // Init load will be handled by Component.onCompleted
        if (!tokenReady) return;
        const expiryMs = root.tokenExpiry ? root.tokenExpiry.getTime() : NaN;
        const expired = !isFinite(expiryMs) || Date.now() >= expiryMs;
        // Reload if expired, missing token, or previous attempt failed
        if (root.tokenError || root.keyError || root.token.length === 0 || expired) {
            root.tokenReady = false;
            root.keyReady = false;
            loadKeyIfPossible();
        }
    }

    function unready() {
        root.keyReady = false;
        root.tokenReady = false;
        root.keyError = false;
        root.tokenError = false;
    }

    function setKeyJson(str: string): bool {
        try {
            var keyData = JSON.parse(str)
            root.unready();
            KeyringStorage.setNestedField(["googleCloud", "serviceAccountKey"], keyData);
            return true;
        } catch(e) {
            return false;
        }
    }

    function getToken() {
        if (root.keyError) {
            root.tokenError = true;
            root.tokenReady = true;
            return;
        }
        const script = StringUtils.shellSingleQuoteEscape(tokenForKeyScriptPath);
        tokenProc.runSequence([(() => { // prep token fetcher
                // Reassign the whole environment map: mutating a property on
                // Process.environment modifies a transient JS copy and is lost.
                tokenProc.environment = ({
                    "SERVICE_KEY_CONTENT": JSON.stringify(root.keyContent)
                });
                tokenProc.command = [
                    "bash", "-c",
                    `'${script}' "$SERVICE_KEY_CONTENT"`
                ];
            }),
            [], // run token fetcher
            ((out) => {
                try {
                    const data = JSON.parse(out)
                    if (!data?.token)
                        throw new Error("Missing token in response");
                    root.token = data.token
                    // Js wants millis instead of seconds
                    root.tokenExpiry = new Date(data.expiry * 1000)
                    root.tokenError = false;
                } catch(e) {
                    root.token = "";
                    root.tokenError = true;
                    print("[GoogleCloud] Failed to parse token response: " + e + "\n" + out)
                }
                root.tokenReady = true;
            }
            )]);
    }

    function loadKeyIfPossible() {
        if (KeyringStorage.loaded) {
            root.keyContent = KeyringStorage.keyringData?.googleCloud?.serviceAccountKey;
            if (!root.keyContent?.project_id) {
                root.keyError = true;
                root.keyProjectId = "";
            } else {
                root.keyError = false;
                root.keyProjectId = root.keyContent.project_id;
            }
            root.keyReady = true;
            root.getToken();
        } else {
            KeyringStorage.fetchKeyringData();
        }
    }

    Component.onCompleted: {
        loadKeyIfPossible();
    }

    Connections {
        target: KeyringStorage
        function onLoadedChanged() {
            root.loadKeyIfPossible();
        }
        function onDataChanged() {
            root.loadKeyIfPossible();
        }
    }

    MultiTurnProcess {
        id: tokenProc
    }
}
