pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Controls
import QtQuick.Layouts
import Qt.labs.qmlmodels
import Quickshell
import Quickshell.Widgets
import qs.modules.common.functions
import qs.modules.common.widgets
import qs.services
import qs.texteditor
import "../logic/TeMarkdown.js" as TeMarkdown
import "../logic/TeText.js" as TeText

/**
 * Virtualized Markdown Preview pane (§5.9).
 *
 * - Re-parses with 150 ms debounce ONLY while visible and not a large file.
 * - Uses ListView + DelegateChooser + reuseItems for low RAM on large docs.
 * - Supports interactive task checkboxes, link activation, relative images,
 *   Split scroll sync, and read-only "Compare with disk" view.
 */
Item {
    id: root

    required property TeStore store
    readonly property TeDocument doc: store.activeDoc
    readonly property bool isCompareMode: Boolean(doc && doc.compareActive)

    property var blocks: []
    property bool _syncingScroll: false

    signal previewScrolledToLine0(int line0)

    function scrollToSourceLine0(line0: int): void {
        if (!root.visible || root._syncingScroll || root.blocks.length === 0)
            return;
        const idx = TeMarkdown.blockIndexForLine(root.blocks, line0);
        if (idx < 0)
            return;
        root._syncingScroll = true;
        listView.positionViewAtIndex(idx, ListView.Beginning);
        syncRelease.restart();
    }

    function _reparse(): void {
        if (!root.visible || !root.doc || root.doc.isEmptyTab) {
            root.blocks = [];
            return;
        }
        if (root.doc.largeFile && !root.isCompareMode) {
            root.blocks = [];
            return;
        }
        const src = root.isCompareMode
            ? root.doc.externalDiskText
            : root.store.getDocumentText(root.doc.docId);
        root.blocks = TeMarkdown.parseBlocks(src);
    }

    function _activateLink(url: string): void {
        const s = String(url ?? "").trim();
        if (!s)
            return;
        if (s.indexOf("http://") === 0 || s.indexOf("https://") === 0) {
            Qt.openUrlExternally(s);
            return;
        }
        const baseDir = root.doc && root.doc.path ? TeText.dirName(root.doc.path) : "";
        const resolved = s.charAt(0) === "/" ? s : (baseDir ? (baseDir + "/" + s) : s);
        if (TeText.isMarkdownPath(resolved)) {
            root.store.openPath(resolved);
            return;
        }
        Quickshell.execDetached(["xdg-open", resolved]);
    }

    function _resolveImageSource(src: string): string {
        const s = String(src ?? "").trim();
        if (!s)
            return "";
        if (s.indexOf("://") >= 0)
            return s;
        if (s.charAt(0) === "/")
            return "file://" + s;
        const baseDir = root.doc && root.doc.path ? TeText.dirName(root.doc.path) : "";
        return baseDir ? ("file://" + baseDir + "/" + s) : "";
    }

    onVisibleChanged: {
        if (visible)
            parseDebounce.restart();
    }

    Connections {
        target: root.doc
        function onRevisionChanged(): void {
            if (root.visible)
                parseDebounce.restart();
        }
        function onCompareActiveChanged(): void {
            if (root.visible)
                parseDebounce.restart();
        }
        function onTextSnapshotChanged(): void {
            if (root.visible)
                parseDebounce.restart();
        }
    }

    onDocChanged: {
        if (root.visible)
            parseDebounce.restart();
    }

    Timer {
        id: parseDebounce
        interval: 150
        repeat: false
        onTriggered: root._reparse()
    }

    Timer {
        id: syncRelease
        interval: 120
        repeat: false
        onTriggered: root._syncingScroll = false
    }

    // Header pill when comparing against disk version
    Rectangle {
        id: compareHeader
        visible: root.isCompareMode
        anchors.top: parent.top
        anchors.left: parent.left
        anchors.right: parent.right
        anchors.margins: 16
        height: 40
        radius: TeStyle.pill(height)
        color: TeStyle.colTertiaryContainer
        z: 5

        StyledText {
            anchors.centerIn: parent
            text: Translation.tr("Disk version (read-only)")
            font.family: TeStyle.fontMain
            font.pixelSize: TeStyle.sizeButton
            font.weight: Font.DemiBold
            color: TeStyle.colOnTertiaryContainer
        }
    }

    // Large file fallback notice
    ColumnLayout {
        visible: Boolean(root.doc && root.doc.largeFile && !root.isCompareMode)
        anchors.centerIn: parent
        spacing: 12

        TeShapeBadge {
            Layout.alignment: Qt.AlignHCenter
            badgeSize: 48
            icon: "speed"
            iconSize: 24
            colBackground: TeStyle.colTertiaryContainer
            colIcon: TeStyle.colOnTertiaryContainer
        }

        StyledText {
            Layout.alignment: Qt.AlignHCenter
            text: Translation.tr("Preview paused for large file (> 2 MB)")
            font.family: TeStyle.fontMain
            font.pixelSize: TeStyle.sizeCardTitle
            font.weight: Font.DemiBold
            color: TeStyle.colOnPane
        }
    }

    readonly property real columnMaxWidth: Math.max(240, root.width - 48)

    ListView {
        id: listView
        visible: !Boolean(root.doc && root.doc.largeFile && !root.isCompareMode)
        anchors.fill: parent
        topMargin: root.isCompareMode ? 68 : 24
        bottomMargin: 72
        clip: true
        spacing: 12
        reuseItems: true
        cacheBuffer: Math.max(400, height)
        boundsBehavior: Flickable.StopAtBounds
        model: root.blocks

        onContentYChanged: {
            if (!root._syncingScroll && root.visible && count > 0) {
                const idx = indexAt(width / 2, contentY + 8);
                if (idx >= 0 && idx < root.blocks.length)
                    root.previewScrolledToLine0(root.blocks[idx].startLine);
            }
        }

        TouchpadScrollHandler {
            flickable: listView
        }

        ScrollBar.vertical: ScrollBar {
            policy: ScrollBar.AsNeeded
        }

        delegate: DelegateChooser {
            role: "type"

            // ── Heading ─────────────────────────────────────────────────
            DelegateChoice {
                roleValue: "heading"
                Item {
                    required property var modelData
                    width: listView.width
                    height: hText.implicitHeight + (modelData.level === 1 ? 14 : 8)

                    StyledText {
                        id: hText
                        width: root.columnMaxWidth
                        x: Math.round((parent.width - width) / 2)
                        y: modelData.level === 1 ? 8 : 4
                        text: String(modelData.text ?? "")
                        textFormat: Text.MarkdownText
                        wrapMode: Text.WordWrap
                        font.family: TeStyle.fontTitle
                        font.pixelSize: modelData.level === 1 ? 40 : (modelData.level === 2 ? 24 : (modelData.level === 3 ? 18 : 16))
                        font.weight: modelData.level === 1 ? Font.Bold : Font.DemiBold
                        lineHeight: modelData.level === 1 ? 1.15 : 1.3
                        color: TeStyle.colOnPane
                        onLinkActivated: link => root._activateLink(link)
                    }
                }
            }

            // ── Paragraph ───────────────────────────────────────────────
            DelegateChoice {
                roleValue: "paragraph"
                Item {
                    required property var modelData
                    width: listView.width
                    height: pText.implicitHeight

                    StyledText {
                        id: pText
                        width: root.columnMaxWidth
                        x: Math.round((parent.width - width) / 2)
                        text: String(modelData.text ?? "")
                        textFormat: Text.MarkdownText
                        wrapMode: Text.WordWrap
                        font.family: TeStyle.fontMain
                        font.pixelSize: 16
                        lineHeight: 1.625
                        color: TeStyle.colOnPane
                        onLinkActivated: link => root._activateLink(link)
                    }
                }
            }

            // ── Task list item (interactive checkbox) ───────────────────
            DelegateChoice {
                roleValue: "task"
                Item {
                    id: taskWrap
                    required property var modelData
                    width: listView.width
                    height: taskCard.height

                    Rectangle {
                        id: taskCard
                        width: root.columnMaxWidth - Math.min(80, (taskWrap.modelData.indent || 0) * 20)
                        x: Math.round((parent.width - root.columnMaxWidth) / 2) + Math.min(80, (taskWrap.modelData.indent || 0) * 20)
                        height: Math.max(44, taskRow.implicitHeight + 16)
                        radius: TeStyle.radiusSmall
                        color: TeStyle.colControl

                        MouseArea {
                            anchors.fill: parent
                            enabled: !root.isCompareMode && Boolean(root.doc && !root.doc.readOnly)
                            cursorShape: enabled ? Qt.PointingHandCursor : Qt.ArrowCursor
                            onClicked: {
                                if (root.doc)
                                    root.store.toggleTask(root.doc.docId, taskWrap.modelData.startLine);
                            }
                        }

                        RowLayout {
                            id: taskRow
                            anchors.left: parent.left
                            anchors.right: parent.right
                            anchors.verticalCenter: parent.verticalCenter
                            anchors.leftMargin: 12
                            anchors.rightMargin: 12
                            spacing: 10

                            MaterialSymbol {
                                width: 20
                                height: 20
                                iconSize: 20
                                text: taskWrap.modelData.checked ? "check_box" : "check_box_outline_blank"
                                fill: taskWrap.modelData.checked ? 1 : 0
                                horizontalAlignment: Text.AlignHCenter
                                verticalAlignment: Text.AlignVCenter
                                color: taskWrap.modelData.checked ? TeStyle.colPrimary : TeStyle.colSubtext
                            }

                            StyledText {
                                Layout.fillWidth: true
                                text: String(taskWrap.modelData.text ?? "")
                                textFormat: Text.MarkdownText
                                wrapMode: Text.WordWrap
                                font.family: TeStyle.fontMain
                                font.pixelSize: 15
                                font.strikeout: Boolean(taskWrap.modelData.checked)
                                color: taskWrap.modelData.checked ? TeStyle.colSubtext : TeStyle.colOnControl
                                onLinkActivated: link => root._activateLink(link)
                            }
                        }
                    }
                }
            }

            // ── Bullet / numbered list ──────────────────────────────────
            DelegateChoice {
                roleValue: "list"
                Item {
                    id: listWrap
                    required property var modelData
                    width: listView.width
                    height: listCol.implicitHeight

                    ColumnLayout {
                        id: listCol
                        width: root.columnMaxWidth
                        x: Math.round((parent.width - width) / 2)
                        spacing: 6

                        Repeater {
                            model: listWrap.modelData.items ?? []
                            delegate: RowLayout {
                                required property var modelData
                                Layout.fillWidth: true
                                Layout.leftMargin: Math.min(80, (modelData.indent || 0) * 20)
                                spacing: 10

                                StyledText {
                                    Layout.alignment: Qt.AlignTop
                                    text: modelData.ordered ? (modelData.number + ".") : "•"
                                    font.family: TeStyle.fontMain
                                    font.pixelSize: 16
                                    font.weight: Font.DemiBold
                                    color: TeStyle.colPrimary
                                }

                                StyledText {
                                    Layout.fillWidth: true
                                    text: String(modelData.text ?? "")
                                    textFormat: Text.MarkdownText
                                    wrapMode: Text.WordWrap
                                    font.family: TeStyle.fontMain
                                    font.pixelSize: 16
                                    lineHeight: 1.55
                                    color: TeStyle.colOnPane
                                    onLinkActivated: link => root._activateLink(link)
                                }
                            }
                        }
                    }
                }
            }

            // ── Blockquote ──────────────────────────────────────────────
            DelegateChoice {
                roleValue: "quote"
                Item {
                    id: quoteWrap
                    required property var modelData
                    width: listView.width
                    height: quoteCard.height

                    Rectangle {
                        id: quoteCard
                        width: root.columnMaxWidth
                        x: Math.round((parent.width - width) / 2)
                        height: quoteRow.implicitHeight + 28
                        radius: TeStyle.radiusLarge
                        color: TeStyle.colTertiaryContainer

                        RowLayout {
                            id: quoteRow
                            anchors.fill: parent
                            anchors.margins: 14
                            spacing: 12

                            MaterialSymbol {
                                Layout.alignment: Qt.AlignTop
                                width: 22
                                height: 22
                                iconSize: 22
                                text: "format_quote"
                                fill: 1
                                color: TeStyle.colOnTertiaryContainer
                            }

                            StyledText {
                                Layout.fillWidth: true
                                text: String(quoteWrap.modelData.text ?? "")
                                textFormat: Text.MarkdownText
                                wrapMode: Text.WordWrap
                                font.family: TeStyle.fontMain
                                font.pixelSize: 15
                                lineHeight: 1.55
                                color: TeStyle.colOnTertiaryContainer
                                onLinkActivated: link => root._activateLink(link)
                            }
                        }
                    }
                }
            }

            // ── Fenced code / math block ────────────────────────────────
            DelegateChoice {
                roleValue: "code"
                Item {
                    id: codeWrap
                    required property var modelData
                    width: listView.width
                    height: codeCard.height

                    Rectangle {
                        id: codeCard
                        width: root.columnMaxWidth
                        x: Math.round((parent.width - width) / 2)
                        height: codeCol.implicitHeight + 28
                        radius: TeStyle.radiusLarge
                        color: TeStyle.colField

                        ColumnLayout {
                            id: codeCol
                            anchors.fill: parent
                            anchors.margins: 14
                            spacing: 8

                            RowLayout {
                                Layout.fillWidth: true

                                StyledText {
                                    Layout.fillWidth: true
                                    text: String(codeWrap.modelData.lang || "code").toUpperCase()
                                    font.family: TeStyle.fontMono
                                    font.pixelSize: TeStyle.sizeCaptionBold
                                    font.weight: Font.DemiBold
                                    color: TeStyle.colSubtext
                                }

                                TeIconButton {
                                    symbol: "content_copy"
                                    iconSize: 16
                                    variant: "ghost"
                                    implicitWidth: 32
                                    implicitHeight: 32
                                    tooltip: Translation.tr("Copy code")
                                    onClicked: {
                                        Quickshell.clipboardText = String(codeWrap.modelData.text ?? "");
                                        root.store.showToast(Translation.tr("Code copied"));
                                    }
                                }
                            }

                            StyledText {
                                Layout.fillWidth: true
                                text: String(codeWrap.modelData.text ?? "")
                                textFormat: Text.PlainText
                                wrapMode: Text.WrapAnywhere
                                font.family: TeStyle.fontMono
                                font.pixelSize: 14
                                lineHeight: 1.45
                                color: TeStyle.colOnSurface
                            }
                        }
                    }
                }
            }

            DelegateChoice {
                roleValue: "math"
                Item {
                    id: mathWrap
                    required property var modelData
                    width: listView.width
                    height: mathCard.height

                    Rectangle {
                        id: mathCard
                        width: root.columnMaxWidth
                        x: Math.round((parent.width - width) / 2)
                        height: mathText.implicitHeight + 28
                        radius: TeStyle.radiusLarge
                        color: TeStyle.colField

                        StyledText {
                            id: mathText
                            anchors.fill: parent
                            anchors.margins: 14
                            text: String(mathWrap.modelData.text ?? "")
                            textFormat: Text.PlainText
                            wrapMode: Text.WrapAnywhere
                            font.family: TeStyle.fontMono
                            font.pixelSize: 14
                            color: TeStyle.colOnSurface
                        }
                    }
                }
            }

            // ── Table ───────────────────────────────────────────────────
            DelegateChoice {
                roleValue: "table"
                Item {
                    id: tblWrap
                    required property var modelData
                    width: listView.width
                    height: tableCard.implicitHeight

                    readonly property real cellPadX: 12
                    readonly property real cellPadY: 10
                    readonly property var headers: tblWrap.modelData.headers ?? []
                    readonly property var alignments: tblWrap.modelData.alignments ?? []
                    readonly property var rows: tblWrap.modelData.rows ?? []
                    readonly property var colWidths: TeMarkdown.computeTableColumnWidths(
                        tblWrap.headers,
                        tblWrap.rows,
                        root.columnMaxWidth,
                        tblWrap.cellPadX
                    )
                    readonly property var colOffsets: {
                        const out = [];
                        let acc = 0;
                        for (let i = 0; i < tblWrap.colWidths.length; i++) {
                            out.push(acc);
                            acc += tblWrap.colWidths[i];
                        }
                        return out;
                    }
                    readonly property real tableTotalWidth: {
                        let total = 0;
                        for (let i = 0; i < tblWrap.colWidths.length; i++)
                            total += tblWrap.colWidths[i];
                        return Math.max(root.columnMaxWidth, total);
                    }
                    readonly property color colGridLine: ColorUtils.applyAlpha(TeStyle.colDashed, 0.4)
                    readonly property color colHeaderDivider: ColorUtils.applyAlpha(TeStyle.colDashed, 0.65)
                    readonly property color colRowAlt: ColorUtils.mix(TeStyle.colControl, TeStyle.colPane, 0.45)

                    function alignmentOf(col: int): int {
                        const a = String(tblWrap.alignments[col] ?? "left");
                        if (a === "center")
                            return Text.AlignHCenter;
                        if (a === "right")
                            return Text.AlignRight;
                        return Text.AlignLeft;
                    }

                    ClippingRectangle {
                        id: tableCard
                        width: root.columnMaxWidth
                        x: Math.round((parent.width - width) / 2)
                        implicitHeight: tableFlick.height
                        height: implicitHeight
                        radius: TeStyle.radiusNormal
                        color: TeStyle.colControl

                        Flickable {
                            id: tableFlick
                            width: parent.width
                            height: tableInner.implicitHeight + (horizontalBar.visible ? 10 : 0)
                            contentWidth: tableInner.width
                            contentHeight: tableInner.implicitHeight
                            flickableDirection: Flickable.HorizontalFlick
                            boundsBehavior: Flickable.StopAtBounds
                            interactive: contentWidth > width + 1
                            clip: true

                            TouchpadScrollHandler {
                                flickable: tableFlick
                                orientation: Qt.Horizontal
                            }

                            ScrollBar.horizontal: ScrollBar {
                                id: horizontalBar
                                policy: tableFlick.contentWidth > tableFlick.width + 1 ? ScrollBar.AsNeeded : ScrollBar.AlwaysOff
                            }

                            Item {
                                id: tableInner
                                width: tblWrap.tableTotalWidth
                                implicitHeight: tableRowsCol.implicitHeight
                                height: implicitHeight

                                Column {
                                    id: tableRowsCol
                                    width: parent.width
                                    spacing: 0

                                    // Header row
                                    Rectangle {
                                        id: headerBg
                                        width: tableRowsCol.width
                                        height: headerCellsRow.implicitHeight
                                        color: TeStyle.colTonal

                                        Row {
                                            id: headerCellsRow
                                            width: parent.width
                                            spacing: 0

                                            Repeater {
                                                model: tblWrap.headers
                                                delegate: Item {
                                                    id: headerCell
                                                    required property var modelData
                                                    required property int index

                                                    width: tblWrap.colWidths[headerCell.index] ?? 120
                                                    height: headerLabel.implicitHeight + tblWrap.cellPadY * 2

                                                    StyledText {
                                                        id: headerLabel
                                                        x: tblWrap.cellPadX
                                                        y: tblWrap.cellPadY
                                                        width: Math.max(16, parent.width - tblWrap.cellPadX * 2)
                                                        text: TeMarkdown.formatTableCellMarkdown(headerCell.modelData)
                                                        textFormat: Text.MarkdownText
                                                        font.family: TeStyle.fontMain
                                                        font.pixelSize: 14
                                                        font.weight: Font.DemiBold
                                                        color: TeStyle.colOnTonal
                                                        linkColor: TeStyle.colPrimary
                                                        horizontalAlignment: tblWrap.alignmentOf(headerCell.index)
                                                        wrapMode: Text.Wrap
                                                        onLinkActivated: link => root._activateLink(link)

                                                        PointingHandLinkHover {}
                                                    }
                                                }
                                            }
                                        }

                                        Rectangle {
                                            anchors.left: parent.left
                                            anchors.right: parent.right
                                            anchors.bottom: parent.bottom
                                            height: 1
                                            color: tblWrap.colHeaderDivider
                                        }
                                    }

                                    // Body rows
                                    Repeater {
                                        model: tblWrap.rows
                                        delegate: Rectangle {
                                            id: bodyRowRect
                                            required property var modelData
                                            required property int index

                                            width: tableRowsCol.width
                                            height: bodyCellsRow.implicitHeight
                                            color: bodyRowRect.index % 2 === 0 ? TeStyle.colControl : tblWrap.colRowAlt

                                            Row {
                                                id: bodyCellsRow
                                                width: parent.width
                                                spacing: 0

                                                Repeater {
                                                    model: bodyRowRect.modelData ?? []
                                                    delegate: Item {
                                                        id: bodyCell
                                                        required property var modelData
                                                        required property int index

                                                        width: tblWrap.colWidths[bodyCell.index] ?? 120
                                                        height: bodyLabel.implicitHeight + tblWrap.cellPadY * 2

                                                        StyledText {
                                                            id: bodyLabel
                                                            x: tblWrap.cellPadX
                                                            y: tblWrap.cellPadY
                                                            width: Math.max(16, parent.width - tblWrap.cellPadX * 2)
                                                            text: TeMarkdown.formatTableCellMarkdown(bodyCell.modelData)
                                                            textFormat: Text.MarkdownText
                                                            font.family: TeStyle.fontMain
                                                            font.pixelSize: 14
                                                            lineHeight: 1.4
                                                            color: TeStyle.colOnControl
                                                            linkColor: TeStyle.colPrimary
                                                            horizontalAlignment: tblWrap.alignmentOf(bodyCell.index)
                                                            wrapMode: Text.Wrap
                                                            onLinkActivated: link => root._activateLink(link)

                                                            PointingHandLinkHover {}
                                                        }
                                                    }
                                                }
                                            }

                                            Rectangle {
                                                visible: bodyRowRect.index < tblWrap.rows.length - 1
                                                anchors.left: parent.left
                                                anchors.right: parent.right
                                                anchors.bottom: parent.bottom
                                                height: 1
                                                color: tblWrap.colGridLine
                                            }
                                        }
                                    }
                                }

                                // Single set of full-height vertical column dividers across header and all rows
                                Repeater {
                                    model: tblWrap.colOffsets
                                    delegate: Rectangle {
                                        required property real modelData
                                        required property int index
                                        visible: index > 0
                                        x: modelData
                                        y: 0
                                        width: 1
                                        height: tableInner.height
                                        color: tblWrap.colGridLine
                                    }
                                }
                            }
                        }

                        // Crisp outer border over clipped table card
                        Rectangle {
                            anchors.fill: parent
                            radius: tableCard.radius
                            color: "transparent"
                            border.width: 1
                            border.color: ColorUtils.applyAlpha(TeStyle.colDashed, 0.55)
                        }
                    }
                }
            }

            // ── Image ───────────────────────────────────────────────────
            DelegateChoice {
                roleValue: "image"
                Item {
                    id: imgWrap
                    required property var modelData
                    width: listView.width
                    height: imgCol.implicitHeight

                    ColumnLayout {
                        id: imgCol
                        width: root.columnMaxWidth
                        x: Math.round((parent.width - width) / 2)
                        spacing: 6

                        Image {
                            Layout.fillWidth: true
                            Layout.maximumHeight: 420
                            fillMode: Image.PreserveAspectFit
                            asynchronous: true
                            cache: false
                            source: root._resolveImageSource(imgWrap.modelData.src)
                            sourceSize.width: Math.round(root.columnMaxWidth * (Screen.devicePixelRatio || 1))
                        }

                        StyledText {
                            visible: String(imgWrap.modelData.alt ?? "").length > 0
                            Layout.alignment: Qt.AlignHCenter
                            text: String(imgWrap.modelData.alt ?? "")
                            font.family: TeStyle.fontMain
                            font.pixelSize: TeStyle.sizeCaption
                            color: TeStyle.colSubtext
                        }
                    }
                }
            }

            // ── Divider ─────────────────────────────────────────────────
            DelegateChoice {
                roleValue: "divider"
                Item {
                    width: listView.width
                    height: 20

                    Rectangle {
                        width: root.columnMaxWidth
                        height: 2
                        x: Math.round((parent.width - width) / 2)
                        anchors.verticalCenter: parent.verticalCenter
                        radius: 1
                        color: TeStyle.colDashed
                    }
                }
            }
        }
    }
}
