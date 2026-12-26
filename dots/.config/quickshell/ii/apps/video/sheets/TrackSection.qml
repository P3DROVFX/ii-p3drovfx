pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Controls
import QtQuick.Layouts
import qs.modules.common
import qs.modules.common.video
import qs.modules.common.widgets
import qs.services
import qs.video

ColumnLayout {
    id: root

    property string sectionTitle: ""
    property string kind: "audio" // "audio" | "subtitles"
    property var tracks: []
    property int activeTrack: 0
    property bool includeOff: false
    property bool offSelected: false
    property bool canAddFile: false
    property string addLabel: Translation.tr("Add file")
    // Extensions the file picker accepts, named when the pointer rests on the button.
    property var addFormats: []
    property bool expanded: false
    property bool _allowEntrance: true
    Component.onCompleted: Qt.callLater(() => { root._allowEntrance = false; })

    signal trackSelected(int trackId)
    signal offSelectedRequested()
    signal addFileRequested()

    readonly property bool isCollapsed: root.tracks.length > 8 && !root.expanded
    readonly property int hiddenCount: Math.max(0, root.tracks.length - root.displayTracks.length)
    readonly property string prefKey: root.kind === "audio" ? "audioLang" : "subLang"

    readonly property var _langMap3: ({
        por: "PT", eng: "EN", spa: "ES", fre: "FR", fra: "FR",
        ger: "DE", deu: "DE", ita: "IT", jpn: "JA", kor: "KO",
        chi: "ZH", zho: "ZH", rus: "RU", ara: "AR", hin: "HI",
        dut: "NL", nld: "NL", pol: "PL", tur: "TR", swe: "SV",
        nor: "NO", nob: "NO", nno: "NO", dan: "DA", fin: "FI",
        ces: "CS", cze: "CS", hun: "HU", ron: "RO", rum: "RO",
        ukr: "UK", ell: "EL", gre: "EL", heb: "HE", tha: "TH",
        vie: "VI", ind: "ID", cat: "CA", hrv: "HR", slk: "SK",
        slo: "SK", bul: "BG", srp: "SR", slv: "SL", lit: "LT",
        lav: "LV", est: "ET", fas: "FA", per: "FA", fil: "TL"
    })

    // The names people know, for the ones FFmpeg spells its own way.
    readonly property var _codecNames: ({
        subrip: "SRT", webvtt: "VTT", mov_text: "TX3G", hdmv_pgs_subtitle: "PGS", dvd_subtitle: "VobSub",
        dvb_subtitle: "DVB", eac3: "E-AC3", pcm_s16le: "PCM", pcm_s24le: "PCM"
    })

    function cleanMeta(v: var): string {
        const s = String(v ?? "").trim();
        if (!s || /^\d+$/.test(s) || s.toLowerCase() === "und")
            return "";
        return s;
    }

    function shortCode(raw: string): string {
        const s = root.cleanMeta(raw).toLowerCase();
        if (!s)
            return "";
        const base = s.split(/[-_]/)[0];
        if (root._langMap3[base])
            return root._langMap3[base];
        if (base.length >= 2 && /^[a-z]+$/.test(base))
            return base.slice(0, 2).toUpperCase();
        return "";
    }

    function _preferredCodes(): var {
        const raw = String(VideoStore.opt(root.prefKey) || "").trim();
        if (!raw)
            return [];
        const parts = raw.split(/[\s,;]+/);
        const out = [];
        for (let i = 0; i < parts.length; i++) {
            const c = root.shortCode(parts[i]);
            if (c && out.indexOf(c) < 0)
                out.push(c);
        }
        return out;
    }

    readonly property var displayTracks: {
        const list = root.tracks || [];
        if (list.length <= 8 || root.expanded)
            return list;

        const maxShown = 6;
        const picked = {};
        let pickedCount = 0;

        // 1. Active track first
        if (root.activeTrack > 0) {
            for (let i = 0; i < list.length; i++) {
                if (Number(list[i]?.id ?? 0) === root.activeTrack) {
                    picked[i] = true;
                    pickedCount++;
                    break;
                }
            }
        }

        // 2. Tracks matching preferred languages
        const prefs = root._preferredCodes();
        if (prefs.length > 0 && pickedCount < maxShown) {
            for (let i = 0; i < list.length && pickedCount < maxShown; i++) {
                if (picked[i])
                    continue;
                const c = root.shortCode(list[i]?.lang ?? "");
                if (c && prefs.indexOf(c) >= 0) {
                    picked[i] = true;
                    pickedCount++;
                }
            }
        }

        // 3. First tracks up to maxShown
        for (let i = 0; i < list.length && pickedCount < maxShown; i++) {
            if (!picked[i]) {
                picked[i] = true;
                pickedCount++;
            }
        }

        // Preserve original file order
        const out = [];
        for (let i = 0; i < list.length; i++) {
            if (picked[i])
                out.push(list[i]);
        }
        return out;
    }

    function buildTrackBadges(t: var): var {
        const out = [];
        const codec = root.cleanMeta(t?.codec).toLowerCase();
        if (codec)
            out.push(root._codecNames[codec] ?? codec.toUpperCase());

        if (root.kind === "audio") {
            const ch = Number(t?.channels ?? 0);
            if (ch === 1)
                out.push(Translation.tr("Mono"));
            else if (ch === 2)
                out.push(Translation.tr("Stereo"));
            else if (ch === 6)
                out.push("5.1");
            else if (ch === 8)
                out.push("7.1");
            else if (ch > 0)
                out.push(Translation.tr("%1 ch").arg(ch));
        }

        const tTitle = root.cleanMeta(t?.title).toLowerCase();
        if (Boolean(t?.external))
            out.push(Translation.tr("External"));
        if (Boolean(t?.forced) || /\bforced\b/.test(tTitle))
            out.push(Translation.tr("Forced"));
        if (Boolean(t?.default) || Boolean(t?.isDefault))
            out.push(Translation.tr("Default"));
        if (/\bcommentary\b/.test(tTitle))
            out.push(Translation.tr("Commentary"));
        if (Boolean(t?.hearingImpaired) || /\bsdh\b/.test(tTitle))
            out.push("SDH");
        return out;
    }

    function _focusAdjacent(cardIdx: int, delta: int): void {
        const total = (root.includeOff ? 1 : 0) + root.displayTracks.length;
        const next = Math.max(0, Math.min(total - 1, cardIdx + delta));
        if (next === cardIdx)
            return;
        if (root.includeOff && next === 0) {
            offCard.forceActiveFocus();
            return;
        }
        const repIdx = root.includeOff ? (next - 1) : next;
        const item = trackRepeater.itemAt(repIdx);
        if (item)
            item.forceActiveFocus();
    }

    spacing: 8

    // Hero header: title + count + Add file tonal pill
    RowLayout {
        Layout.fillWidth: true
        Layout.leftMargin: 2
        Layout.rightMargin: 2
        spacing: 8

        StyledText {
            text: root.sectionTitle
            font.family: Appearance.font.family.title
            font.pixelSize: 17
            font.variableAxes: VideoStyle.axesTitle
            color: VideoStyle.colText
        }

        StyledText {
            visible: root.tracks.length > 0
            text: String(root.tracks.length)
            font.family: VideoStyle.family
            font.pixelSize: 13
            font.variableAxes: VideoStyle.axesDigits
            color: VideoStyle.colSubtext
        }

        Item { Layout.fillWidth: true }

        AbstractButton {
            id: addBtn
            visible: root.canAddFile
            implicitHeight: 32
            implicitWidth: addRow.implicitWidth + 20
            hoverEnabled: true
            focusPolicy: Qt.TabFocus
            padding: 0
            onClicked: root.addFileRequested()

            Accessible.role: Accessible.Button
            Accessible.name: root.addLabel
            Accessible.description: addTip.text

            VideoToolTip {
                id: addTip
                target: addBtn
                active: (addBtn.hovered || addBtn.visualFocus) && !addBtn.down
                text: root.addFormats.length > 0 ? Translation.tr("Formats: %1").arg(root.addFormats.join(", ").toUpperCase()) : ""
                side: "left"  // over the heading; above and below are the tabs and the tracks
                maxTextWidth: 228
            }

            HoverHandler {
                cursorShape: addBtn.enabled ? Qt.PointingHandCursor : Qt.ArrowCursor
            }

            background: Rectangle {
                radius: VideoStyle.pill(height)
                color: addBtn.down
                    ? VideoStyle.colSecondaryContainerActive
                    : (addBtn.hovered ? VideoStyle.colSecondaryContainerHover : VideoStyle.colSecondaryContainer)
                scale: VideoStyle.reducedMotion ? 1.0 : (addBtn.down ? 0.95 : 1.0)
                Behavior on color {
                    enabled: !VideoStyle.reducedMotion
                    ColorAnimation {
                        duration: VideoStyle.durationFast
                        easing.type: Easing.BezierSpline
                        easing.bezierCurve: VideoStyle.curveFast
                    }
                }
                Behavior on scale {
                    enabled: !VideoStyle.reducedMotion
                    NumberAnimation {
                        duration: VideoStyle.durationSmall
                        easing.type: Easing.BezierSpline
                        easing.bezierCurve: VideoStyle.curveSmall
                    }
                }
            }

            contentItem: Item {
                Row {
                    id: addRow
                    anchors.centerIn: parent
                    spacing: 5

                    MaterialSymbol {
                        anchors.verticalCenter: parent.verticalCenter
                        text: "upload_file"
                        iconSize: 16
                        color: VideoStyle.colOnSecondaryContainer
                    }

                    StyledText {
                        anchors.verticalCenter: parent.verticalCenter
                        text: root.addLabel
                        font.family: VideoStyle.family
                        font.pixelSize: 12
                        font.variableAxes: VideoStyle.axesStrong
                        color: VideoStyle.colOnSecondaryContainer
                    }
                }
            }
        }
    }

    // Connected group of track cards
    Item {
        id: cardsClip
        Layout.fillWidth: true
        implicitHeight: cardsCol.implicitHeight
        clip: true

        Behavior on implicitHeight {
            enabled: !root._allowEntrance && !VideoStyle.reducedMotion
            NumberAnimation {
                duration: VideoStyle.durationDefault
                easing.type: Easing.BezierSpline
                easing.bezierCurve: VideoStyle.curveDefault
            }
        }

        ColumnLayout {
            id: cardsCol
            anchors.left: parent.left
            anchors.right: parent.right
            anchors.top: parent.top
            spacing: 3

            TrackCard {
                id: offCard
                visible: root.includeOff
                Layout.fillWidth: true
                isOff: true
                isFirst: true
                isLast: root.displayTracks.length === 0
                selected: root.offSelected
                playEntrance: root._allowEntrance
                enterDelay: 0
                fallbackIcon: "subtitles_off"
                titleText: Translation.tr("Off")
                onClicked: root.offSelectedRequested()
                Keys.onDownPressed: event => {
                    root._focusAdjacent(0, 1);
                    event.accepted = true;
                }
            }

            Repeater {
                id: trackRepeater
                model: root.displayTracks

                TrackCard {
                    required property var modelData
                    required property int index

                    readonly property int tid: Number(modelData?.id ?? 0)
                    readonly property string rawLang: root.cleanMeta(modelData?.lang)
                    readonly property string shortLang: root.shortCode(rawLang)
                    readonly property string langName: rawLang ? VideoStyle.languageName(rawLang) : ""
                    readonly property string tTitle: root.cleanMeta(modelData?.title)
                    readonly property int groupIdx: root.includeOff ? (index + 1) : index

                    Layout.fillWidth: true
                    isFirst: !root.includeOff && index === 0
                    isLast: index === root.displayTracks.length - 1
                    selected: !root.offSelected && root.activeTrack === tid && tid > 0
                    playEntrance: root._allowEntrance && groupIdx < 8
                    enterDelay: Math.min(groupIdx, 7) * 20
                    langCode: shortLang
                    fallbackIcon: root.kind === "audio" ? "audiotrack" : "subtitles"
                    titleText: langName || tTitle || Translation.tr("Track %1").arg(tid > 0 ? tid : (index + 1))
                    subtitleText: (langName && tTitle && tTitle.toLowerCase() !== rawLang.toLowerCase() && tTitle.toLowerCase() !== langName.toLowerCase()) ? tTitle : ""
                    badges: root.buildTrackBadges(modelData)
                    onClicked: root.trackSelected(tid)

                    Keys.onUpPressed: event => {
                        root._focusAdjacent(groupIdx, -1);
                        event.accepted = true;
                    }
                    Keys.onDownPressed: event => {
                        root._focusAdjacent(groupIdx, 1);
                        event.accepted = true;
                    }
                }
            }
        }
    }

    // Collapse/expand row when > 8 tracks
    AbstractButton {
        id: expandBtn
        visible: root.tracks.length > 8
        Layout.fillWidth: true
        implicitHeight: 38
        hoverEnabled: true
        focusPolicy: Qt.TabFocus
        padding: 0
        onClicked: root.expanded = !root.expanded

        HoverHandler {
            cursorShape: Qt.PointingHandCursor
        }

        background: Rectangle {
            radius: VideoStyle.pill(height)
            color: expandBtn.down
                ? VideoStyle.colFieldHover
                : (expandBtn.hovered ? VideoStyle.colFieldHover : VideoStyle.colField)
            scale: VideoStyle.reducedMotion ? 1.0 : (expandBtn.down ? 0.98 : 1.0)
            Behavior on color {
                enabled: !VideoStyle.reducedMotion
                ColorAnimation {
                    duration: VideoStyle.durationFast
                    easing.type: Easing.BezierSpline
                    easing.bezierCurve: VideoStyle.curveFast
                }
            }
            Behavior on scale {
                enabled: !VideoStyle.reducedMotion
                NumberAnimation {
                    duration: VideoStyle.durationSmall
                    easing.type: Easing.BezierSpline
                    easing.bezierCurve: VideoStyle.curveSmall
                }
            }
        }

        contentItem: Item {
            Row {
                anchors.centerIn: parent
                spacing: 6

                MaterialSymbol {
                    anchors.verticalCenter: parent.verticalCenter
                    text: "expand_more"
                    rotation: root.expanded ? 180 : 0
                    iconSize: 18
                    color: VideoStyle.colPrimary

                    Behavior on rotation {
                        enabled: !VideoStyle.reducedMotion
                        NumberAnimation {
                            duration: VideoStyle.durationDefault
                            easing.type: Easing.BezierSpline
                            easing.bezierCurve: VideoStyle.curveDefault
                        }
                    }
                }

                StyledText {
                    anchors.verticalCenter: parent.verticalCenter
                    text: root.expanded
                        ? Translation.tr("Show fewer")
                        : Translation.tr("Show all %1").arg(root.tracks.length)
                    font.family: VideoStyle.family
                    font.pixelSize: 12
                    font.variableAxes: VideoStyle.axesStrong
                    color: VideoStyle.colPrimary
                }
            }
        }
    }
}
