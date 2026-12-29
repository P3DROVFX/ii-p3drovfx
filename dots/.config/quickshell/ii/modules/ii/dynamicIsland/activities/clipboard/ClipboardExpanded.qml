pragma ComponentBehavior: Bound

import QtQuick
import Quickshell
import Quickshell.Io
import Quickshell.Widgets
import qs.services
import qs.modules.common
import qs.modules.common.functions
import qs.modules.common.widgets
import qs.modules.ii.dock.utilities
import qs.modules.ii.sidebarPolicies.translator
import qs.modules.ii.dynamicIsland.core
import qs.modules.ii.dynamicIsland.activities.parts
import "../../core/ClipboardKinds.js" as Kinds

/**
 * What was just copied, and what one does with a thing like it: a link opens or becomes a
 * code for the phone, a colour is said in the other notations, a picture is edited or read,
 * a text is translated. One strong button, two or three quieter ones, and the pin.
 *
 * The code and the translation are pages of the same card: it grows, and comes back.
 */
Item {
    id: root

    readonly property var source: IslandPolicy.sourceFor(root.parent, "clipboard")
    readonly property string payload: String(root.source?.payload ?? "")
    /** Kept through the fold: the source lets go of it first. */
    property string entry: ""
    onPayloadChanged: root.take()
    Component.onCompleted: root.take()
    function take() {
        if (root.payload === "" || root.payload === root.entry)
            return;
        root.entry = root.payload;
        root.page = "";
        root.full = "";
        root.said = "";
        if (root.about.kind !== "image" && root.about.id !== "") {
            whole.command = [Cliphist.cliphistBinary, "decode", root.about.id];
            whole.running = true;
        }
    }

    readonly property var about: Kinds.describe(root.entry, Cliphist.classifyEntry(root.entry), Cliphist.entryIsImage(root.entry))
    readonly property string kind: root.about.kind
    /** The list only has the first hundred characters of it. */
    property string full: ""
    readonly property string text: root.full !== "" ? root.full : root.about.text
    readonly property color swatch: root.kind === "color" ? root.about.color : "transparent"
    readonly property bool pinned: Cliphist.isPinned(root.entry)
    /** "", "code" or "translation". */
    property string page: ""
    /** What a button just did, in place of the title for a moment. */
    property string said: ""
    function say(text) {
        root.said = text;
        quiet.restart();
    }
    Timer {
        id: quiet
        interval: 2200
        onTriggered: root.said = ""
    }
    Process {
        id: whole
        stdout: StdioCollector {
            onStreamFinished: root.full = this.text.trim()
        }
    }

    readonly property string title: root.said !== "" ? root.said
        : root.kind === "link" ? Translation.tr("Link") : root.kind === "color" ? Translation.tr("Color")
        : root.kind === "email" ? Translation.tr("Email") : root.kind === "phone" ? Translation.tr("Phone number")
        : root.kind === "file" ? Translation.tr("File") : root.kind === "image" ? Translation.tr("Image")
        : root.source?.fromPhone ? Translation.tr("Copied from phone") : Translation.tr("Copied!")

    // ── What there is to do with it ──────────────────────────────────────────
    /** Copying from here is not another thing to announce. */
    function copy(text) {
        Cliphist.markInternalCopy();
        Quickshell.clipboardText = text;
    }
    function path() {
        const text = root.text.replace(/\/+$/, "") || "/";
        return text.startsWith("~/") ? FileUtils.trimFileProtocol(Directories.home) + text.slice(1) : text;
    }
    function decodeTo(target, then) {
        const file = StringUtils.shellSingleQuoteEscape(target);
        const folder = StringUtils.shellSingleQuoteEscape(target.slice(0, target.lastIndexOf("/")));
        Quickshell.execDetached(["bash", "-c", `mkdir -p '${folder}' && ${Cliphist.cliphistBinary} decode ${Number(root.about.id)} > '${file}' ${then}`]);
    }
    function shelve(path) {
        FileShelf.add([path]);
        root.say(Translation.tr("On the shelf"));
    }
    Process {
        id: saver
        property string target: ""
        onExited: exitCode => {
            if (exitCode === 0)
                root.shelve(saver.target);
        }
    }
    function imagePath() {
        return `${FileUtils.trimFileProtocol(Directories.pictures)}/Screenshots/clipboard-${Qt.formatDateTime(new Date(), "yyyyMMdd-hhmmss")}.${root.about.extension}`;
    }
    function run(action) {
        switch (action) {
        case "open":
            if (root.kind === "file")
                Quickshell.execDetached(["xdg-open", root.path()]);
            else
                Qt.openUrlExternally(root.kind === "email" ? "mailto:" + root.text
                    : root.kind === "phone" ? "tel:" + root.text.replace(/[^\d+]/g, "") : root.text);
            root.source?.dismiss();
            break;
        case "folder": {
            const path = root.path();
            Quickshell.execDetached(["xdg-open", path.slice(0, path.lastIndexOf("/")) || "/"]);
            root.source?.dismiss();
            break;
        }
        case "shelf":
            if (root.kind === "image") {
                // The shelf looks at what it is given: the picture has to be there first.
                saver.target = root.imagePath();
                const folder = saver.target.slice(0, saver.target.lastIndexOf("/"));
                saver.command = ["bash", "-c", 'mkdir -p "$1" && "$2" decode "$3" > "$4"', "save", folder, Cliphist.cliphistBinary, root.about.id, saver.target];
                saver.running = true;
            } else {
                root.shelve(root.path());
            }
            break;
        case "edit": {
            const target = root.imagePath();
            root.decodeTo(target, `&& exec swappy -f '${StringUtils.shellSingleQuoteEscape(target)}'`);
            root.source?.dismiss();
            break;
        }
        case "read": {
            const target = `${Directories.screenshotTemp}/island-ocr-${Date.now()}.png`;
            const file = StringUtils.shellSingleQuoteEscape(target);
            root.decodeTo(target, `&& langs=$(tesseract --list-langs 2>/dev/null | sed 1d | paste -sd+ -) && tesseract '${file}' stdout -l "\${langs:-eng}" 2>/dev/null | wl-copy; rm -f '${file}'`);
            root.say(Translation.tr("Reading the text…"));
            break;
        }
        case "search":
            Qt.openUrlExternally(Config.options.search.engineBaseUrl + encodeURIComponent(root.text.slice(0, 500)));
            root.source?.dismiss();
            break;
        case "prompter":
            Teleprompter.start(root.text);
            root.source?.dismiss();
            break;
        case "pin":
            if (root.pinned)
                Cliphist.unpin(root.entry);
            else
                Cliphist.pin(root.entry);
            break;
        case "copyCode":
            Cliphist.markInternalCopy();
            QrCode.copyImage(code.item.matrix);
            root.page = "";
            root.say(Translation.tr("Copied!"));
            break;
        case "copyTranslation":
            root.copy(translation.item.session.translation);
            root.page = "";
            root.say(Translation.tr("Copied!"));
            break;
        default:
            root.page = action;
        }
    }

    readonly property var primary: root.page === "code" ? { action: "copyCode", icon: "content_copy", label: Translation.tr("Copy") }
        : root.page === "translation" ? { action: "copyTranslation", icon: "content_copy", label: Translation.tr("Copy") }
        : root.kind === "link" || root.kind === "file" ? { action: "open", icon: "open_in_new", label: Translation.tr("Open") }
        : root.kind === "email" ? { action: "open", icon: "mail", label: Translation.tr("Write") }
        : root.kind === "phone" ? { action: "open", icon: "call", label: Translation.tr("Call") }
        : root.kind === "image" ? { action: "edit", icon: "draw", label: Translation.tr("Edit") }
        : { action: "translation", icon: "translate", label: Translation.tr("Translate") }
    /** A code holds a couple of kilobytes, and nobody scans one that full. */
    readonly property bool codeable: root.text.length > 0 && root.text.length <= 600
    readonly property var secondary: {
        if (root.page !== "")
            return [{ action: "", icon: "arrow_back", label: Translation.tr("Back") }];
        const list = [];
        if (root.kind === "file")
            list.push({ action: "folder", icon: "folder_open", label: Translation.tr("Show in folder") });
        if (root.kind === "image")
            list.push({ action: "read", icon: "text_fields", label: Translation.tr("Copy the text in it") });
        if (root.kind === "image" || root.kind === "file")
            list.push({ action: "shelf", icon: "shelves", label: Translation.tr("Leave on the shelf") });
        if (root.kind === "text")
            list.push({ action: "search", icon: "search", label: Translation.tr("Search the web") });
        if (root.kind === "text" && Teleprompter.available)
            list.push({ action: "prompter", icon: "subtitles", label: Translation.tr("Read with Teleprompter") });
        if ((root.kind === "text" || root.kind === "link" || root.kind === "phone") && root.codeable)
            list.push({ action: "code", icon: "qr_code_2", label: Translation.tr("Show as QR code") });
        return list;
    }

    // ── Geometry: declared, so the box answers to the content and not to the card ──
    readonly property real margin: 22
    readonly property real inner: root.preferredExpandedWidth - 2 * root.margin
    readonly property real headHeight: 76
    readonly property real codeSize: 208
    readonly property real bodyHeight: root.page === "code" ? root.codeSize
        : root.page === "translation" ? Math.max(root.headHeight, translation.item?.wantedHeight ?? 0) : root.headHeight
    readonly property real preferredExpandedWidth: 400
    readonly property real preferredExpandedRadius: Math.round(1.4 * Appearance.rounding.large)
    readonly property real preferredExpandedHeight: root.margin + root.bodyHeight + 18 + 52 + root.margin
    implicitHeight: root.preferredExpandedHeight
    readonly property var heroItems: root.page === "" ? [tile] : []

    // ── What it is ───────────────────────────────────────────────────────────
    Item {
        id: head
        x: root.margin
        y: root.margin
        width: root.inner
        height: root.headHeight
        opacity: root.page === "" ? 1 : 0
        visible: opacity > 0
        enabled: root.page === ""
        Behavior on opacity {
            animation: Appearance.animation.elementMoveFast.numberAnimation.createObject(head)
        }

        Item {
            id: tile
            width: root.headHeight
            height: root.headHeight
            readonly property bool hovered: tileHover.hovered
            HoverHandler {
                id: tileHover
            }

            MaterialShape {
                anchors.fill: parent
                implicitSize: parent.width
                visible: root.kind !== "image"
                shape: tile.hovered ? MaterialShape.Shape.Cookie12Sided
                    : root.kind === "color" ? MaterialShape.Shape.Cookie9Sided : MaterialShape.Shape.Slanted
                color: root.kind === "color" ? root.swatch : Appearance.colors.colPrimaryContainer
            }
            Loader {
                anchors.centerIn: parent
                active: root.kind === "link"
                sourceComponent: SiteIcon {
                    width: 44
                    height: 44
                    url: root.text
                    iconScale: 0.72
                    colPlate: Appearance.m3colors.m3surfaceContainerLowest
                }
            }
            MaterialSymbol {
                anchors.centerIn: parent
                visible: root.kind !== "link" && root.kind !== "image" && root.kind !== "color"
                text: root.about.symbol
                fill: 1
                iconSize: 38
                color: Appearance.colors.colOnPrimaryContainer
            }
            Loader {
                anchors.centerIn: parent
                active: root.kind === "image"
                sourceComponent: ClippingRectangle {
                    width: root.headHeight
                    height: root.headHeight
                    radius: Appearance.rounding.large
                    color: Appearance.colors.colSurfaceContainerHighest
                    // Until the picture is there, and when it cannot be read at all.
                    MaterialSymbol {
                        anchors.centerIn: parent
                        visible: !picture.ready
                        text: "photo"
                        fill: 1
                        iconSize: 38
                        color: Appearance.colors.colOnSurfaceVariant
                    }
                    // Its shorter side fills the tile; the rest is cut.
                    CliphistImage {
                        id: picture
                        anchors.centerIn: parent
                        width: implicitWidth
                        height: implicitHeight
                        entry: root.entry
                        maxWidth: picture.imageWidth > picture.imageHeight ? 100000 : root.headHeight
                        maxHeight: picture.imageWidth > picture.imageHeight ? root.headHeight : 100000
                        radius: 0
                        color: "transparent"
                    }
                }
            }
        }
        Column {
            anchors.verticalCenter: tile.verticalCenter
            x: tile.width + 18
            width: parent.width - x - pin.width - 10
            spacing: 2
            CardTitle {
                width: parent.width
                text: root.title
                color: root.said !== "" ? Appearance.colors.colPrimary : Appearance.colors.colSubtext
            }
            StyledText {
                width: parent.width
                text: root.kind === "text" ? root.text.slice(0, 200).replace(/\s+/g, " ") : root.kind === "link" ? root.text.replace(/^https?:\/\/(www\.)?/, "")
                    : root.kind === "image" ? root.about.preview : root.text
                textFormat: Text.PlainText
                wrapMode: Text.Wrap
                maximumLineCount: root.big ? 1 : 2
                elide: Text.ElideRight
                font.family: root.big ? Appearance.font.family.title : Appearance.font.family.main
                font.pixelSize: root.big ? 28 : Appearance.font.pixelSize.large
                font.variableAxes: root.big ? ({ "wght": 760, "wdth": 104, "ROND": 100 })
                    : Object.assign({}, Appearance.font.variableAxes.main, { wght: 560 })
                fontSizeMode: root.big ? Text.HorizontalFit : Text.FixedSize
                minimumPixelSize: 16
                color: Appearance.colors.colOnLayer0
            }
        }
        TrayChip {
            id: pin
            anchors.right: parent.right
            symbol: "keep"
            toggled: root.pinned
            Accessible.name: root.pinned ? Translation.tr("Unpin") : Translation.tr("Keep in the clipboard")
            onClicked: root.run("pin")
            StyledToolTip {
                text: pin.Accessible.name
            }
        }
    }
    /** Short enough to be read as a number is: the card's big line. */
    readonly property bool big: root.kind === "color" || root.kind === "phone" || root.kind === "image"

    // ── As a code ────────────────────────────────────────────────────────────
    Loader {
        id: code
        active: root.page === "code"
        x: (root.preferredExpandedWidth - root.codeSize) / 2
        y: root.margin
        sourceComponent: StyledQrCode {
            implicitSize: root.codeSize
            radius: Appearance.rounding.large
            matrix: QrCode.encode(root.text)
        }
    }

    // ── In another language ──────────────────────────────────────────────────
    Loader {
        id: translation
        active: root.page === "translation"
        x: root.margin
        y: root.margin
        width: root.inner
        sourceComponent: Item {
            id: result
            readonly property alias session: translator
            readonly property bool failed: translator.error !== ""
            readonly property real wantedHeight: Math.min(200, language.height + 6 + answer.implicitHeight)
            height: root.bodyHeight

            TranslatorSession {
                id: translator
                text: root.text.slice(0, 4000)
                // Already in that language: into the reader's own, then.
                onDetectedChanged: {
                    const base = code => String(code).split(/[-_]/)[0].toLowerCase();
                    if (translator.detected === "" || base(translator.detected) !== base(translator.targetCode))
                        return;
                    const other = [TranslatorService.hostLanguage, Qt.locale().name.replace("_", "-")]
                        .find(code => /^[a-z]{2}/.test(code) && base(code) !== base(translator.detected));
                    if (other)
                        translator.target = other;
                }
                Component.onCompleted: TranslatorService.ensureLanguages()
            }
            CardTitle {
                id: language
                width: parent.width
                text: (translator.detected !== "" ? TranslatorService.displayName(translator.detected) + "  →  " : "")
                    + TranslatorService.displayName(translator.target)
            }
            StyledFlickable {
                y: language.height + 6
                width: parent.width
                height: parent.height - y
                contentHeight: answer.implicitHeight
                clip: true
                interactive: contentHeight > height
                StyledText {
                    id: answer
                    width: parent.width
                    text: result.failed ? Translation.tr("Could not translate this") : translator.translation !== "" ? translator.translation
                        : Translation.tr("Translating…")
                    textFormat: Text.PlainText
                    wrapMode: Text.Wrap
                    font.pixelSize: Appearance.font.pixelSize.large
                    font.variableAxes: Object.assign({}, Appearance.font.variableAxes.main, { wght: 560 })
                    color: result.failed ? Appearance.m3colors.m3error
                        : translator.translation !== "" ? Appearance.colors.colOnLayer0 : Appearance.colors.colSubtext
                }
            }
        }
    }

    // ── The buttons ──────────────────────────────────────────────────────────
    NeuralGroup {
        x: root.margin
        y: root.preferredExpandedHeight - root.margin - 52
        width: root.inner
        height: 52

        // A colour has no one thing to do with it: its other names are the buttons.
        Row {
            visible: root.kind === "color"
            spacing: 8
            Repeater {
                model: root.kind === "color" ? Kinds.notations(root.swatch.r, root.swatch.g, root.swatch.b, root.swatch.a) : []
                delegate: NeuralButton {
                    id: notation
                    required property var modelData
                    width: (root.inner - 16) / 3
                    height: 52
                    minimumWidth: 0
                    horizontalPadding: 0
                    materialIcon: "content_copy"
                    iconSize: 20
                    mainText: notation.modelData.label
                    textSize: Appearance.font.pixelSize.normal
                    onClicked: {
                        root.copy(notation.modelData.value);
                        root.say(notation.modelData.value);
                    }
                    StyledToolTip {
                        text: notation.modelData.value
                    }
                }
            }
        }
        Row {
            visible: root.kind !== "color"
            spacing: 8
            Repeater {
                id: quiets
                model: root.secondary
                delegate: IconAction {
                    required property var modelData
                    materialIcon: modelData.icon
                    hint: modelData.label
                    onClicked: root.run(modelData.action)
                }
            }
            NeuralButton {
                width: root.inner - quiets.count * 60
                height: 52
                minimumWidth: 0
                horizontalPadding: 0
                tone: NeuralButton.Tone.Primary
                enabled: root.page !== "translation" || (translation.item?.session.translation ?? "") !== ""
                materialIcon: root.primary.icon
                iconSize: 24
                mainText: root.primary.label
                textWidth: 112
                textSize: Appearance.font.pixelSize.large
                onClicked: root.run(root.primary.action)
            }
        }
    }
}
