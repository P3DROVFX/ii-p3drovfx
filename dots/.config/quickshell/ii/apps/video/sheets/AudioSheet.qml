pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Dialogs
import QtQuick.Layouts
import qs.modules.common.video
import qs.modules.common.widgets
import qs.services
import qs.video

StyledFlickable {
    id: root

    property var session: null

    readonly property var engine: root.session ? root.session.engine : null
    readonly property var caps: root.session ? root.session.caps : ({})
    readonly property var tracks: (root.engine && root.engine.audioTracks) ? root.engine.audioTracks : []
    readonly property int activeTrack: root.engine ? Number(root.engine.audioTrack || 0) : 0
    property var deviceList: {
        const raw = (root.engine && root.engine.audioDevices) ? root.engine.audioDevices : [];
        const out = [{ name: "auto", description: Translation.tr("Automatic") }];
        for (let i = 0; i < raw.length; i++) {
            const d = raw[i];
            const nm = String(d?.name ?? "");
            if (!nm || nm === "auto")
                continue;
            out.push({ name: nm, description: String(d?.description || nm) });
        }
        return out;
    }
    readonly property string activeDevice: root.engine ? String(root.engine.audioDevice || "auto") : "auto"
    readonly property bool boostOn: Boolean(VideoStore.opt("boost"))

    contentHeight: bodyCol.implicitHeight + 16
    clip: true

    function _cleanMeta(v: var): string {
        const s = String(v ?? "").trim();
        if (!s || /^\d+$/.test(s) || s.toLowerCase() === "und")
            return "";
        return s;
    }

    function _refreshDevices(): void {
        if (root.engine && root.caps.audioDevices && typeof root.engine.refreshAudioDevices === "function")
            root.engine.refreshAudioDevices();
    }

    Component.onCompleted: root._refreshDevices()
    onEngineChanged: root._refreshDevices()

    ColumnLayout {
        id: bodyCol
        width: root.width
        spacing: 6

        SheetRow {
            visible: !root.caps.audioDelay && !root.caps.normalize
            Layout.fillWidth: true
            iconName: "info"
            iconShape: MaterialShape.Shape.SoftBurst
            caption: Translation.tr("Limited controls")
            valueText: Translation.tr("The libmpv engine is needed for full audio controls.")
            wrapValue: true
        }

        SheetRow {
            visible: Boolean(root.caps.tracks)
            Layout.fillWidth: true
            clickable: true
            iconName: "upload_file"
            caption: Translation.tr("External file")
            valueText: Translation.tr("Load audio track…")
            onClicked: audioDialogLoader.active = true
        }

        StyledText {
            visible: Boolean(root.caps.tracks) && root.tracks.length > 0
            Layout.topMargin: 6
            text: Translation.tr("Tracks")
            font.family: VideoStyle.family
            font.pixelSize: 12
            font.variableAxes: VideoStyle.axesStrong
            color: VideoStyle.colSubtext
        }

        Repeater {
            model: root.caps.tracks ? root.tracks : []

            SheetRow {
                required property var modelData
                required property int index
                readonly property int tid: Number(modelData?.id ?? 0)
                readonly property string lang: root._cleanMeta(modelData?.lang)
                readonly property string tTitle: root._cleanMeta(modelData?.title)
                readonly property string codec: root._cleanMeta(modelData?.codec)
                readonly property int ch: Number(modelData?.channels ?? 0)
                readonly property string langName: lang ? VideoStyle.languageName(lang) : ""
                readonly property string displayTitle: langName || tTitle || Translation.tr("Track %1").arg(tid > 0 ? tid : (index + 1))
                readonly property string meta: {
                    const parts = [];
                    if (tTitle && tTitle.toLowerCase() !== lang.toLowerCase() && tTitle.toLowerCase() !== langName.toLowerCase())
                        parts.push(tTitle);
                    if (codec)
                        parts.push(codec.toUpperCase());
                    if (ch > 0)
                        parts.push(Translation.tr("%1 ch").arg(ch));
                    return parts.join(" · ");
                }

                Layout.fillWidth: true
                clickable: true
                selected: root.activeTrack === tid
                iconName: "audiotrack"
                valueText: displayTitle
                subText: meta
                onClicked: {
                    if (!root.engine)
                        return;
                    root.engine.selectAudioTrack(tid);
                    if (root.session)
                        root.session.saveFilePref({ audioTrack: tid });
                }
            }
        }

        SheetStepper {
            visible: Boolean(root.caps.audioDelay)
            Layout.fillWidth: true
            Layout.topMargin: 6
            iconName: "schedule"
            label: Translation.tr("Sync delay")
            value: root.engine ? Number(root.engine.audioDelay || 0) : 0
            step: 0.1
            defaultValue: 0
            onValueEdited: v => {
                if (!root.engine)
                    return;
                root.engine.audioDelay = v;
                if (root.session)
                    root.session.saveFilePref({ audioDelay: v });
            }
            onResetRequested: {
                if (!root.engine)
                    return;
                root.engine.audioDelay = 0;
                if (root.session)
                    root.session.saveFilePref({ audioDelay: 0 });
            }
        }

        SheetToggle {
            visible: Boolean(root.caps.normalize)
            Layout.fillWidth: true
            iconName: "graphic_eq"
            label: Translation.tr("Normalise loudness")
            active: Boolean(VideoStore.opt("normalize"))
            onValueToggled: on => {
                if (root.engine) root.engine.normalize = on;
                VideoStore.set("normalize", on);
            }
        }

        SheetToggle {
            visible: Boolean(root.caps.boost)
            Layout.fillWidth: true
            iconName: "volume_up"
            label: Translation.tr("Allow boost above 100%")
            description: Translation.tr("Raises the maximum volume limit to 150%")
            active: root.boostOn
            onValueToggled: on => {
                VideoStore.set("boost", on);
                if (root.engine) {
                    root.engine.volumeMax = on ? 150 : 100;
                    if (!on && root.engine.volume > 100)
                        root.engine.volume = 100;
                }
            }
        }

        StyledText {
            visible: Boolean(root.caps.audioDevices) && root.deviceList.length > 0
            Layout.topMargin: 6
            text: Translation.tr("Output device")
            font.family: VideoStyle.family
            font.pixelSize: 12
            font.variableAxes: VideoStyle.axesStrong
            color: VideoStyle.colSubtext
        }

        Repeater {
            model: root.caps.audioDevices ? root.deviceList : []

            SheetRow {
                required property var modelData
                readonly property string devName: String(modelData?.name ?? "auto")
                readonly property string devDesc: String(modelData?.description ?? devName)
                Layout.fillWidth: true
                clickable: true
                selected: root.activeDevice === devName
                iconName: "speaker"
                elideMode: Text.ElideMiddle
                valueText: devDesc
                onClicked: {
                    if (root.engine) root.engine.audioDevice = devName;
                    VideoStore.set("audioDevice", devName);
                }
            }
        }
    }

    Loader {
        id: audioDialogLoader
        active: false
        sourceComponent: FileDialog {
            title: Translation.tr("Load audio track")
            nameFilters: ["Audio (*.mka *.flac *.wav *.mp3 *.aac *.opus *.ogg)", "All files (*)"]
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
                    root.session.loadAudioFile(p);
                audioDialogLoader.active = false;
            }
            onRejected: audioDialogLoader.active = false
            Component.onCompleted: open()
        }
    }
}
