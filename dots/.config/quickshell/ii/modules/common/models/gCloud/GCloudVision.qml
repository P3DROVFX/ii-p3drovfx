pragma ComponentBehavior: Bound
import QtQuick
import Quickshell
import qs.modules.common.functions
import qs.modules.common.utils
import qs.services
import qs.modules.common
import ".."

GCloudApi {
    id: root

    readonly property string tempDir: FileUtils.trimFileProtocol(Directories.screenshotTemp)
    readonly property string imageBase64FilePath: `${tempDir}/vision_base64.txt`
    readonly property string payloadFilePath: `${tempDir}/vision_payload.json`
    property string uploadEndpoint: "https://uguu.se/upload"

    property bool tokenReady: GoogleCloud.tokenReady
    property bool onlineImageReady: false
    readonly property bool preparationReady: tokenReady && onlineImageReady

    function annotateImage(imageUri: string) {
        resetState();
        root.state = GCloudApi.State.Preparing;
        root.onlineImageReady = false
        GoogleCloud.load();

        var seq = []; // command sequence

        const niceFilePath = StringUtils.shellSingleQuoteEscape(FileUtils.trimFileProtocol(imageUri))
        const niceTempDir = StringUtils.shellSingleQuoteEscape(tempDir)
        const niceBase64Path = StringUtils.shellSingleQuoteEscape(imageBase64FilePath)
        seq = [ //
            ["bash", "-c", `mkdir -p '${niceTempDir}' && base64 '${niceFilePath}' -w 0 > '${niceBase64Path}' && [ -s '${niceBase64Path}' ] && echo ok`], //
            (out) => { //
                if (String(out ?? "").trim() !== "ok") {
                    root.state = GCloudApi.State.Error;
                    root.errorMessage = Translation.tr("Failed to capture screen image");
                    root.error(root.errorMessage);
                    return;
                }
                root.onlineImageReady = true; //
            }
        ]

        // Execute the base64 conversion & load the token
        prepMultiproc.runSequence(seq);
    }

    onPreparationReadyChanged: {
        if (!preparationReady) return;
        if (GoogleCloud.tokenError || GoogleCloud.keyError || !GoogleCloud.token || !GoogleCloud.projectId) {
            root.state = GCloudApi.State.Error;
            root.error(Translation.tr("Set your Google Cloud service account key"));
            return;
        }
        root.state = GCloudApi.State.Processing;
        var seq = []; // command sequence

        const niceBase64Path = StringUtils.shellSingleQuoteEscape(imageBase64FilePath);
        const nicePayloadPath = StringUtils.shellSingleQuoteEscape(payloadFilePath);

        // Construct the JSON payload using jq to read from the base64 file
        seq.push([
            "bash", "-c",
            `jq -n --rawfile content '${niceBase64Path}' \
'{"requests": [{"image": {"content": $content}, "features": [{"type": "DOCUMENT_TEXT_DETECTION"}]}]}' \
> '${nicePayloadPath}'`
        ]);

        seq.push([
            "bash", "-c",
            `curl -s -X POST \
-H "Authorization: Bearer ${StringUtils.shellSingleQuoteEscape(GoogleCloud.token)}" \
-H "x-goog-user-project: ${StringUtils.shellSingleQuoteEscape(GoogleCloud.projectId)}" \
-H "Content-Type: application/json" \
https://vision.googleapis.com/v1/images:annotate \
-d @'${nicePayloadPath}'`
        ]);

        seq.push((out) => {
            root.handleApiOutput(out);
        });

        lookMultiproc.runSequence(seq);
    }

    MultiTurnProcess {
        id: prepMultiproc
    }

    MultiTurnProcess {
        id: lookMultiproc
    }
}