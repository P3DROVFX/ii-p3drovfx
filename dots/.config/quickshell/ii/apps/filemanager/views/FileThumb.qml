pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Layouts
import Quickshell.Widgets
import qs.services
import qs.modules.common
import qs.modules.common.functions
import qs.modules.common.widgets
import ".."
import "../FileManagerFormat.js" as Fmt

/**
 * Material 3 Expressive file thumbnail & procedural kind art (FileTile.tsx:Thumb).
 *
 * Uses Gallery's fast disk-cached thumbnail strategy (`FileManagerService.thumbFor`)
 * for both images and videos with ClippingRectangle (NO layer.enabled / OpacityMask)
 * and quantized sourceSize buckets so previews appear instantaneously at low RAM.
 */
ClippingRectangle {
    id: root

    property var item: ({})
    property int thumbBucket: 256
    property bool big: false
    property bool dimmed: false

    readonly property string kind: String(root.item?.kind ?? "text")
    readonly property var hue: FileManagerStyle.hueTokens(Fmt.hueForItem(root.item))
    readonly property int seed: Fmt.hashStr(root.item?.name ?? "")
    readonly property bool isImage: kind === "image" && String(root.item?.path ?? "").length > 0
    readonly property bool isVideo: kind === "video" && String(root.item?.path ?? "").length > 0
    readonly property string cachedThumb: {
        void FileManagerService.thumbRev;
        return (isImage || isVideo) ? FileManagerService.thumbFor(root.item?.path ?? "") : "";
    }
    readonly property string mediaSource: {
        if (cachedThumb.length > 0)
            return "file://" + cachedThumb;
        // For images, allow direct quantized fallback only if cache hasn't landed yet
        if (isImage)
            return "file://" + String(root.item?.path ?? "");
        return "";
    }

    color: (root.isImage || (root.isVideo && root.cachedThumb.length > 0))
        ? FileManagerStyle.colSurfaceHigh
        : root.hue.container

    // ── 1. Fast Disk-Cached Image & Video Thumbnail ─────────────────────
    Image {
        id: imgThumb
        anchors.fill: parent
        visible: root.mediaSource.length > 0
        source: root.mediaSource
        fillMode: Image.PreserveAspectCrop
        asynchronous: true
        cache: true
        autoTransform: true
        smooth: true
        mipmap: true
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
        visible: root.isImage && imgThumb.status !== Image.Ready
        text: "image"
        iconSize: root.big ? 40 : 28
        fill: 1
        color: FileManagerStyle.colOnSurfaceVariant
        opacity: 0.45
    }

    // ── 2. Video Play Badge (over real video frame or tinted surface) ───
    Item {
        anchors.fill: parent
        visible: root.isVideo

        Rectangle {
            anchors.centerIn: parent
            width: root.big ? 72 : Math.max(36, Math.round(Math.min(parent.width, parent.height) * 0.36))
            height: width
            radius: Math.round(width * 0.38)
            color: root.cachedThumb.length > 0 ? Qt.rgba(0, 0, 0, 0.50) : Qt.alpha(root.hue.accent, 0.28)

            MaterialSymbol {
                anchors.centerIn: parent
                text: "play_arrow"
                iconSize: root.big ? 36 : 22
                fill: 1
                color: root.cachedThumb.length > 0 ? "#ffffff" : root.hue.onContainer
            }
        }
    }

    // ── 3. Audio (exact FileTile.tsx: 18 bars, 10% gap, 14% padding, 34% height) ─
    Item {
        anchors.fill: parent
        visible: root.kind === "audio"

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
                height: Math.max(18, Math.round(root.height * 0.34))
                spacing: Math.max(1.5, root.width * 0.022)

                Repeater {
                    model: root.kind === "audio" ? 18 : 0
                    delegate: Rectangle {
                        required property int index
                        readonly property int s: root ? Math.abs(root.seed) : 0
                        readonly property real factor: Math.min(1.0, 0.25 + (((s >>> (index % 16)) & 7) / 7.0) * 0.75 * Math.sin((index / 17.0) * Math.PI) + 0.1)
                        anchors.verticalCenter: parent ? parent.verticalCenter : undefined
                        width: Math.max(2, root.width * 0.026)
                        height: Math.max(4, Math.round((parent ? parent.height : 24) * factor))
                        radius: width / 2
                        color: root.hue.onContainer
                        opacity: 0.75
                    }
                }
            }
        }
    }

    // ── 4. Archive (zipper track + badge) ───────────────────────────────
    Item {
        anchors.fill: parent
        visible: root.kind === "archive"

        Column {
            anchors.horizontalCenter: parent.horizontalCenter
            anchors.top: parent.top
            anchors.bottom: parent.bottom
            spacing: 5
            opacity: 0.35

            Repeater {
                model: root.kind === "archive" ? 14 : 0
                delegate: Rectangle {
                    width: Math.max(6, Math.round(root.width * 0.08))
                    height: 5
                    radius: 2
                    color: root.hue.onContainer
                }
            }
        }

        Rectangle {
            anchors.centerIn: parent
            width: Math.max(34, Math.round(Math.min(parent.width, parent.height) * 0.42))
            height: width
            radius: Math.round(width * 0.30)
            color: root.hue.onContainer

            MaterialSymbol {
                anchors.centerIn: parent
                text: "folder_zip"
                iconSize: root.big ? 38 : 24
                fill: 1
                color: root.hue.container
            }
        }
    }

    // ── 5. ISO / Disk Image (concentric disc) ───────────────────────────
    Item {
        anchors.fill: parent
        visible: root.kind === "iso"

        Rectangle {
            anchors.fill: parent
            color: FileManagerStyle.colSurfaceHighest
        }

        Rectangle {
            anchors.centerIn: parent
            width: Math.round(Math.min(parent.width, parent.height) * 0.66)
            height: width
            radius: width / 2
            gradient: Gradient {
                orientation: Gradient.Horizontal
                GradientStop { position: 0.0; color: FileManagerStyle.colTertiary }
                GradientStop { position: 0.35; color: FileManagerStyle.colViolet }
                GradientStop { position: 0.7; color: FileManagerStyle.colAmber }
                GradientStop { position: 1.0; color: FileManagerStyle.colPrimary }
            }

            Rectangle {
                anchors.centerIn: parent
                width: Math.round(parent.width * 0.28)
                height: width
                radius: width / 2
                color: FileManagerStyle.colSurfaceHighest
            }
        }
    }

    // ── 6. App / Design (tinted rounded-square badge) ───────────────────
    Item {
        anchors.fill: parent
        visible: root.kind === "app" || root.kind === "design"

        Rectangle {
            anchors.centerIn: parent
            width: Math.round(Math.min(parent.width, parent.height) * 0.48)
            height: width
            radius: root.kind === "app" ? Math.round(width * 0.28) : Math.round(width * 0.44)
            color: root.hue.accent

            MaterialSymbol {
                anchors.centerIn: parent
                text: Fmt.kindInfo(root.kind).icon
                iconSize: root.big ? 42 : 26
                fill: 1
                color: root.hue.container
            }
        }
    }

    // ── 7. Paper-like Documents (pdf, doc, sheet, slides, code, text) ───
    Item {
        anchors.fill: parent
        visible: !root.isImage && root.kind !== "video" && root.kind !== "audio" &&
                 root.kind !== "archive" && root.kind !== "iso" && root.kind !== "app" && root.kind !== "design"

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

            // Code indented syntax-colored lines
            Column {
                visible: root.kind === "code"
                anchors.fill: parent
                anchors.margins: Math.max(6, Math.round(parent.width * 0.11))
                spacing: 5

                Repeater {
                    model: root.kind === "code" ? 6 : 0
                    delegate: Rectangle {
                        required property int index
                        readonly property var palette: ["#7aa874", "#6c8fc7", "#b5859e", "#a39064"]
                        readonly property real pw: parent ? parent.width : 0
                        readonly property int s: root ? Math.abs(root.seed) : 0
                        x: ((s >>> index) % 3) * (pw * 0.12)
                        width: Math.max(0, Math.min(pw - x, pw * (0.30 + (((s >>> (index * 2)) % 45) / 100.0))))
                        height: 5
                        radius: 2.5
                        color: palette[(s + index) % 4]
                    }
                }
            }

            // Generic doc / pdf / text lines
            Column {
                readonly property bool isGenericDoc: !root.isImage && root.kind !== "video" && root.kind !== "audio" &&
                    root.kind !== "archive" && root.kind !== "iso" && root.kind !== "app" && root.kind !== "design" &&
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

        // Bottom-right kind badge
        Rectangle {
            anchors.right: parent.right
            anchors.bottom: parent.bottom
            anchors.rightMargin: Math.round(parent.width * 0.08)
            anchors.bottomMargin: Math.round(parent.height * 0.08)
            width: Math.max(24, Math.round(parent.width * 0.26))
            height: width
            radius: width / 2
            color: root.hue.accent

            MaterialSymbol {
                anchors.centerIn: parent
                text: Fmt.kindInfo(root.kind).icon
                iconSize: root.big ? 24 : 15
                fill: 1
                color: root.hue.container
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
