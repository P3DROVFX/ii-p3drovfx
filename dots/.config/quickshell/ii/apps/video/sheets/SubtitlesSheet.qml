pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Controls
import QtQuick.Dialogs
import QtQuick.Layouts
import qs.modules.common.video
import qs.modules.common.widgets
import qs.services
import qs.video

StyledFlickable {
    id: root

    property var session: null
    property string fontSearch: ""

    readonly property var engine: root.session ? root.session.engine : null
    readonly property var caps: root.session ? root.session.caps : ({})
    readonly property var tracks: (root.engine && root.engine.subtitleTracks) ? root.engine.subtitleTracks : []
    readonly property int activeTrack: root.engine ? Number(root.engine.subtitleTrack || 0) : 0
    readonly property bool hasStyleCap: Boolean(root.caps.subtitleStyle)
    readonly property bool hasTracksCap: Boolean(root.caps.tracks)

    readonly property var fontChoices: ["", "Sans", "Noto Sans", "Inter", "Roboto", "DejaVu Sans", "Liberation Sans", "Monospace"]
    readonly property var filteredFonts: {
        const q = root.fontSearch.trim().toLowerCase();
        if (!q)
            return root.fontChoices;
        return root.fontChoices.filter(f => (f || Translation.tr("Default")).toLowerCase().indexOf(q) >= 0);
    }

    readonly property var colorSwatches: [
        { label: Translation.tr("White"), val: "#FFFFFF" },
        { label: Translation.tr("Yellow"), val: "#FFE066" },
        { label: Translation.tr("Cyan"), val: "#7CE8FF" },
        { label: Translation.tr("Green"), val: "#A8F0A8" }
    ]

    function _cleanMeta(v: var): string {
        const s = String(v ?? "").trim();
        if (!s || /^\d+$/.test(s) || s.toLowerCase() === "und")
            return "";
        return s;
    }

    contentHeight: bodyCol.implicitHeight + 16
    clip: true

    ColumnLayout {
        id: bodyCol
        width: root.width
        spacing: 6

        SheetRow {
            visible: !root.hasStyleCap
            Layout.fillWidth: true
            iconName: "info"
            iconShape: MaterialShape.Shape.SoftBurst
            caption: Translation.tr("Limited controls")
            valueText: Translation.tr("The libmpv engine is needed for full subtitle controls.")
            wrapValue: true
        }

        // Load external subtitle
        SheetRow {
            Layout.fillWidth: true
            visible: Boolean(root.caps.externalSubtitles)
            clickable: true
            iconName: "upload_file"
            iconShape: MaterialShape.Shape.Cookie7Sided
            caption: Translation.tr("External file")
            valueText: Translation.tr("Load subtitle file…")
            onClicked: subDialogLoader.active = true
        }

        // Track list: None + available tracks
        StyledText {
            visible: root.hasTracksCap
            Layout.topMargin: 6
            text: Translation.tr("Tracks")
            font.family: VideoStyle.family
            font.pixelSize: 12
            font.variableAxes: VideoStyle.axesStrong
            color: VideoStyle.colSubtext
        }

        SheetRow {
            visible: root.hasTracksCap
            Layout.fillWidth: true
            clickable: true
            selected: root.activeTrack === 0 || (root.engine && !root.engine.subtitlesVisible)
            iconName: "subtitles_off"
            valueText: Translation.tr("None")
            onClicked: {
                if (!root.engine)
                    return;
                root.engine.selectSubtitleTrack(0);
                root.engine.subtitlesVisible = false;
                if (root.session)
                    root.session.saveFilePref({ subtitleTrack: 0 });
            }
        }

        Repeater {
            model: root.hasTracksCap ? root.tracks : []

            SheetRow {
                required property var modelData
                required property int index
                readonly property int tid: Number(modelData?.id ?? 0)
                readonly property string lang: root._cleanMeta(modelData?.lang)
                readonly property string tTitle: root._cleanMeta(modelData?.title)
                readonly property string codec: root._cleanMeta(modelData?.codec)
                readonly property bool isExt: Boolean(modelData?.external)
                readonly property string langName: lang ? VideoStyle.languageName(lang) : ""
                readonly property string displayTitle: langName || tTitle || Translation.tr("Track %1").arg(tid > 0 ? tid : (index + 1))
                readonly property string subLine: {
                    const parts = [];
                    if (tTitle && tTitle.toLowerCase() !== lang.toLowerCase() && tTitle.toLowerCase() !== langName.toLowerCase())
                        parts.push(tTitle);
                    if (codec)
                        parts.push(codec.toUpperCase());
                    if (isExt)
                        parts.push(Translation.tr("External"));
                    return parts.join(" · ");
                }

                Layout.fillWidth: true
                clickable: true
                selected: root.activeTrack === tid && root.engine && root.engine.subtitlesVisible
                iconName: "subtitles"
                valueText: displayTitle
                subText: subLine
                onClicked: {
                    if (!root.engine)
                        return;
                    root.engine.selectSubtitleTrack(tid);
                    root.engine.subtitlesVisible = true;
                    if (root.session)
                        root.session.saveFilePref({ subtitleTrack: tid });
                }
            }
        }

        // Sync delay
        SheetStepper {
            visible: root.hasStyleCap
            Layout.fillWidth: true
            Layout.topMargin: 6
            iconName: "schedule"
            label: Translation.tr("Sync delay")
            value: root.engine ? Number(root.engine.subtitleDelay || 0) : 0
            step: 0.1
            defaultValue: 0
            onValueEdited: v => {
                if (!root.engine)
                    return;
                root.engine.subtitleDelay = v;
                if (root.session)
                    root.session.saveFilePref({ subtitleDelay: v });
            }
            onResetRequested: {
                if (!root.engine)
                    return;
                root.engine.subtitleDelay = 0;
                if (root.session)
                    root.session.saveFilePref({ subtitleDelay: 0 });
            }
        }

        // Style controls (libmpv only)
        SheetSlider {
            visible: root.hasStyleCap
            Layout.fillWidth: true
            iconName: "format_size"
            label: Translation.tr("Size")
            from: 0.5
            to: 2.5
            stepSize: 0.05
            defaultValue: 1
            value: root.engine ? Number(root.engine.subtitleScale || 1) : 1
            valueText: Math.round(value * 100) + "%"
            onValueEdited: v => {
                if (root.engine) root.engine.subtitleScale = v;
                VideoStore.set("subScale", v);
            }
            onResetRequested: {
                if (root.engine) root.engine.subtitleScale = 1;
                VideoStore.set("subScale", 1);
            }
        }

        SheetSlider {
            visible: root.hasStyleCap
            Layout.fillWidth: true
            iconName: "vertical_align_bottom"
            label: Translation.tr("Vertical position")
            from: 20
            to: 100
            stepSize: 1
            defaultValue: 100
            value: Number(VideoStore.opt("subPosition") ?? 100)
            valueText: Math.round(value) + "%"
            onValueEdited: v => {
                VideoStore.set("subPosition", Math.round(v));
                if (root.session)
                    root.session.syncSubtitlePosition(false);
            }
            onResetRequested: {
                VideoStore.set("subPosition", 100);
                if (root.session)
                    root.session.syncSubtitlePosition(false);
            }
        }

        SheetStepper {
            visible: root.hasStyleCap
            Layout.fillWidth: true
            iconName: "border_color"
            label: Translation.tr("Outline")
            value: root.engine ? Number(root.engine.subtitleOutline || 0) : 3
            step: 0.5
            defaultValue: 3
            suffix: " px"
            onValueEdited: v => {
                const c = Math.max(0, Math.min(10, v));
                if (root.engine) root.engine.subtitleOutline = c;
                VideoStore.set("subOutline", c);
            }
            onResetRequested: {
                if (root.engine) root.engine.subtitleOutline = 3;
                VideoStore.set("subOutline", 3);
            }
        }

        // Font family selector
        ColumnLayout {
            visible: root.hasStyleCap
            Layout.fillWidth: true
            Layout.topMargin: 4
            spacing: 6

            StyledText {
                text: Translation.tr("Font family")
                font.family: VideoStyle.family
                font.pixelSize: 12
                font.variableAxes: VideoStyle.axesStrong
                color: VideoStyle.colSubtext
            }

            Rectangle {
                Layout.fillWidth: true
                height: 36
                radius: VideoStyle.radiusSmall
                color: VideoStyle.colField

                TextInput {
                    anchors.fill: parent
                    anchors.leftMargin: 12
                    anchors.rightMargin: 12
                    verticalAlignment: Text.AlignVCenter
                    color: VideoStyle.colText
                    font.family: VideoStyle.family
                    font.pixelSize: 12
                    selectByMouse: true
                    clip: true
                    onTextChanged: root.fontSearch = text

                    StyledText {
                        visible: !parent.text
                        anchors.fill: parent
                        verticalAlignment: Text.AlignVCenter
                        text: Translation.tr("Search font…")
                        font.family: VideoStyle.family
                        font.pixelSize: 12
                        color: VideoStyle.colSubtext
                    }
                }
            }

            Flow {
                Layout.fillWidth: true
                spacing: 4

                Repeater {
                    model: root.filteredFonts

                    SheetChip {
                        required property string modelData
                        label: modelData || Translation.tr("Default")
                        selected: String(VideoStore.opt("subFont") || "") === modelData
                        onClicked: {
                            if (root.engine) root.engine.subtitleFont = modelData;
                            VideoStore.set("subFont", modelData);
                        }
                    }
                }
            }
        }

        // Colour swatches
        ColumnLayout {
            visible: root.hasStyleCap
            Layout.fillWidth: true
            Layout.topMargin: 4
            spacing: 6

            StyledText {
                text: Translation.tr("Text colour")
                font.family: VideoStyle.family
                font.pixelSize: 12
                font.variableAxes: VideoStyle.axesStrong
                color: VideoStyle.colSubtext
            }

            Flow {
                Layout.fillWidth: true
                spacing: 4

                Repeater {
                    model: root.colorSwatches

                    SheetChip {
                        required property var modelData
                        label: modelData.label
                        selected: String(VideoStore.opt("subColor") || "").toUpperCase() === modelData.val
                        onClicked: {
                            if (root.engine) root.engine.subtitleColor = modelData.val;
                            VideoStore.set("subColor", modelData.val);
                        }
                    }
                }
            }
        }

        SheetToggle {
            visible: root.hasStyleCap
            Layout.fillWidth: true
            iconName: "format_color_fill"
            label: Translation.tr("Background box")
            active: String(VideoStore.opt("subBackground") || "").length > 0
            onValueToggled: on => {
                const bg = on ? "#99000000" : "";
                if (root.engine) root.engine.subtitleBackground = bg || "transparent";
                VideoStore.set("subBackground", bg);
            }
        }

        SheetToggle {
            visible: root.hasStyleCap
            Layout.fillWidth: true
            iconName: "style"
            label: Translation.tr("Keep the file's own styling")
            active: Boolean(VideoStore.opt("subKeepAss"))
            onValueToggled: on => {
                if (root.engine) root.engine.subtitleKeepAss = on;
                VideoStore.set("subKeepAss", on);
            }
        }
    }

    Loader {
        id: subDialogLoader
        active: false
        sourceComponent: FileDialog {
            title: Translation.tr("Load subtitle")
            nameFilters: ["Subtitles (*.srt *.ass *.ssa *.vtt *.sub *.idx)", "All files (*)"]
            onAccepted: {
                const s = String(selectedFile || "");
                let p = s;
                if (s.indexOf("file://") === 0) {
                    try {
                        p = decodeURIComponent(s.slice(7));
                    } catch (e) {
                        p = s.slice(7);
                    }
                }
                if (p && root.session)
                    root.session.loadSubtitleFile(p);
                subDialogLoader.active = false;
            }
            onRejected: subDialogLoader.active = false
            Component.onCompleted: open()
        }
    }
}
