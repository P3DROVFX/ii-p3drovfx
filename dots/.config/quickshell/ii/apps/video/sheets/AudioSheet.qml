pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Layouts
import qs.modules.common.video
import qs.modules.common.widgets
import qs.services
import ".."
import qs.video
import "../logic/VideoUtils.js" as Utils

StyledFlickable {
    id: root

    property var session: null

    readonly property var engine: root.session ? root.session.engine : null
    readonly property var caps: root.session ? root.session.caps : ({})
    readonly property var tracks: (root.engine && root.engine.audioTracks) ? root.engine.audioTracks : []
    readonly property int activeTrack: root.engine ? Number(root.engine.audioTrack || 0) : 0
    readonly property string activeDevice: root.engine ? String(root.engine.audioDevice || "auto") : "auto"
    readonly property bool boostOn: Boolean(VideoStore.opt("boost"))
    readonly property bool hasAdjustments: Boolean(root.caps.audioDelay || root.caps.normalize || root.caps.boost)

    VideoAudioOutputs {
        id: audioOutputs
        engine: root.engine
        active: Boolean(root.caps.audioDevices)
    }

    contentHeight: bodyCol.implicitHeight + 12

    ColumnLayout {
        id: bodyCol
        width: root.width
        spacing: 8

        SheetRow {
            visible: !root.caps.audioDelay && !root.caps.normalize
            Layout.fillWidth: true
            iconName: "info"
            iconShape: MaterialShape.Shape.SoftBurst
            caption: Translation.tr("Limited controls")
            valueText: Translation.tr("The libmpv engine is needed for full audio controls.")
            wrapValue: true
        }

        TrackSection {
            visible: Boolean(root.caps.tracks)
            Layout.fillWidth: true
            sectionTitle: Translation.tr("Tracks")
            kind: "audio"
            tracks: root.tracks
            activeTrack: root.activeTrack
            canAddFile: Boolean(root.caps.tracks)
            addLabel: Translation.tr("Add file")
            addFormats: Utils.AUDIO_FORMATS
            onAddFileRequested: {
                if (root.session?.window?.pickAudio)
                    root.session.window.pickAudio();
            }
            onTrackSelected: tid => {
                if (!root.engine)
                    return;
                root.engine.selectAudioTrack(tid);
                if (root.session)
                    root.session.saveFilePref({ audioTrack: tid });
            }
        }

        SheetLabel {
            visible: root.hasAdjustments
            text: Translation.tr("Adjustments")
        }

        SheetStepper {
            visible: Boolean(root.caps.audioDelay)
            Layout.fillWidth: true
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

        SheetLabel {
            visible: Boolean(root.caps.audioDevices) && audioOutputs.outputs.length > 0
            text: Translation.tr("Output device")
        }

        ColumnLayout {
            visible: Boolean(root.caps.audioDevices) && audioOutputs.outputs.length > 0
            Layout.fillWidth: true
            spacing: 4

            Repeater {
                model: root.caps.audioDevices ? audioOutputs.outputs : []

                SheetRow {
                    required property var modelData
                    readonly property string devName: String(modelData?.name ?? "auto")
                    readonly property string devLabel: String(modelData?.label || devName)
                    readonly property string devDetail: String(modelData?.detail ?? "")
                    readonly property string devIcon: String(modelData?.icon || "speaker")
                    Layout.fillWidth: true
                    compact: true
                    clickable: true
                    selected: root.activeDevice === devName
                    iconName: devIcon
                    elideMode: Text.ElideMiddle
                    valueText: devLabel
                    subText: devDetail
                    onClicked: {
                        if (root.engine) root.engine.audioDevice = devName;
                        VideoStore.set("audioDevice", devName);
                    }
                }
            }
        }
    }
}
