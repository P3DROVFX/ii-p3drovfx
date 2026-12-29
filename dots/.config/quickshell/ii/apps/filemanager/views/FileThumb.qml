pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Layouts
import QtQuick.Shapes
import Quickshell.Widgets
import qs.services
import qs.modules.common
import qs.modules.common.functions
import qs.modules.common.widgets
import ".."
import "../FileManagerFormat.js" as Fmt
import "../FileManagerLangs.js" as Langs

/**
 * Material 3 Expressive file thumbnail & procedural kind art (FileTile.tsx:Thumb).
 *
 * Supports all 26 prototype file kinds including 12 SpecialThumbs, 60+ language
 * and design brand SVG logos (via zero-Canvas QtQuick.Shapes), and fast
 * disk-cached quantized thumbnails for images, videos and the cover art of audio files.
 */
ClippingRectangle {
    id: root

    property var item: ({})
    property int thumbBucket: 256
    property bool big: false
    property bool dimmed: false
    property bool listMode: false

    readonly property string kind: String(root.item?.kind ?? "text")
    readonly property string fileName: String(root.item?.name ?? "")
    readonly property var hue: FileManagerStyle.hueTokens(Fmt.hueForItem(root.item))
    readonly property int seed: Fmt.hashStr(root.fileName)
    readonly property real minDim: Math.min(root.width, root.height)
    readonly property bool simpleMode: FileManagerStyle.simpleIcons
    // The icon pack's file, while there is no picture of the file itself to show.
    readonly property string packIcon: root.mediaSource.length === 0 ? FileManagerIcons.fileIcon(root.fileName, root.kind) : ""
    readonly property bool packMode: root.packIcon.length > 0
    readonly property bool miniScale: !root.big && root.minDim > 0 && root.minDim < 92
    readonly property real artWidth: root.miniScale ? 104 : root.width
    readonly property real artHeight: root.miniScale ? 104 : root.height
    readonly property var langInfo: (kind === "code" || kind === "markdown") ? Langs.langOf(root.fileName) : null
    readonly property var brandInfo: kind === "design" ? Langs.brandOf(root.fileName) : null
    readonly property bool isImage: kind === "image" && String(root.item?.path ?? "").length > 0
    readonly property bool isVideo: kind === "video" && String(root.item?.path ?? "").length > 0
    readonly property bool isAudio: kind === "audio" && String(root.item?.path ?? "").length > 0
    readonly property bool hasCover: root.isAudio && root.cachedThumb.length > 0
    readonly property bool isSpecial: (
        kind === "markdown" || kind === "rom" || kind === "font" || kind === "model" ||
        kind === "ebook" || kind === "calendar" || kind === "contact" || kind === "database" ||
        kind === "log" || kind === "key" || kind === "subtitle" || kind === "vector"
    )
    readonly property bool isPaper: !root.isImage && !root.isVideo && !root.isSpecial &&
        kind !== "audio" && kind !== "archive" && kind !== "iso" && kind !== "app" && kind !== "design"

    readonly property bool isUsbMediaPath: {
        const p = String(root.item?.path ?? "");
        return p.indexOf("/gvfs/mtp:") >= 0 || p.indexOf("/gvfs/gphoto2:") >= 0 || p.indexOf("/gvfs/afc:") >= 0;
    }

    // Behind a network the original is a download: these tiles wait for their thumbnail.
    readonly property bool isNetworkMedia: (isImage || isVideo || isAudio) && !isUsbMediaPath
        && FileManagerService.isNetworkPath(String(root.item?.path ?? ""))
    readonly property bool wantsThumb: isNetworkMedia && cachedThumb.length === 0
    function askThumb(): void {
        if (root.wantsThumb)
            FileManagerService.requestVisibleThumb(root.item);
    }
    onItemChanged: root.askThumb()
    onWantsThumbChanged: root.askThumb()

    readonly property string cachedThumb: {
        void FileManagerService.thumbRev;
        return (isImage || isVideo || isAudio) ? FileManagerService.thumbFor(root.item?.path ?? "") : "";
    }
    readonly property string mediaSource: {
        if (cachedThumb.length > 0)
            return "file://" + cachedThumb;
        if (isImage && !isUsbMediaPath && !isNetworkMedia)
            return "file://" + String(root.item?.path ?? "");
        return "";
    }

    function fs(smallPx: real, largePx: real): int {
        return Math.round(root.big ? largePx : smallPx);
    }

    color: {
        if (root.isImage || root.hasCover || (root.isVideo && root.cachedThumb.length > 0))
            return FileManagerStyle.colSurfaceHigh;
        if (root.packMode)
            return "transparent";
        if (root.simpleMode)
            return root.hue.container;
        if (root.brandInfo)
            return ColorUtils.mix(root.brandInfo.hex, "#23271f", 0.26);
        if (root.kind === "code" && root.langInfo)
            return ColorUtils.mix(root.langInfo.hex, "#23271f", 0.30);
        return root.hue.container;
    }

    // ── 1. Fast Disk-Cached Image & Video Thumbnail ─────────────────────
    Image {
        id: imgThumb
        anchors.fill: parent
        visible: root.mediaSource.length > 0
        source: root.mediaSource
        fillMode: Image.PreserveAspectCrop
        asynchronous: true
        cache: false
        autoTransform: true
        smooth: true
        mipmap: false
        sourceSize: Qt.size(root.thumbBucket, root.thumbBucket)
        opacity: status === Image.Ready ? 1.0 : 0.0
        Behavior on opacity {
            enabled: !FileManagerStyle.reducedMotion
            NumberAnimation { duration: 90 }
        }
    }

    // Fallback icon while image is decoding
    MaterialSymbol {
        anchors.centerIn: parent
        visible: root.isImage && !root.packMode && imgThumb.status !== Image.Ready
        text: "image"
        iconSize: root.big ? 40 : 28
        fill: 1
        color: FileManagerStyle.colOnSurfaceVariant
        opacity: 0.45
    }

    // ── 2. Video Play Badge (only loaded for videos) ────────────────────
    Loader {
        anchors.fill: parent
        active: root.isVideo && (!(root.simpleMode || root.packMode) || root.cachedThumb.length > 0)
        visible: active
        sourceComponent: compVideoOverlay
    }

    // ── 2b. Simple Material Symbol mode (Settings toggle) ───────────────
    MaterialSymbol {
        anchors.centerIn: parent
        visible: root.simpleMode && !root.packMode && root.mediaSource.length === 0
        text: Fmt.kindInfo(root.kind).icon
        iconSize: Math.max(14, Math.round(root.minDim * 0.52))
        fill: 1
        color: root.hue.onContainer
    }

    // ── 2c. The desktop's icon pack (Settings toggle) ───────────────────
    Loader {
        anchors.centerIn: parent
        width: Math.round(root.minDim * (root.big ? 0.7 : 1))
        height: width
        active: root.packMode
        visible: active
        sourceComponent: PackIcon { source: root.packIcon }
    }

    // ── 3. Lazy-loaded procedural kind art (0 QObjects for images/videos) ─
    Loader {
        anchors.centerIn: parent
        width: root.artWidth
        height: root.artHeight
        scale: root.miniScale ? (root.minDim / 104.0) : 1.0
        transformOrigin: Item.Center
        active: !root.isImage && !root.isVideo && !root.hasCover && !root.simpleMode && !root.packMode
        visible: active
        sourceComponent: {
            switch (root.kind) {
            case "audio":    return compAudio;
            case "archive":  return compArchive;
            case "iso":      return compIso;
            case "app":
            case "design":   return compAppDesign;
            case "markdown": return compMarkdown;
            case "rom":      return compRom;
            case "font":     return compFont;
            case "model":    return compModel;
            case "ebook":    return compEbook;
            case "calendar": return compCalendar;
            case "contact":  return compContact;
            case "database": return compDatabase;
            case "log":      return compLog;
            case "key":      return compKey;
            case "subtitle": return compSubtitle;
            case "vector":   return compVector;
            default:         return compPaper;
            }
        }
    }

    Component {
        id: compVideoOverlay
        Item {
            Rectangle {
                anchors.centerIn: parent
                width: root.big
                    ? 72
                    : (root.miniScale
                        ? Math.max(16, Math.round(Math.min(parent.width, parent.height) * 0.44))
                        : Math.max(36, Math.round(Math.min(parent.width, parent.height) * 0.36)))
                height: width
                radius: Math.round(width * 0.38)
                color: root.cachedThumb.length > 0 ? Qt.rgba(0, 0, 0, 0.50) : Qt.alpha(root.hue.accent, 0.28)

                MaterialSymbol {
                    anchors.centerIn: parent
                    text: "play_arrow"
                    iconSize: Math.max(10, Math.round(parent.width * 0.56))
                    fill: 1
                    color: root.cachedThumb.length > 0 ? "#ffffff" : root.hue.onContainer
                }
            }
        }
    }

    // ── 3. Audio (18 bars) ──────────────────────────────────────────────
    Component {
        id: compAudio
        Item {
            Column {
                anchors.centerIn: parent
                width: Math.round(parent.width * 0.72)
                spacing: Math.max(6, Math.round(parent.height * 0.10))

                MaterialSymbol {
                    anchors.horizontalCenter: parent.horizontalCenter
                    text: "graphic_eq"
                    iconSize: root.big ? 40 : 26
                    fill: 1
                    color: root.hue.onContainer
                }

                Row {
                    anchors.horizontalCenter: parent.horizontalCenter
                    height: Math.max(18, Math.round(root.artHeight * 0.34))
                    spacing: Math.max(1.5, root.artWidth * 0.022)

                    Repeater {
                        model: 18
                        delegate: Rectangle {
                            required property int index
                            readonly property int s: root ? Math.abs(root.seed) : 0
                            readonly property real factor: Math.min(1.0, 0.25 + (((s >>> (index % 16)) & 7) / 7.0) * 0.75 * Math.sin((index / 17.0) * Math.PI) + 0.1)
                            anchors.verticalCenter: parent ? parent.verticalCenter : undefined
                            width: Math.max(2, root.artWidth * 0.026)
                            height: Math.max(4, Math.round((parent ? parent.height : 24) * factor))
                            radius: width / 2
                            color: root.hue.onContainer
                            opacity: 0.75
                        }
                    }
                }
            }
        }
    }

    // ── 4. Archive (zipper track + badge) ───────────────────────────────
    Component {
        id: compArchive
        Item {
            Column {
                anchors.horizontalCenter: parent.horizontalCenter
                anchors.top: parent.top
                anchors.bottom: parent.bottom
                spacing: 5
                opacity: 0.35

                Repeater {
                    model: 14
                    delegate: Rectangle {
                        width: Math.max(6, Math.round(root.artWidth * 0.08))
                        height: 5
                        radius: 2
                        color: root.hue.onContainer
                    }
                }
            }

            Rectangle {
                anchors.centerIn: parent
                width: Math.max(34, Math.round(Math.min(parent.width, parent.height) * (root.listMode ? 0.56 : 0.42)))
                height: width
                radius: Math.round(width * 0.30)
                color: root.hue.onContainer

                MaterialSymbol {
                    anchors.centerIn: parent
                    text: "folder_zip"
                    iconSize: Math.max(20, Math.round(parent.width * (root.listMode ? 0.62 : 0.56)))
                    fill: 1
                    color: root.hue.container
                }
            }
        }
    }

    // ── 5. ISO / Disk Image (prototype concentric disc) ─────────────────
    Component {
        id: compIso
        Item {
            Rectangle {
                anchors.fill: parent
                color: FileManagerStyle.colSurfaceHighest
            }

            Rectangle {
                anchors.centerIn: parent
                width: Math.round(Math.min(parent.width, parent.height) * 0.66)
                height: width
                radius: width / 2
                color: FileManagerStyle.colSecondary

                Rectangle {
                    anchors.fill: parent
                    anchors.margins: Math.round(parent.width * 0.09)
                    radius: width / 2
                    color: "#cad8bf"
                    clip: true

                    Rectangle {
                        anchors.top: parent.top
                        anchors.right: parent.right
                        width: Math.round(parent.width * 0.5)
                        height: Math.round(parent.height * 0.5)
                        topRightRadius: width
                        color: "#dfe9d5"
                    }
                }

                Rectangle {
                    anchors.centerIn: parent
                    width: Math.round(parent.width * 0.34)
                    height: width
                    radius: width / 2
                    color: FileManagerStyle.colSecondaryContainer

                    Rectangle {
                        anchors.centerIn: parent
                        width: Math.round(parent.width * 0.42)
                        height: width
                        radius: width / 2
                        color: FileManagerStyle.colSurfaceHighest
                    }
                }
            }
        }
    }

    // ── 6. App / Design (brand SVG logo for Figma/Blender, or tinted badge) ─
    Component {
        id: compAppDesign
        Item {
            Rectangle {
                anchors.centerIn: parent
                width: Math.round(Math.min(parent.width, parent.height) * (root.listMode ? 0.66 : (root.brandInfo ? 0.50 : 0.48)))
                height: width
                radius: (root.kind === "app" || root.brandInfo) ? Math.round(width * 0.28) : Math.round(width * 0.44)
                color: root.brandInfo ? root.brandInfo.hex : root.hue.accent

                LangSvgIcon {
                    visible: !!root.brandInfo
                    anchors.centerIn: parent
                    svgPath: root.brandInfo ? root.brandInfo.path : ""
                    glyph: root.brandInfo ? (root.brandInfo.glyph || "") : ""
                    color: root.brandInfo ? root.brandInfo.on : "#ffffff"
                    iconSize: Math.round(parent.width * (root.listMode ? 0.60 : 0.52))
                }

                MaterialSymbol {
                    visible: !root.brandInfo
                    anchors.centerIn: parent
                    text: Fmt.kindInfo(root.kind).icon
                    iconSize: Math.max(22, Math.round(parent.width * (root.listMode ? 0.62 : 0.56)))
                    fill: 1
                    color: root.hue.container
                }
            }
        }
    }

    // 7.1 Markdown
    Component {
        id: compMarkdown
        Rectangle {
            color: "#1b1f19"

            Column {
                anchors.fill: parent
                anchors.margins: Math.round(parent.width * 0.13)
                spacing: Math.max(4, Math.round(parent.height * 0.055))

                Row {
                    width: parent.width
                    spacing: Math.max(4, Math.round(parent.width * 0.06))

                    StyledText {
                        id: hashSym
                        text: "#"
                        font.pixelSize: root.fs(18, 30)
                        font.weight: Font.ExtraBold
                        color: FileManagerStyle.colTertiary
                        anchors.verticalCenter: parent.verticalCenter
                    }
                    Rectangle {
                        width: Math.max(12, parent.width - hashSym.implicitWidth - parent.spacing)
                        height: Math.max(6, Math.round(root.artHeight * 0.07))
                        radius: height / 2
                        color: Qt.rgba(0.89, 0.90, 0.85, 0.72)
                        anchors.verticalCenter: parent.verticalCenter
                    }
                }

                Rectangle { width: parent.width * 0.82; height: Math.max(3, Math.round(root.artHeight * 0.036)); radius: height / 2; color: Qt.rgba(0.89, 0.90, 0.85, 0.25) }
                Rectangle { width: parent.width * 0.64; height: Math.max(3, Math.round(root.artHeight * 0.036)); radius: height / 2; color: Qt.rgba(0.89, 0.90, 0.85, 0.25) }
                Rectangle { width: parent.width * 0.74; height: Math.max(3, Math.round(root.artHeight * 0.036)); radius: height / 2; color: Qt.rgba(0.89, 0.90, 0.85, 0.25) }

                Row {
                    width: parent.width
                    spacing: Math.max(4, Math.round(parent.width * 0.05))
                    Rectangle {
                        width: Math.max(7, Math.round(root.artWidth * 0.08))
                        height: width
                        radius: 3
                        color: FileManagerStyle.colPrimary
                        anchors.verticalCenter: parent.verticalCenter
                    }
                    Rectangle {
                        width: parent.width * 0.68
                        height: Math.max(3, Math.round(root.artHeight * 0.036))
                        radius: height / 2
                        color: Qt.rgba(0.89, 0.90, 0.85, 0.25)
                        anchors.verticalCenter: parent.verticalCenter
                    }
                }

                Row {
                    width: parent.width
                    spacing: Math.max(4, Math.round(parent.width * 0.05))
                    Rectangle {
                        width: Math.max(7, Math.round(root.artWidth * 0.08))
                        height: width
                        radius: 3
                        color: Qt.rgba(0.89, 0.90, 0.85, 0.25)
                        anchors.verticalCenter: parent.verticalCenter
                    }
                    Rectangle {
                        width: parent.width * 0.56
                        height: Math.max(3, Math.round(root.artHeight * 0.036))
                        radius: height / 2
                        color: Qt.rgba(0.89, 0.90, 0.85, 0.25)
                        anchors.verticalCenter: parent.verticalCenter
                    }
                }
            }

            LangSvgIcon {
                visible: !!root.langInfo
                anchors.right: parent.right
                anchors.bottom: parent.bottom
                anchors.rightMargin: Math.round(parent.width * (root.listMode ? 0.08 : 0.10))
                anchors.bottomMargin: Math.round(parent.height * (root.listMode ? 0.08 : 0.10))
                svgPath: root.langInfo ? root.langInfo.path : ""
                color: Qt.rgba(0.89, 0.90, 0.85, root.listMode ? 0.90 : 0.72)
                iconSize: Math.max(18, Math.round(parent.width * (root.listMode ? 0.44 : 0.24)))
            }
        }
    }

    // 7.2 Game ROM Cartridge
    Component {
        id: compRom
        Rectangle {
            readonly property var hues: ["violet", "rose", "blue", "tertiary", "amber"]
            readonly property var c: FileManagerStyle.hueTokens(hues[Math.abs(root.seed) % 5])
            readonly property string plat: Fmt.romPlatform(root.fileName)
            readonly property string labelTitle: Fmt.baseName(root.fileName).split(" ").slice(0, 3).join(" ")
            readonly property real minDim: Math.min(width, height)

            color: c.container

            Rectangle {
                anchors.centerIn: parent
                height: Math.round(parent.minDim * 0.76)
                width: Math.round(height / 1.25)
                topLeftRadius: Math.round(width * 0.10)
                topRightRadius: Math.round(width * 0.10)
                bottomLeftRadius: Math.round(width * 0.14)
                bottomRightRadius: Math.round(width * 0.14)
                color: "#d9dcd2"

                // Top cartridge notch
                Rectangle {
                    anchors.top: parent.top
                    anchors.horizontalCenter: parent.horizontalCenter
                    width: Math.round(parent.width * 0.40)
                    height: Math.max(4, Math.round(parent.height * 0.06))
                    bottomLeftRadius: 6
                    bottomRightRadius: 6
                    color: c.container
                }

                // Cover art sticker
                Rectangle {
                    anchors.left: parent.left
                    anchors.right: parent.right
                    anchors.top: parent.top
                    anchors.bottom: platLbl.top
                    anchors.leftMargin: Math.round(parent.width * 0.08)
                    anchors.rightMargin: Math.round(parent.width * 0.08)
                    anchors.topMargin: Math.round(parent.height * 0.14)
                    anchors.bottomMargin: Math.round(parent.height * 0.06)
                    radius: Math.round(width * 0.08)
                    color: c.accent
                    clip: true

                    StyledText {
                        anchors.left: parent.left
                        anchors.right: parent.right
                        anchors.bottom: parent.bottom
                        anchors.margins: Math.round(parent.width * 0.10)
                        text: labelTitle
                        wrapMode: Text.Wrap
                        maximumLineCount: 3
                        elide: Text.ElideRight
                        font.family: FileManagerStyle.fontTitle
                        font.pixelSize: root.fs(9, 16)
                        font.weight: Font.Bold
                        font.variableAxes: FileManagerStyle.axesDisplay
                        lineHeight: 1.0
                        color: c.container
                    }
                }

                StyledText {
                    id: platLbl
                    anchors.horizontalCenter: parent.horizontalCenter
                    anchors.bottom: parent.bottom
                    anchors.bottomMargin: Math.round(parent.height * 0.06)
                    text: plat.toUpperCase()
                    font.pixelSize: root.fs(7, 11)
                    font.weight: Font.Bold
                    font.letterSpacing: 0.6
                    font.variableAxes: FileManagerStyle.axesCondensed
                    color: "#4a4f45"
                }
            }
        }
    }

    // 7.3 Font Specimen
    Component {
        id: compFont
        Rectangle {
            readonly property string fam: Fmt.baseName(root.fileName).split(" ")[0] || "Font"
            color: "#ece8dc"

            StyledText {
                anchors.left: parent.left
                anchors.top: parent.top
                anchors.margins: Math.round(parent.width * 0.12)
                text: "Aa"
                font.family: FileManagerStyle.fontTitle
                font.pixelSize: root.fs(44, 88)
                font.weight: Font.ExtraBold
                font.variableAxes: FileManagerStyle.axesDisplay
                lineHeight: 0.95
                color: "#2a2618"
            }

            RowLayout {
                anchors.left: parent.left
                anchors.right: parent.right
                anchors.bottom: parent.bottom
                anchors.margins: Math.round(parent.width * 0.12)
                spacing: 4

                StyledText {
                    Layout.fillWidth: true
                    text: fam
                    elide: Text.ElideRight
                    font.pixelSize: root.fs(10, 16)
                    font.weight: Font.Bold
                    color: "#2a2618"
                }
                StyledText {
                    text: "Rg Bd It"
                    font.pixelSize: root.fs(9, 13)
                    font.weight: Font.DemiBold
                    font.variableAxes: FileManagerStyle.axesCondensed
                    color: Qt.rgba(0.16, 0.15, 0.09, 0.62)
                }
            }
        }
    }

    // 7.4 3D Model (Isometric cube over perspective grid)
    Component {
        id: compModel
        Rectangle {
            color: FileManagerStyle.colBlueContainer
            clip: true

            // Uniform-aspect horizon grid covering the container
            Shape {
                anchors.centerIn: parent
                width: 100
                height: 100
                preferredRendererType: Shape.CurveRenderer
                scale: Math.max(parent.width, parent.height) / 100.0
                transformOrigin: Item.Center

                ShapePath {
                    strokeColor: Qt.rgba(0.66, 0.78, 1.0, 0.16)
                    strokeWidth: 0.7
                    fillColor: "transparent"
                    PathSvg {
                        path: "M0 70 H100 M0 75 H100 M0 80 H100 M0 85 H100 M0 90 H100 M0 95 H100 M50 70 L0 100 M50 70 L20 100 M50 70 L35 100 M50 70 L50 100 M50 70 L65 100 M50 70 L80 100 M50 70 L100 100"
                    }
                }
            }

            // Strict 1:1 isometric cube
            Shape {
                anchors.centerIn: parent
                width: 100
                height: 100
                preferredRendererType: Shape.CurveRenderer
                scale: Math.min(parent.width, parent.height) / 100.0
                transformOrigin: Item.Center

                // Top face
                ShapePath {
                    strokeWidth: -1
                    fillColor: "#d5e3ff"
                    PathSvg { path: "M50 24 L74 37 L50 50 L26 37 Z" }
                }
                // Left face
                ShapePath {
                    strokeWidth: -1
                    fillColor: "#7da5e8"
                    PathSvg { path: "M26 37 L50 50 L50 77 L26 64 Z" }
                }
                // Right face
                ShapePath {
                    strokeWidth: -1
                    fillColor: "#4a6fae"
                    PathSvg { path: "M74 37 L50 50 L50 77 L74 64 Z" }
                }
                // Edge highlights
                ShapePath {
                    strokeColor: Qt.rgba(0.91, 0.94, 1.0, 0.70)
                    strokeWidth: 0.9
                    fillColor: "transparent"
                    PathSvg { path: "M50 24 L74 37 L74 64 L50 77 L26 64 L26 37 Z M50 50 L50 77 M50 50 L74 37 M50 50 L26 37" }
                }
            }
        }
    }

    // 7.5 E-book Cover
    Component {
        id: compEbook
        Rectangle {
            readonly property var hues: ["tertiary", "amber", "violet", "blue", "primary"]
            readonly property var cover: FileManagerStyle.hueTokens(hues[Math.abs(root.seed) % 5])
            readonly property string bookTitle: Fmt.baseName(root.fileName)
            readonly property string extTag: String(root.item?.ext || "EPUB").toUpperCase()

            color: root.hue.container

            Rectangle {
                anchors.left: parent.left
                anchors.right: parent.right
                anchors.top: parent.top
                anchors.bottom: parent.bottom
                anchors.leftMargin: Math.round(parent.width * 0.10)
                anchors.rightMargin: Math.round(parent.width * 0.10)
                anchors.topMargin: Math.round(parent.height * 0.10)
                topLeftRadius: 8
                topRightRadius: 8
                bottomRightRadius: 8
                bottomLeftRadius: 0
                color: cover.accent
                clip: true

                // Darker left spine
                Rectangle {
                    anchors.left: parent.left
                    anchors.top: parent.top
                    anchors.bottom: parent.bottom
                    width: Math.max(6, Math.round(parent.width * 0.09))
                    color: ColorUtils.mix(cover.accent, "#000000", 0.70)
                }

                Column {
                    anchors.left: parent.left
                    anchors.right: parent.right
                    anchors.top: parent.top
                    anchors.leftMargin: Math.round(parent.width * 0.18)
                    anchors.rightMargin: Math.round(parent.width * 0.10)
                    anchors.topMargin: Math.round(parent.height * 0.12)
                    spacing: Math.round(parent.height * 0.08)

                    StyledText {
                        width: parent.width
                        text: bookTitle
                        wrapMode: Text.Wrap
                        maximumLineCount: 3
                        elide: Text.ElideRight
                        font.family: FileManagerStyle.fontTitle
                        font.pixelSize: root.fs(12, 24)
                        font.weight: Font.Bold
                        font.variableAxes: FileManagerStyle.axesDisplay
                        lineHeight: 1.02
                        color: cover.container
                    }

                    Rectangle {
                        width: parent.width * 0.34
                        height: 3
                        radius: 1.5
                        color: cover.container
                        opacity: 0.6
                    }
                }

                StyledText {
                    anchors.left: parent.left
                    anchors.bottom: parent.bottom
                    anchors.leftMargin: Math.round(parent.width * 0.18)
                    anchors.bottomMargin: Math.round(parent.height * 0.10)
                    text: extTag + " · " + Fmt.fmtSize(root.item?.size ?? 0, 1)
                    font.pixelSize: root.fs(8, 12)
                    font.weight: Font.DemiBold
                    font.variableAxes: FileManagerStyle.axesCondensed
                    color: cover.container
                    opacity: 0.78
                }
            }
        }
    }

    // 7.6 Calendar Tear-Off Card (from real mtimeMs)
    Component {
        id: compCalendar
        Rectangle {
            readonly property var dt: new Date(Number(root.item?.mtimeMs ?? 0) > 0 ? Number(root.item.mtimeMs) : Date.now())
            readonly property var months: ["JAN","FEB","MAR","APR","MAY","JUN","JUL","AUG","SEP","OCT","NOV","DEC"]
            readonly property var days: ["Sunday","Monday","Tuesday","Wednesday","Thursday","Friday","Saturday"]

            color: root.hue.container

            ClippingRectangle {
                readonly property real minDim: Math.min(parent.width, parent.height)
                anchors.centerIn: parent
                width: Math.round(minDim * 0.68)
                height: Math.round(minDim * 0.76)
                radius: Math.round(width * 0.18)
                color: "#f3efe8"

                ColumnLayout {
                    anchors.fill: parent
                    spacing: 0

                    Rectangle {
                        Layout.fillWidth: true
                        Layout.preferredHeight: Math.max(16, Math.round(parent.height * 0.24))
                        color: FileManagerStyle.colRose

                        StyledText {
                            anchors.centerIn: parent
                            text: months[dt.getMonth()]
                            font.pixelSize: root.fs(9, 15)
                            font.weight: Font.Bold
                            font.letterSpacing: 0.6
                            color: FileManagerStyle.colOnRose
                        }
                    }

                    StyledText {
                        Layout.fillWidth: true
                        Layout.fillHeight: true
                        horizontalAlignment: Text.AlignHCenter
                        verticalAlignment: Text.AlignVCenter
                        text: String(dt.getDate())
                        font.family: FileManagerStyle.fontDigits
                        font.pixelSize: root.fs(32, 60)
                        font.weight: Font.Bold
                        font.variableAxes: FileManagerStyle.axesDigits
                        color: "#3a1d27"
                    }

                    StyledText {
                        Layout.fillWidth: true
                        Layout.bottomMargin: Math.round(parent.height * 0.08)
                        horizontalAlignment: Text.AlignHCenter
                        text: days[dt.getDay()]
                        font.pixelSize: root.fs(8, 13)
                        font.weight: Font.DemiBold
                        color: Qt.rgba(0.23, 0.11, 0.15, 0.62)
                    }
                }
            }
        }
    }

    // 7.7 Contact Card
    Component {
        id: compContact
        Rectangle {
            readonly property string contactName: Fmt.baseName(root.fileName) || "Contact"
            readonly property string initials: {
                const parts = contactName.trim().split(/\s+/);
                let out = "";
                for (let i = 0; i < Math.min(2, parts.length); i++) {
                    if (parts[i].length > 0)
                        out += parts[i][0].toUpperCase();
                }
                return out || "?";
            }

            color: root.hue.container

            Column {
                readonly property real minDim: Math.min(parent.width, parent.height)
                anchors.centerIn: parent
                width: parent.width * 0.78
                spacing: Math.max(4, Math.round(minDim * 0.06))

                Rectangle {
                    anchors.horizontalCenter: parent.horizontalCenter
                    width: Math.max(32, Math.round(parent.minDim * 0.40))
                    height: width
                    radius: width / 2
                    color: root.hue.onContainer

                    StyledText {
                        anchors.centerIn: parent
                        text: initials
                        font.pixelSize: root.fs(17, 32)
                        font.weight: Font.Bold
                        color: root.hue.container
                    }
                }

                StyledText {
                    width: parent.width
                    horizontalAlignment: Text.AlignHCenter
                    elide: Text.ElideRight
                    text: contactName
                    font.pixelSize: root.fs(10, 16)
                    font.weight: Font.Bold
                    color: root.hue.onContainer
                }

                Row {
                    anchors.horizontalCenter: parent.horizontalCenter
                    spacing: Math.max(4, Math.round(parent.minDim * 0.05))

                    Repeater {
                        model: ["call", "mail", "chat"]
                        delegate: Rectangle {
                            required property string modelData
                            width: Math.max(16, Math.round(Math.min(root.artWidth, root.artHeight) * 0.15))
                            height: width
                            radius: width / 2
                            color: Qt.alpha(root.hue.onContainer, 0.16)

                            MaterialSymbol {
                                anchors.centerIn: parent
                                text: modelData
                                iconSize: root.fs(10, 16)
                                fill: 1
                                color: root.hue.onContainer
                            }
                        }
                    }
                }
            }
        }
    }

    // 7.8 Database (3-tier stacked cylinder)
    Component {
        id: compDatabase
        Rectangle {
            color: root.hue.container

            Shape {
                anchors.centerIn: parent
                anchors.verticalCenterOffset: -Math.round(parent.height * 0.04)
                width: 60
                height: 70
                preferredRendererType: Shape.CurveRenderer
                scale: (Math.min(parent.width, parent.height) * 0.44) / 60.0
                transformOrigin: Item.Center

                // Tier 3 (bottom)
                ShapePath {
                    strokeWidth: -1
                    fillColor: "#5fb0b8"
                    PathSvg { path: "M4 50 v12 a26 8 0 0 0 52 0 v-12 Z" }
                }
                ShapePath {
                    strokeWidth: -1
                    fillColor: "#bcebef"
                    PathSvg { path: "M4 50 a26 8 0 1 0 52 0 a26 8 0 1 0 -52 0 Z" }
                }
                // Tier 2 (middle)
                ShapePath {
                    strokeWidth: -1
                    fillColor: "#8fd0d6"
                    PathSvg { path: "M4 32 v12 a26 8 0 0 0 52 0 v-12 Z" }
                }
                ShapePath {
                    strokeWidth: -1
                    fillColor: "#bcebef"
                    PathSvg { path: "M4 32 a26 8 0 1 0 52 0 a26 8 0 1 0 -52 0 Z" }
                }
                // Tier 1 (top)
                ShapePath {
                    strokeWidth: -1
                    fillColor: "#bcebef"
                    PathSvg { path: "M4 14 v12 a26 8 0 0 0 52 0 v-12 Z" }
                }
                ShapePath {
                    strokeWidth: -1
                    fillColor: "#e0f7f8"
                    PathSvg { path: "M4 14 a26 8 0 1 0 52 0 a26 8 0 1 0 -52 0 Z" }
                }
            }

            StyledText {
                anchors.left: parent.left
                anchors.bottom: parent.bottom
                anchors.leftMargin: Math.round(parent.width * 0.10)
                anchors.bottomMargin: Math.round(parent.height * 0.09)
                text: String(root.item?.ext || "DB").toUpperCase()
                font.pixelSize: root.fs(9, 13)
                font.weight: Font.Bold
                font.variableAxes: FileManagerStyle.axesCondensed
                color: root.hue.onContainer
            }
        }
    }

    // 7.9 Log Terminal Preview
    Component {
        id: compLog
        Rectangle {
            color: "#0d100c"

            Column {
                anchors.fill: parent
                anchors.margins: Math.round(parent.width * 0.10)
                spacing: Math.max(2, Math.round(parent.height * 0.03))

                Repeater {
                    model: [
                        { lvl: "INFO", msg: "service started", c: "#a6d495" },
                        { lvl: "INFO", msg: "GET /status 200", c: "#a6d495" },
                        { lvl: "WARN", msg: "slow query 812ms", c: "#efc16f" },
                        { lvl: "INFO", msg: "cache warmed", c: "#a6d495" },
                        { lvl: "ERR ", msg: "write retry", c: "#ffb1c5" },
                        { lvl: "INFO", msg: "sync complete", c: "#a6d495" },
                        { lvl: "DBG ", msg: "gc pause 4ms", c: "#a9c7ff" }
                    ]
                    delegate: Row {
                        required property var modelData
                        width: parent ? parent.width : 100
                        spacing: 4

                        StyledText {
                            text: modelData.lvl
                            font.family: Appearance.font.family.monospace
                            font.pixelSize: root.fs(7, 11)
                            font.weight: Font.Bold
                            color: modelData.c
                        }
                        StyledText {
                            width: Math.max(0, parent.width - 32)
                            elide: Text.ElideRight
                            text: modelData.msg
                            font.family: Appearance.font.family.monospace
                            font.pixelSize: root.fs(7, 11)
                            color: Qt.rgba(0.89, 0.90, 0.85, 0.55)
                        }
                    }
                }
            }
        }
    }

    // 7.10 Cryptographic Key / Certificate
    Component {
        id: compKey
        Rectangle {
            readonly property bool isPub: root.fileName.toLowerCase().endsWith(".pub")
            readonly property string keyLabel: {
                const e = String(root.item?.ext || "KEY").toUpperCase();
                if (e === "PUB") return "PUBLIC KEY";
                if (e === "CRT" || e === "CER" || e === "PEM") return "CERTIFICATE";
                if (e === "GPG" || e === "ASC") return "PGP KEY";
                return e + " KEY";
            }

            color: root.hue.container

            // Concentric radial rings via lightweight vector Shape (strict 1:1 circles)
            Shape {
                anchors.centerIn: parent
                width: 100
                height: 100
                preferredRendererType: Shape.CurveRenderer
                scale: Math.max(parent.width, parent.height) / 100.0
                transformOrigin: Item.Center

                ShapePath {
                    strokeColor: Qt.alpha(root.hue.onContainer, 0.14)
                    strokeWidth: 1.2
                    fillColor: "transparent"
                    PathSvg {
                        path: "M50 22 a28 28 0 1 0 0 56 a28 28 0 1 0 0 -56 Z M50 12 a38 38 0 1 0 0 76 a38 38 0 1 0 0 -76 Z M50 2 a48 48 0 1 0 0 96 a48 48 0 1 0 0 -96 Z"
                    }
                }
            }

            Rectangle {
                anchors.centerIn: parent
                width: Math.max(32, Math.round(Math.min(parent.width, parent.height) * (root.listMode ? 0.54 : 0.40)))
                height: width
                radius: width / 2
                color: root.hue.onContainer

                MaterialSymbol {
                    anchors.centerIn: parent
                    text: isPub ? "key" : "encrypted"
                    iconSize: root.listMode ? Math.round(parent.width * 0.60) : root.fs(22, 40)
                    fill: 1
                    color: root.hue.container
                }
            }

            StyledText {
                anchors.horizontalCenter: parent.horizontalCenter
                anchors.bottom: parent.bottom
                anchors.bottomMargin: Math.round(parent.height * 0.08)
                text: keyLabel
                font.pixelSize: root.fs(8, 12)
                font.weight: Font.Bold
                font.letterSpacing: 1.0
                font.variableAxes: FileManagerStyle.axesCondensed
                color: root.hue.onContainer
            }
        }
    }

    // 7.11 Subtitle (Letterbox + caption pills)
    Component {
        id: compSubtitle
        Rectangle {
            color: FileManagerStyle.colAmberContainer

            Rectangle {
                anchors.left: parent.left
                anchors.right: parent.right
                anchors.top: parent.top
                height: Math.round(parent.height * 0.12)
                color: "#000000"
            }
            Rectangle {
                anchors.left: parent.left
                anchors.right: parent.right
                anchors.bottom: parent.bottom
                height: Math.round(parent.height * 0.12)
                color: "#000000"
            }

            MaterialSymbol {
                anchors.left: parent.left
                anchors.top: parent.top
                anchors.leftMargin: Math.round(parent.width * 0.10)
                anchors.topMargin: Math.round(parent.height * 0.16)
                text: "closed_caption"
                iconSize: root.fs(18, 30)
                fill: 1
                color: FileManagerStyle.colAmber
            }

            Column {
                anchors.horizontalCenter: parent.horizontalCenter
                anchors.bottom: parent.bottom
                anchors.bottomMargin: Math.round(parent.height * 0.18)
                spacing: 4

                Rectangle {
                    anchors.horizontalCenter: parent.horizontalCenter
                    implicitWidth: cap1.implicitWidth + 10
                    implicitHeight: cap1.implicitHeight + 4
                    radius: 3
                    color: Qt.rgba(0, 0, 0, 0.72)

                    StyledText {
                        id: cap1
                        anchors.centerIn: parent
                        text: "Where are you going?"
                        font.pixelSize: root.fs(7, 12)
                        font.weight: Font.DemiBold
                        color: "#ffffff"
                    }
                }
                Rectangle {
                    anchors.horizontalCenter: parent.horizontalCenter
                    implicitWidth: cap2.implicitWidth + 10
                    implicitHeight: cap2.implicitHeight + 4
                    radius: 3
                    color: Qt.rgba(0, 0, 0, 0.72)

                    StyledText {
                        id: cap2
                        anchors.centerIn: parent
                        text: "— To find my father."
                        font.pixelSize: root.fs(7, 12)
                        font.weight: Font.DemiBold
                        color: "#ffde8a"
                    }
                }
            }
        }
    }

    // 7.12 Vector Graphic (Checkerboard + Bezier handles, strict 1:1 aspect ratio)
    Component {
        id: compVector
        Rectangle {
            color: "#f2f0f7"
            clip: true

            // Uniform 1:1 checkerboard squares filling the container
            Shape {
                anchors.centerIn: parent
                width: 100
                height: 100
                preferredRendererType: Shape.CurveRenderer
                scale: Math.max(parent.width, parent.height) / 100.0
                transformOrigin: Item.Center

                ShapePath {
                    strokeWidth: -1
                    fillColor: "#e4e0ee"
                    PathSvg {
                        path: "M0 0h12.5v12.5H0ZM25 0h12.5v12.5H25ZM50 0h12.5v12.5H50ZM75 0h12.5v12.5H75ZM12.5 12.5H25V25H12.5ZM37.5 12.5H50V25H37.5ZM62.5 12.5H75V25H62.5ZM87.5 12.5H100V25H87.5ZM0 25h12.5v12.5H0ZM25 25h12.5v12.5H25ZM50 25h12.5v12.5H50ZM75 25h12.5v12.5H75ZM12.5 37.5H25V50H12.5ZM37.5 37.5H50V50H37.5ZM62.5 37.5H75V50H62.5ZM87.5 37.5H100V50H87.5ZM0 50h12.5v12.5H0ZM25 50h12.5v12.5H25ZM50 50h12.5v12.5H50ZM75 50h12.5v12.5H75ZM12.5 62.5H25V75H12.5ZM37.5 62.5H50V75H37.5ZM62.5 62.5H75V75H62.5ZM87.5 62.5H100V75H87.5ZM0 75h12.5v12.5H0ZM25 75h12.5v12.5H25ZM50 75h12.5v12.5H50ZM75 75h12.5v12.5H75ZM12.5 87.5H25V100H12.5ZM37.5 87.5H50V100H37.5ZM62.5 87.5H75V100H62.5ZM87.5 87.5H100V100H87.5Z"
                    }
                }
            }

            // Strict 1:1 Bezier curve + tangent handles + anchor squares + handle circles
            Shape {
                anchors.centerIn: parent
                width: 100
                height: 100
                preferredRendererType: Shape.CurveRenderer
                scale: Math.min(parent.width, parent.height) / 100.0
                transformOrigin: Item.Center

                // Tangent handle lines
                ShapePath {
                    strokeColor: "#8a7bc8"
                    strokeWidth: 1.2
                    fillColor: "transparent"
                    PathSvg { path: "M18 70 L30 20 M60 50 L55 20 M60 50 L70 78" }
                }
                // Bezier curve
                ShapePath {
                    strokeColor: "#4b3e86"
                    strokeWidth: 4
                    capStyle: ShapePath.RoundCap
                    fillColor: "transparent"
                    PathSvg { path: "M18 70 C 30 20, 55 20, 60 50 S 85 80, 84 30" }
                }
                // Anchor squares
                ShapePath {
                    strokeColor: "#4b3e86"
                    strokeWidth: 1.5
                    fillColor: "#ffffff"
                    PathSvg { path: "M14.5 66.5 h7 v7 h-7 Z M56.5 46.5 h7 v7 h-7 Z M80.5 26.5 h7 v7 h-7 Z" }
                }
                // Handle circles
                ShapePath {
                    strokeWidth: -1
                    fillColor: "#8a7bc8"
                    PathSvg { path: "M30 17.4 a2.6 2.6 0 1 0 0 5.2 a2.6 2.6 0 1 0 0 -5.2 Z M55 17.4 a2.6 2.6 0 1 0 0 5.2 a2.6 2.6 0 1 0 0 -5.2 Z M70 75.4 a2.6 2.6 0 1 0 0 5.2 a2.6 2.6 0 1 0 0 -5.2 Z" }
                }
            }
        }
    }

    // ── 8. Paper-like Documents (pdf, doc, sheet, slides, code, text) ───
    Component {
        id: compPaper
        Item {
            Rectangle {
                anchors.left: parent.left
                anchors.right: parent.right
                anchors.top: parent.top
                anchors.bottom: parent.bottom
                anchors.leftMargin: Math.round(parent.width * 0.13)
                anchors.rightMargin: Math.round(parent.width * 0.13)
                anchors.topMargin: Math.round(parent.height * 0.13)
                topLeftRadius: 10
                topRightRadius: 10
                bottomLeftRadius: 0
                bottomRightRadius: 0
                color: "#eef1e7"

                // Spreadsheet 4x4 mini grid
                Grid {
                    visible: root.kind === "sheet"
                    anchors.fill: parent
                    anchors.margins: Math.max(6, Math.round(parent.width * 0.11))
                    columns: 4
                    spacing: 3

                    Repeater {
                        model: root.kind === "sheet" ? 16 : 0
                        delegate: Rectangle {
                            required property int index
                            width: Math.max(6, ((parent ? parent.width : 40) - 9) / 4)
                            height: 7
                            radius: 2
                            color: index < 4 ? root.hue.container : (index % 4 === 0 ? "#c9d7c0" : "#dde3d6")
                        }
                    }
                }

                // Slides hero + lines
                Column {
                    visible: root.kind === "slides"
                    anchors.fill: parent
                    anchors.margins: Math.max(6, Math.round(parent.width * 0.11))
                    spacing: 6

                    Rectangle {
                        width: parent.width
                        height: Math.round(parent.width * 0.52)
                        radius: 4
                        color: root.hue.accent
                    }
                    Rectangle { width: parent.width * 0.75; height: 5; radius: 2.5; color: "#c8cfc0" }
                    Rectangle { width: parent.width * 0.50; height: 5; radius: 2.5; color: "#c8cfc0" }
                }

                // Code indented syntax-colored lines (tinted with language brand hex)
                Column {
                    visible: root.kind === "code"
                    anchors.fill: parent
                    anchors.margins: Math.max(6, Math.round(parent.width * 0.11))
                    spacing: 5

                    Repeater {
                        model: root.kind === "code" ? 6 : 0
                        delegate: Rectangle {
                            required property int index
                            readonly property var palette: root.langInfo
                                ? [root.langInfo.hex, "#8a9384", "#b6bdae", root.langInfo.hex]
                                : ["#7aa874", "#6c8fc7", "#b5859e", "#a39064"]
                            readonly property real pw: parent ? parent.width : 0
                            readonly property int s: root ? Math.abs(root.seed) : 0
                            x: ((s >>> index) % 3) * (pw * 0.12)
                            width: Math.max(0, Math.min(pw - x, pw * (0.30 + (((s >>> (index * 2)) % 45) / 100.0))))
                            height: 5
                            radius: 2.5
                            color: palette[(s + index) % 4]
                            opacity: index % 3 === 1 ? 0.55 : 1.0
                        }
                    }
                }

                // Generic doc / pdf / text lines
                Column {
                    readonly property bool isGenericDoc: root.isPaper &&
                        root.kind !== "sheet" && root.kind !== "slides" && root.kind !== "code"
                    visible: isGenericDoc
                    anchors.fill: parent
                    anchors.margins: Math.max(6, Math.round(parent.width * 0.11))
                    spacing: 6

                    Rectangle { width: parent.width * 0.66; height: 8; radius: 4; color: root.hue.container }
                    Repeater {
                        model: parent.isGenericDoc ? 5 : 0
                        delegate: Rectangle {
                            required property int index
                            readonly property real pw: parent ? parent.width : 0
                            readonly property int s: root ? Math.abs(root.seed) : 0
                            width: pw * (0.68 + (((s >>> index) % 28) / 100.0))
                            height: 4
                            radius: 2
                            color: "#cfd6c7"
                        }
                    }
                }
            }

            // Bottom-right language SVG badge or kind icon badge
            Rectangle {
                anchors.right: parent.right
                anchors.bottom: parent.bottom
                anchors.rightMargin: Math.round(parent.width * (root.listMode ? 0.05 : 0.08))
                anchors.bottomMargin: Math.round(parent.height * (root.listMode ? 0.05 : 0.08))
                width: root.listMode
                    ? Math.round(parent.width * (root.langInfo ? 0.54 : 0.50))
                    : Math.max(24, Math.round(parent.width * (root.langInfo ? 0.30 : 0.26)))
                height: width
                radius: width / 2
                color: root.langInfo ? root.langInfo.hex : root.hue.accent

                LangSvgIcon {
                    visible: !!root.langInfo
                    anchors.centerIn: parent
                    svgPath: root.langInfo ? root.langInfo.path : ""
                    glyph: root.langInfo ? (root.langInfo.glyph || "") : ""
                    color: root.langInfo ? root.langInfo.on : "#ffffff"
                    iconSize: Math.round(parent.width * (root.listMode ? 0.62 : 0.54))
                }

                MaterialSymbol {
                    visible: !root.langInfo
                    anchors.centerIn: parent
                    text: Fmt.kindInfo(root.kind).icon
                    iconSize: Math.max(15, Math.round(parent.width * (root.listMode ? 0.64 : 0.56)))
                    fill: 1
                    color: root.hue.container
                }
            }
        }
    }

    // Solid-safe darkening veil for hidden files (no X-ray child transparency)
    Rectangle {
        anchors.fill: parent
        visible: root.dimmed
        color: Qt.alpha(FileManagerStyle.colSurfaceLow, 0.45)
        z: 10
    }
}
