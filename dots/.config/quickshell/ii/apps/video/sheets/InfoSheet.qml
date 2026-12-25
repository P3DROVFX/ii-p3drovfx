pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Controls
import QtQuick.Layouts
import Quickshell
import qs.modules.common.video
import qs.modules.common.widgets
import qs.services
import qs.video

StyledFlickable {
    id: root

    property var session: null
    property var infoGroups: []

    readonly property var engine: root.session ? root.session.engine : null

    function _fmtSize(bytes: real): string {
        const b = Number(bytes);
        if (!isFinite(b) || b <= 0)
            return "";
        if (b >= 1073741824)
            return (b / 1073741824).toFixed(2) + " GiB";
        if (b >= 1048576)
            return (b / 1048576).toFixed(1) + " MiB";
        if (b >= 1024)
            return Math.round(b / 1024) + " KiB";
        return Math.round(b) + " B";
    }

    function _fmtBitrate(bps: real): string {
        const b = Number(bps);
        if (!isFinite(b) || b <= 0)
            return "";
        if (b >= 1000000)
            return (b / 1000000).toFixed(1) + " Mbit/s";
        return Math.round(b / 1000) + " kbit/s";
    }

    function _fmtFps(fps: real): string {
        const f = Number(fps);
        if (!isFinite(f) || f <= 0)
            return "";
        return (Math.abs(f - Math.round(f)) < 0.01 ? String(Math.round(f)) : f.toFixed(2)) + " fps";
    }

    function _fmtContainer(raw: string): string {
        const s = String(raw || "").trim().toLowerCase();
        if (!s)
            return "";
        if (s.indexOf("matroska") >= 0)
            return "MKV";
        if (s.indexOf("webm") >= 0)
            return "WebM";
        if (s.indexOf("mov") >= 0 || s.indexOf("mp4") >= 0 || s.indexOf("m4a") >= 0)
            return "MP4";
        if (s.indexOf("avi") >= 0)
            return "AVI";
        if (s.indexOf("ogg") >= 0)
            return "OGG";
        if (s.indexOf("mpegts") >= 0)
            return "MPEG-TS";
        return s.split(",")[0].toUpperCase();
    }

    function _addRow(rows: var, label: string, val: var): void {
        if (val === undefined || val === null)
            return;
        const s = String(val).trim();
        if (s.length > 0)
            rows.push({ label: label, value: s });
    }

    function _refresh(): void {
        const e = root.engine;
        if (!e || typeof e.mediaInfo !== "function") {
            root.infoGroups = [];
            return;
        }
        const info = e.mediaInfo();
        if (!info || typeof info !== "object") {
            root.infoGroups = [];
            return;
        }

        const groups = [];

        // File
        const fileRows = [];
        root._addRow(fileRows, Translation.tr("Name"), info.fileName);
        root._addRow(fileRows, Translation.tr("Location"), info.path);
        root._addRow(fileRows, Translation.tr("Format"), root._fmtContainer(info.container));
        if (Number(info.fileSize) > 0)
            root._addRow(fileRows, Translation.tr("Size"), root._fmtSize(info.fileSize));
        if (Number(info.duration) > 0)
            root._addRow(fileRows, Translation.tr("Duration"), VideoStyle.formatTime(Number(info.duration), Number(info.duration) >= 3600));
        if (fileRows.length > 0)
            groups.push({ title: Translation.tr("File"), rows: fileRows });

        // Video
        const v = info.video;
        if (v && typeof v === "object") {
            const vRows = [];
            root._addRow(vRows, Translation.tr("Codec"), v.codec);
            if (Number(v.width) > 0 && Number(v.height) > 0)
                root._addRow(vRows, Translation.tr("Resolution"), v.width + " × " + v.height);
            if (Number(v.fps) > 0)
                root._addRow(vRows, Translation.tr("Frame rate"), root._fmtFps(v.fps));
            if (Number(v.bitrate) > 0)
                root._addRow(vRows, Translation.tr("Bitrate"), root._fmtBitrate(v.bitrate));
            root._addRow(vRows, Translation.tr("Pixel format"), v.pixelFormat);
            root._addRow(vRows, Translation.tr("Colour space"), v.colorMatrix);
            root._addRow(vRows, Translation.tr("Primaries"), v.primaries);
            if (v.hdr !== undefined)
                root._addRow(vRows, Translation.tr("HDR"), v.hdr ? Translation.tr("Yes") : Translation.tr("No"));
            if (vRows.length > 0)
                groups.push({ title: Translation.tr("Video"), rows: vRows });
        }

        // Audio
        const a = info.audio;
        if (a && typeof a === "object") {
            const aRows = [];
            root._addRow(aRows, Translation.tr("Codec"), a.codec ? String(a.codec).toUpperCase() : "");
            if (Number(a.channels) > 0) {
                const ch = Number(a.channels);
                const chText = ch === 1 ? Translation.tr("Mono")
                    : ch === 2 ? Translation.tr("Stereo")
                    : ch === 6 ? "5.1"
                    : ch === 8 ? "7.1"
                    : Translation.tr("%1 channels").arg(ch);
                root._addRow(aRows, Translation.tr("Channels"), chText);
            }
            if (Number(a.sampleRate) > 0) {
                const sr = Number(a.sampleRate);
                root._addRow(aRows, Translation.tr("Sample rate"), sr >= 1000 ? (sr / 1000).toFixed(sr % 1000 === 0 ? 0 : 1) + " kHz" : Math.round(sr) + " Hz");
            }
            if (Number(a.bitrate) > 0)
                root._addRow(aRows, Translation.tr("Bitrate"), root._fmtBitrate(a.bitrate));
            if (aRows.length > 0)
                groups.push({ title: Translation.tr("Audio"), rows: aRows });
        }

        // Subtitles
        const subs = e.subtitleTracks || [];
        if (subs.length > 0) {
            const sRows = [];
            root._addRow(sRows, Translation.tr("Tracks"), String(subs.length));
            const active = Number(e.subtitleTrack || 0);
            if (active > 0 && e.subtitlesVisible) {
                for (let i = 0; i < subs.length; i++) {
                    if (Number(subs[i]?.id) === active) {
                        const nm = subs[i].title || subs[i].lang || Translation.tr("Track %1").arg(active);
                        root._addRow(sRows, Translation.tr("Active"), nm);
                        if (subs[i].codec)
                            root._addRow(sRows, Translation.tr("Format"), String(subs[i].codec).toUpperCase());
                        break;
                    }
                }
            }
            if (sRows.length > 0)
                groups.push({ title: Translation.tr("Subtitles"), rows: sRows });
        }

        // Performance
        const pRows = [];
        root._addRow(pRows, Translation.tr("Engine"), e.backendName ? (e.backendName + (e.backendVersion ? " " + e.backendVersion : "")) : "");
        root._addRow(pRows, Translation.tr("Decoding"), root.session ? root.session.decoderLabel(info.hwdec || e.hwdecCurrent || "") : "");
        if (info.droppedFrames !== undefined && Number(info.droppedFrames) >= 0)
            root._addRow(pRows, Translation.tr("Dropped frames"), String(info.droppedFrames));
        if (info.cacheSeconds !== undefined && isFinite(Number(info.cacheSeconds)))
            root._addRow(pRows, Translation.tr("Cache"), Number(info.cacheSeconds).toFixed(1) + " s");
        if (Number(info.cacheBytes) > 0)
            root._addRow(pRows, Translation.tr("Cache size"), root._fmtSize(info.cacheBytes));
        if (pRows.length > 0)
            groups.push({ title: Translation.tr("Performance"), rows: pRows });

        root.infoGroups = groups;
    }

    function _copyAll(): void {
        const lines = [];
        for (let g = 0; g < root.infoGroups.length; g++) {
            const grp = root.infoGroups[g];
            lines.push(grp.title);
            for (let i = 0; i < grp.rows.length; i++)
                lines.push("  " + grp.rows[i].label + ": " + grp.rows[i].value);
        }
        if (lines.length === 0)
            return;
        if (typeof Quickshell.clipboardText !== "undefined") {
            Quickshell.clipboardText = lines.join("\n");
            VideoStore.toast(Translation.tr("Copied media info"), "content_copy", "", null);
        }
    }

    contentHeight: bodyCol.implicitHeight + 16
    clip: true

    Component.onCompleted: root._refresh()
    onSessionChanged: root._refresh()
    onEngineChanged: root._refresh()

    Timer {
        id: refreshTimer
        interval: 1000
        repeat: true
        running: root.visible && Boolean(root.engine)
        onTriggered: root._refresh()
    }

    ColumnLayout {
        id: bodyCol
        width: root.width
        spacing: 8

        SheetRow {
            Layout.fillWidth: true
            clickable: root.infoGroups.length > 0
            iconName: "content_copy"
            iconShape: MaterialShape.Shape.Cookie6Sided
            valueText: Translation.tr("Copy media info")
            enabled: root.infoGroups.length > 0
            onClicked: root._copyAll()
        }

        Repeater {
            model: root.infoGroups

            ColumnLayout {
                required property var modelData
                Layout.fillWidth: true
                spacing: 4

                StyledText {
                    Layout.topMargin: 4
                    text: String(modelData.title || "")
                    font.family: VideoStyle.family
                    font.pixelSize: 12
                    font.variableAxes: VideoStyle.axesStrong
                    color: VideoStyle.colSubtext
                }

                // ONE card per group with compact two-column rows
                Rectangle {
                    Layout.fillWidth: true
                    implicitHeight: groupCol.implicitHeight + 16
                    radius: VideoStyle.radiusSmall
                    color: VideoStyle.colField

                    ColumnLayout {
                        id: groupCol
                        anchors.left: parent.left
                        anchors.right: parent.right
                        anchors.top: parent.top
                        anchors.margins: 12
                        anchors.topMargin: 8
                        anchors.bottomMargin: 8
                        spacing: 6

                        Repeater {
                            model: modelData.rows || []

                            Item {
                                id: kvRow
                                required property var modelData
                                Layout.fillWidth: true
                                implicitHeight: 20

                                HoverHandler { id: kvHover }

                                RowLayout {
                                    anchors.fill: parent
                                    spacing: 12

                                    StyledText {
                                        Layout.maximumWidth: kvRow.width * 0.45
                                        elide: Text.ElideRight
                                        text: String(kvRow.modelData.label || "")
                                        font.family: VideoStyle.family
                                        font.pixelSize: 12
                                        font.variableAxes: VideoStyle.axesText
                                        color: VideoStyle.colSubtext
                                    }

                                    StyledText {
                                        Layout.fillWidth: true
                                        Layout.minimumWidth: 0
                                        horizontalAlignment: Text.AlignRight
                                        elide: Text.ElideMiddle
                                        text: String(kvRow.modelData.value || "")
                                        font.family: VideoStyle.family
                                        font.pixelSize: 12
                                        font.variableAxes: VideoStyle.axesStrong
                                        color: VideoStyle.colText
                                    }
                                }

                                Loader {
                                    active: kvHover.hovered && String(kvRow.modelData.value || "").length > 18
                                    sourceComponent: VideoToolTip {
                                        target: kvRow
                                        active: kvHover.hovered
                                        text: String(kvRow.modelData.value || "")
                                        side: "auto"
                                        delay: 350
                                    }
                                }
                            }
                        }
                    }
                }
            }
        }

        StyledText {
            visible: root.infoGroups.length === 0
            Layout.topMargin: 12
            Layout.alignment: Qt.AlignHCenter
            text: Translation.tr("No media details available.")
            font.family: VideoStyle.family
            font.pixelSize: 13
            color: VideoStyle.colSubtext
        }
    }
}
