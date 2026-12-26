pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Layouts
import qs.modules.common.video
import qs.modules.common.widgets
import qs.services
import qs.video

Item {
    id: root

    property var session: null
    property real layoutWidth: width
    property bool isFavorite: false

    signal backRequested()
    signal closeRequested()
    signal menuRequested(real globalX, real globalY)

    readonly property bool compact: root.layoutWidth < 720
    readonly property var current: VideoStore.current
    readonly property string titleText: root.current ? String(root.current.title || "") : ""
    property bool _titleReady: false
    property string _shownTitle: titleText
    property real _titleOpacity: 1.0
    Component.onCompleted: Qt.callLater(() => { root._titleReady = true; })
    onTitleTextChanged: {
        if (!root._titleReady || VideoStyle.reducedMotion) {
            titleFadeAnim.stop();
            root._shownTitle = root.titleText;
            root._titleOpacity = 1.0;
            return;
        }
        titleFadeAnim.restart();
    }

    SequentialAnimation {
        id: titleFadeAnim
        NumberAnimation {
            target: root
            property: "_titleOpacity"
            to: 0.0
            duration: Math.max(0, Math.round(VideoStyle.durationExit / 2))
            easing.type: Easing.BezierSpline
            easing.bezierCurve: VideoStyle.curveExit
        }
        ScriptAction {
            script: root._shownTitle = root.titleText
        }
        NumberAnimation {
            target: root
            property: "_titleOpacity"
            to: 1.0
            duration: VideoStyle.durationFast
            easing.type: Easing.BezierSpline
            easing.bezierCurve: VideoStyle.curveEnter
        }
    }
    readonly property real _leftOverhead: 4 + 44 + 6 + 16
    readonly property real _maxLeftWidth: Math.max(120, root.width - rightPill.width - 16)
    readonly property real _availTextWidth: Math.max(40, root._maxLeftWidth - root._leftOverhead)

    readonly property var metaParts: {
        const parts = [];
        if (root.current && root.current.folder) {
            const raw = String(root.current.folder).replace(/\/+$/, "");
            const slash = raw.lastIndexOf("/");
            const name = slash >= 0 ? raw.slice(slash + 1) : raw;
            if (name)
                parts.push(name);
        }
        const e = root.session ? root.session.engine : null;
        if (e && e.videoHeight > 0)
            parts.push(e.videoHeight + "p");
        const _ = VideoQueue.rev;
        if (VideoQueue.items && VideoQueue.items.length > 1)
            parts.push(Translation.tr("%1 of %2").arg(VideoQueue.index + 1).arg(VideoQueue.items.length));
        if (e && e.chapters && e.chapter >= 0 && e.chapter < e.chapters.length) {
            const ch = e.chapters[e.chapter];
            if (ch && ch.title)
                parts.push(String(ch.title));
        }
        return parts;
    }

    readonly property string _metaFull: root.metaParts.join(" · ")
    readonly property string _metaNoChapter: {
        const e = root.session ? root.session.engine : null;
        const hasCh = Boolean(e && e.chapters && e.chapter >= 0 && e.chapter < e.chapters.length && e.chapters[e.chapter]?.title);
        const list = hasCh ? root.metaParts.slice(0, -1) : root.metaParts;
        return list.join(" · ");
    }
    readonly property string _metaBase: {
        const _ = VideoQueue.rev;
        const hasCount = Boolean(VideoQueue.items && VideoQueue.items.length > 1);
        const e = root.session ? root.session.engine : null;
        const hasCh = Boolean(e && e.chapters && e.chapter >= 0 && e.chapter < e.chapters.length && e.chapters[e.chapter]?.title);
        let list = root.metaParts;
        if (hasCh)
            list = list.slice(0, -1);
        if (hasCount && list.length > 0)
            list = list.slice(0, -1);
        return list.join(" · ");
    }

    // Drop chapter first, then queue count when space is short
    readonly property string metaText: {
        if (!root._metaFull)
            return "";
        if (metaFullMeasure.implicitWidth <= root._availTextWidth)
            return root._metaFull;
        if (root._metaNoChapter && metaNoChMeasure.implicitWidth <= root._availTextWidth)
            return root._metaNoChapter;
        return root._metaBase || root._metaNoChapter || root._metaFull;
    }

    // Unclipped hidden Text probes measure exact variable-font width without binding loops
    StyledText {
        id: titleMeasure
        visible: false
        text: root.titleText || Translation.tr("Video")
        font.family: VideoStyle.family
        font.pixelSize: 17
        font.variableAxes: VideoStyle.axesTitle
    }
    StyledText {
        id: metaFullMeasure
        visible: false
        text: root._metaFull
        font.family: VideoStyle.family
        font.pixelSize: 12
        font.variableAxes: VideoStyle.axesText
    }
    StyledText {
        id: metaNoChMeasure
        visible: false
        text: root._metaNoChapter
        font.family: VideoStyle.family
        font.pixelSize: 12
        font.variableAxes: VideoStyle.axesText
    }
    StyledText {
        id: metaShownMeasure
        visible: false
        text: root.metaText
        font.family: VideoStyle.family
        font.pixelSize: 12
        font.variableAxes: VideoStyle.axesText
    }

    implicitHeight: 52

    // Left pill: back + title + meta
    Rectangle {
        id: leftPill
        anchors.left: parent.left
        anchors.verticalCenter: parent.verticalCenter
        height: 52
        readonly property real desiredTextWidth: Math.ceil(Math.max(titleMeasure.implicitWidth, metaShownMeasure.implicitWidth))
        width: Math.min(root._maxLeftWidth, Math.max(120, desiredTextWidth + root._leftOverhead))
        radius: VideoStyle.pill(height)
        color: VideoStyle.colPill

        RowLayout {
            id: leftRow
            anchors.fill: parent
            anchors.leftMargin: 4
            anchors.rightMargin: 16
            spacing: 6

            VideoIconButton {
                size: 44
                iconName: "arrow_back"
                tooltipText: Translation.tr("Back (Esc)")
                onClicked: root.backRequested()
            }

            ColumnLayout {
                Layout.fillWidth: true
                Layout.minimumWidth: 0
                spacing: 0

                StyledText {
                    id: titleTextItem
                    Layout.fillWidth: true
                    text: root._shownTitle || Translation.tr("Video")
                    opacity: root._titleOpacity
                    elide: Text.ElideRight
                    font.family: VideoStyle.family
                    font.pixelSize: 17
                    font.variableAxes: VideoStyle.axesTitle
                    color: VideoStyle.colText
                }

                StyledText {
                    id: metaTextItem
                    visible: root.metaText.length > 0
                    Layout.fillWidth: true
                    text: root.metaText
                    opacity: root._titleOpacity
                    elide: Text.ElideRight
                    font.family: VideoStyle.family
                    font.pixelSize: 12
                    font.variableAxes: VideoStyle.axesText
                    color: VideoStyle.colSubtext
                }
            }
        }
    }

    // Right pill: actions
    Rectangle {
        id: rightPill
        anchors.right: parent.right
        anchors.verticalCenter: parent.verticalCenter
        height: 52
        width: rightRow.implicitWidth + 8
        radius: VideoStyle.pill(height)
        color: VideoStyle.colPill

        Row {
            id: rightRow
            anchors.centerIn: parent
            spacing: 2

            VideoIconButton {
                visible: !root.compact
                size: 44
                iconName: root.isFavorite ? "favorite" : "favorite_border"
                iconFill: root.isFavorite ? 1 : 0
                checked: root.isFavorite
                tooltipText: root.isFavorite ? Translation.tr("Remove from favourites") : Translation.tr("Add to favourites")
                onClicked: if (root.session) root.session.toggleFav()
            }

            VideoIconButton {
                size: 44
                iconName: "queue_music"
                checked: VideoStore.sheet === "queue"
                tooltipText: Translation.tr("Queue (P)")
                onClicked: if (root.session) root.session.toggleSheet("queue")
            }

            VideoIconButton {
                visible: !root.compact
                size: 44
                iconName: "tune"
                checked: VideoStore.sheet !== "" && VideoStore.sheet !== "queue"
                tooltipText: Translation.tr("Player controls")
                onClicked: {
                    if (root.session)
                        root.session.toggleSheet(VideoStore.sheet && VideoStore.sheet !== "queue" ? VideoStore.sheet : "picture");
                }
            }

            VideoIconButton {
                visible: !root.compact
                size: 44
                iconName: "picture_in_picture_alt"
                tooltipText: Translation.tr("Picture-in-Picture (Ctrl+P)")
                onClicked: if (root.session) root.session.togglePip()
            }

            VideoIconButton {
                id: moreBtn
                size: 44
                iconName: "more_vert"
                tooltipText: Translation.tr("More")
                onClicked: {
                    const p = moreBtn.mapToItem(null, moreBtn.width / 2, moreBtn.height + 6);
                    root.menuRequested(p.x, p.y);
                }
            }

            VideoIconButton {
                size: 44
                iconName: "close"
                tooltipText: Translation.tr("Close (Ctrl+W)")
                onClicked: root.closeRequested()
            }
        }
    }
}
