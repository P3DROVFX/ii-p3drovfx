pragma ComponentBehavior: Bound
import QtQuick
import qs.modules.common.functions
import qs.modules.common.utils
import qs.services
import ".."

GCloudApi {
    id: root

    property list<string> pendingStrings
    property bool setupReady: false
    readonly property bool preparationReady: GoogleCloud.tokenReady && setupReady

    property string targetLang: ""

    function translateStrings(strings: list<string>, overrideLang) {
        resetState();
        GoogleCloud.load();
        root.setupReady = false;
        root.pendingStrings = strings;
        if (!strings || strings.length === 0) {
            root.outputData = { translations: [] };
            root.state = GCloudApi.State.Done;
            root.finished();
            return;
        }
        if (overrideLang && overrideLang.length > 0) {
            root.targetLang = String(overrideLang).replace(/_/g, "-");
        } else {
            root.targetLang = String(Translation.languageCode || "en").replace(/_/g, "-");
        }
        root.state = GCloudApi.State.Preparing;
        root.setupReady = true;
    }

    onPreparationReadyChanged: {
        if (!preparationReady) return;
        if (GoogleCloud.tokenError || GoogleCloud.keyError || !GoogleCloud.token || !GoogleCloud.projectId) {
            root.state = GCloudApi.State.Error;
            root.error(Translation.tr("Set your Google Cloud service account key"));
            return;
        }
        root.state = GCloudApi.State.Processing;

        const payload = {
            "targetLanguageCode": root.targetLang,
            "contents": root.pendingStrings,
            "mimeType": "text/plain"
        };

        var seq = [];
        seq.push(() => {
            multiproc.environment = ({
                "GCLOUD_TRANSLATE_PAYLOAD": JSON.stringify(payload)
            });
            multiproc.command = [
                "bash", "-c",
                `printf '%s' "$GCLOUD_TRANSLATE_PAYLOAD" | curl -sL -X POST \
-H "Authorization: Bearer ${StringUtils.shellSingleQuoteEscape(GoogleCloud.token)}" \
-H "x-goog-user-project: ${StringUtils.shellSingleQuoteEscape(GoogleCloud.projectId)}" \
-H "Content-Type: application/json" \
--data-binary @- \
"https://translation.googleapis.com/v3/projects/${StringUtils.shellSingleQuoteEscape(GoogleCloud.projectId)}:translateText"`
            ];
        });
        seq.push([]);

        seq.push(((out) => {
            root.handleApiOutput(out);
        }));

        multiproc.runSequence(seq);
    }

    MultiTurnProcess {
        id: multiproc
    }
}