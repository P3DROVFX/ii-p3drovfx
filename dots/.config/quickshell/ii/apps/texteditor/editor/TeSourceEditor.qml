pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Controls
import Quickshell
import Quickshell.Io
import qs.modules.common
import qs.modules.common.widgets
import qs.services
import qs.texteditor
import "../logic/TeFormat.js" as TeFormat
import "../logic/TeText.js" as TeText

/**
 * High-performance Markdown source editor (§5.5, §5.6, §5.7).
 *
 * - Never reads `textEdit.text` in `onTextChanged` (O(1) keystroke path).
 * - Never assigns `textEdit.text = ...` after initial load/rehydration; uses
 *   `remove()` + `insert()` so undo history is preserved in a single step.
 * - Virtualized line-number gutter renders ONLY lines currently inside the viewport.
 */
Item {
    id: root

    required property TeStore store
    required property TeDocument doc
    property bool activeEditor: false

    readonly property bool canUndo: editor.canUndo
    readonly property bool canRedo: editor.canRedo
    readonly property bool typingActive: idleTimer.running
    readonly property int currentLine0: Math.max(0, (doc ? doc.line : 1) - 1)

    signal scrollLineChanged(int line0)

    property bool _loadingText: false
    property bool _syncingScroll: false
    property var _visibleGutterLines: []

    function getText(): string {
        return editor.text;
    }

    function captureState(): var {
        return {
            text: editor.text,
            cursor: editor.cursorPosition,
            selectionStart: editor.selectionStart,
            selectionEnd: editor.selectionEnd,
            scrollY: flick.contentY
        };
    }

    function loadInitialText(newText: string, cursorPos: int, scrollPos: real): void {
        root._loadingText = true;
        editor.text = String(newText ?? "");
        const clamped = Math.max(0, Math.min(editor.length, Number(cursorPos) || 0));
        editor.cursorPosition = clamped;
        flick.contentY = Math.max(0, Number(scrollPos) || 0);
        root._loadingText = false;
        _rebuildVisibleGutter();
    }

    function focusEditor(): void {
        editor.forceActiveFocus();
    }

    function undo(): void {
        if (root.doc && root.doc.undoClearedNotice && !editor.canUndo) {
            root.doc.undoClearedNotice = false;
            root.store.showToast(Translation.tr("Undo history cleared"));
            return;
        }
        editor.undo();
    }

    function redo(): void {
        editor.redo();
    }

    function applyEdit(edit): void {
        if (!edit || (root.doc && root.doc.readOnly))
            return;
        const from = Math.max(0, Math.min(editor.length, Number(edit.from) || 0));
        const to = Math.max(from, Math.min(editor.length, Number(edit.to) || from));
        if (to > from)
            editor.remove(from, to);
        if (edit.insert && edit.insert.length > 0)
            editor.insert(from, edit.insert);
        const sStart = Math.max(0, Math.min(editor.length, Number(edit.selStart) || from));
        const sEnd = Math.max(0, Math.min(editor.length, Number(edit.selEnd) || sStart));
        editor.select(sStart, sEnd);
        editor.forceActiveFocus();
    }

    function applyFormatAction(actionId: string): void {
        if (!root.doc || root.doc.readOnly)
            return;
        const text = editor.text;
        const s = editor.selectionStart;
        const e = editor.selectionEnd;
        let edit = null;
        switch (actionId) {
        case "bold":          edit = TeFormat.toggleBold(text, s, e); break;
        case "italic":        edit = TeFormat.toggleItalic(text, s, e); break;
        case "strikethrough": edit = TeFormat.toggleStrike(text, s, e); break;
        case "code":          edit = TeFormat.toggleCode(text, s, e); break;
        case "link":          edit = TeFormat.insertLink(text, s, e); break;
        case "heading":       edit = TeFormat.cycleHeading(text, s, e); break;
        case "bullet":        edit = TeFormat.toggleBulletList(text, s, e); break;
        case "checklist":     edit = TeFormat.toggleChecklist(text, s, e); break;
        case "quote":         edit = TeFormat.toggleQuote(text, s, e); break;
        case "divider":       edit = TeFormat.insertDivider(text, s, e); break;
        case "table":         edit = TeFormat.insertTable(text, s, e); break;
        case "image":         edit = TeFormat.insertImage(text, s, e, "", ""); break;
        case "math":          edit = TeFormat.insertMath(text, s, e); break;
        default: break;
        }
        if (edit)
            applyEdit(edit);
    }

    function gotoLine(lineNumber: int): void {
        if (!root.doc)
            return;
        const offset = TeText.offsetForLine(root.doc.lineStarts, lineNumber);
        const clamped = Math.max(0, Math.min(editor.length, offset));
        editor.cursorPosition = clamped;
        _ensureCursorVisible(true);
        editor.forceActiveFocus();
    }

    function selectRange(startPos: int, endPos: int): void {
        const a = Math.max(0, Math.min(editor.length, startPos));
        const b = Math.max(a, Math.min(editor.length, endPos));
        editor.select(a, b);
        _ensureCursorVisible(true);
    }

    function scrollToLine0(line0: int): void {
        if (!root.doc || root._syncingScroll)
            return;
        root._syncingScroll = true;
        const offset = TeText.offsetForLine(root.doc.lineStarts, line0 + 1);
        const rect = editor.positionToRectangle(Math.min(editor.length, offset));
        const maxY = Math.max(0, flick.contentHeight - flick.height);
        flick.contentY = Math.max(0, Math.min(maxY, rect.y));
        syncReleaseTimer.restart();
    }

    function _ensureCursorVisible(center: bool): void {
        const r = editor.cursorRectangle;
        const top = r.y + editorWrap.y;
        const bottom = top + r.height;
        const maxY = Math.max(0, flick.contentHeight - flick.height);
        if (center || root.store.settings.typewriter) {
            flick.contentY = Math.max(0, Math.min(maxY, top - flick.height * 0.42));
            return;
        }
        if (top < flick.contentY + 24)
            flick.contentY = Math.max(0, top - 24);
        else if (bottom > flick.contentY + flick.height - 64)
            flick.contentY = Math.min(maxY, bottom - flick.height + 64);
    }

    function _rebuildVisibleGutter(): void {
        if (!root.visible || !root.store.settings.lineNumbers || !root.doc) {
            root._visibleGutterLines = [];
            return;
        }
        const starts = root.doc.lineStarts;
        if (!starts || starts.length === 0) {
            root._visibleGutterLines = [];
            return;
        }
        const viewTop = flick.contentY - editorWrap.y - 240;
        const viewBottom = flick.contentY - editorWrap.y + flick.height + 240;
        const total = starts.length;
        const maxOffset = editor.length;

        // Binary search for first visible line
        let lo = 0;
        let hi = total - 1;
        while (lo < hi) {
            const mid = (lo + hi) >> 1;
            const rect = editor.positionToRectangle(Math.min(maxOffset, starts[mid]));
            if (rect.y + rect.height < viewTop)
                lo = mid + 1;
            else
                hi = mid;
        }

        const out = [];
        for (let i = Math.max(0, lo - 2); i < total && out.length < 180; i++) {
            const rect = editor.positionToRectangle(Math.min(maxOffset, starts[i]));
            if (rect.y > viewBottom)
                break;
            out.push({
                num: i + 1,
                y: Math.round(rect.y),
                h: Math.round(rect.height),
                active: (i + 1) === root.doc.line
            });
        }
        root._visibleGutterLines = out;
    }

    function _tryPasteImage(): void {
        if (!root.doc || root.doc.readOnly)
            return;
        if (!root.doc.path) {
            root.store.showToast(Translation.tr("Save this file first to paste images"));
            root.store.openSheet("saveAs", { docId: root.doc.docId });
            return;
        }
        if (pasteImageProc.running)
            return;
        const docDir = TeText.dirName(root.doc.path);
        const relFolder = root.store.settings.pasteImagesTo || "./assets";
        pasteImageProc.command = [
            "python3", "-c",
            "import datetime, os, subprocess, sys\n" +
            "types = subprocess.run(['wl-paste', '--list-types'], capture_output=True, text=True)\n" +
            "if types.returncode != 0 or 'image/png' not in types.stdout:\n" +
            "  sys.exit(2)\n" +
            "doc_dir, rel = sys.argv[1], sys.argv[2]\n" +
            "target_dir = os.path.normpath(os.path.join(doc_dir, rel))\n" +
            "os.makedirs(target_dir, exist_ok=True)\n" +
            "fname = datetime.datetime.now().strftime('%Y-%m-%d-%H%M%S') + '.png'\n" +
            "full = os.path.join(target_dir, fname)\n" +
            "data = subprocess.run(['wl-paste', '--type', 'image/png'], capture_output=True)\n" +
            "if data.returncode != 0 or not data.stdout: sys.exit(1)\n" +
            "open(full, 'wb').write(data.stdout)\n" +
            "print(os.path.relpath(full, doc_dir))\n",
            docDir, relFolder
        ];
        pasteImageProc.running = true;
    }

    FontMetrics {
        id: editorMetrics
        font.family: TeStyle.editorFontFamily(root.store.settings.fontFamily)
        font.pixelSize: root.store.settings.fontSize
    }

    readonly property real gutterWidth: root.store.settings.lineNumbers ? 48 : 0
    readonly property real fullAvailWidth: Math.max(240, root.width - gutterWidth - 32)
    readonly property real textColumnWidth: {
        if (root.store.settings.columnWidth === "narrow")
            return Math.min(fullAvailWidth, 760);
        return fullAvailWidth;
    }

    Flickable {
        id: flick
        anchors.fill: parent
        clip: true
        contentWidth: width
        contentHeight: Math.max(height, editorWrap.height + 120)
        boundsBehavior: Flickable.StopAtBounds

        // Click anywhere in the margins to focus the editor
        MouseArea {
            anchors.fill: parent
            z: -1
            onPressed: mouse => {
                editor.forceActiveFocus();
                mouse.accepted = false;
            }
        }

        onContentYChanged: {
            root._rebuildVisibleGutter();
            if (!root._syncingScroll && root.activeEditor && root.doc) {
                const topPos = editor.positionAt(4, Math.max(0, flick.contentY - editorWrap.y));
                const lc = TeText.lineColForOffset(root.doc.lineStarts, topPos);
                root.scrollLineChanged(Math.max(0, lc.line - 1));
            }
        }

        TouchpadScrollHandler {
            flickable: flick
        }

        ScrollBar.vertical: ScrollBar {
            policy: ScrollBar.AsNeeded
        }

        // Full-width content container (or centered only when Narrow is explicitly chosen)
        Item {
            id: editorWrap
            y: 20
            x: root.store.settings.columnWidth === "narrow"
                ? Math.round(Math.max(16, (flick.width - width) / 2))
                : 12
            width: root.gutterWidth + root.textColumnWidth
            height: Math.max(flick.height - 60, editor.contentHeight + 60)

            // Current line highlight — single Rectangle positioned by cursorRectangle (§5.7)
            Rectangle {
                visible: root.store.settings.highlightCurrentLine && editor.activeFocus && !root.doc.readOnly
                x: root.gutterWidth - 8
                y: Math.round(editor.cursorRectangle.y - 2)
                width: root.textColumnWidth + 16
                height: Math.round(Math.max(editor.cursorRectangle.height + 4, root.store.settings.fontSize * root.store.settings.lineHeight))
                radius: TeStyle.radiusSmall
                color: TeStyle.colControl
                opacity: 0.65
            }

            // Virtualized logical line number gutter (§5.7)
            Item {
                id: gutterCol
                visible: root.store.settings.lineNumbers
                x: 0
                y: 0
                width: root.gutterWidth - 12
                height: editor.height

                Repeater {
                    model: root._visibleGutterLines
                    delegate: StyledText {
                        required property var modelData
                        x: 0
                        y: modelData.y
                        width: gutterCol.width
                        height: modelData.h
                        text: String(modelData.num)
                        horizontalAlignment: Text.AlignRight
                        verticalAlignment: Text.AlignVCenter
                        font.family: TeStyle.fontMono
                        font.pixelSize: Math.max(11, root.store.settings.fontSize - 4)
                        color: modelData.active ? TeStyle.colPrimary : Qt.alpha(TeStyle.colSubtext, 0.55)
                    }
                }
            }

            TextEdit {
                id: editor
                x: root.gutterWidth
                y: 0
                width: root.textColumnWidth
                height: Math.max(flick.height - 100, contentHeight + 40)

                textFormat: TextEdit.PlainText
                wrapMode: TextEdit.Wrap
                selectByMouse: true
                persistentSelection: true
                readOnly: Boolean(root.doc && (root.doc.readOnly || root.doc.state === "Loading"))
                cursorVisible: activeFocus && !readOnly

                cursorDelegate: Rectangle {
                    id: caret
                    width: 2
                    radius: 1
                    color: TeStyle.colPrimary
                    visible: editor.activeFocus && !editor.readOnly

                    SequentialAnimation on opacity {
                        running: caret.visible && !TeStyle.reducedMotion
                        loops: Animation.Infinite
                        NumberAnimation { from: 1.0; to: 1.0; duration: 500 }
                        NumberAnimation { from: 1.0; to: 0.0; duration: 100 }
                        NumberAnimation { from: 0.0; to: 0.0; duration: 400 }
                        NumberAnimation { from: 0.0; to: 1.0; duration: 100 }
                    }
                }

                font.family: TeStyle.editorFontFamily(root.store.settings.fontFamily)
                font.pixelSize: root.store.settings.fontSize
                color: TeStyle.colOnPane
                selectionColor: TeStyle.colPrimaryContainer
                selectedTextColor: TeStyle.colOnPrimaryContainer

                // Native C++ QSyntaxHighlighter for live Markdown styling in Write/Split
                Loader {
                    id: highlighterLoader
                    active: Boolean(root.doc && root.doc.isMarkdown && !root.doc.largeFile)
                    source: Qt.resolvedUrl("TeHighlighterBridge.qml")
                    onLoaded: {
                        if (item) {
                            item.targetDocument = editor.textDocument;
                            item.store = root.store;
                            item.activeHighlight = Qt.binding(() => Boolean(root.doc && root.doc.isMarkdown && !root.doc.largeFile));
                        }
                    }
                }

                // O(1) keystroke handler — NEVER reads `editor.text` here (§5.5)
                onTextChanged: {
                    if (root._loadingText || !root.doc)
                        return;
                    root.store.notifyTextChanged(root.doc.docId, editor.length);
                    idleTimer.restart();
                }

                onCursorPositionChanged: {
                    if (root._loadingText || !root.doc)
                        return;
                    root.store.notifyCursorMoved(root.doc.docId, editor.cursorPosition, editor.selectionStart, editor.selectionEnd);
                    root._ensureCursorVisible(false);
                    gutterTimer.restart();
                }

                Keys.onPressed: event => {
                    if (!root.doc || root.doc.readOnly)
                        return;

                    // Ctrl+V: check clipboard for image first (§5.7)
                    if (event.key === Qt.Key_V && (event.modifiers & Qt.ControlModifier) && !(event.modifiers & Qt.ShiftModifier)) {
                        root._tryPasteImage();
                        // Let normal text paste proceed if wl-paste reports no image; handled in pasteImageProc
                        return;
                    }

                    // Enter: continue lists when enabled
                    if ((event.key === Qt.Key_Return || event.key === Qt.Key_Enter)
                        && !(event.modifiers & Qt.ControlModifier)
                        && root.store.settings.continueLists) {
                        const edit = TeFormat.continueListOnEnter(editor.text, editor.cursorPosition);
                        if (edit) {
                            event.accepted = true;
                            root.applyEdit(edit);
                            return;
                        }
                    }

                    // Tab / Shift+Tab: indent/outdent list lines
                    if (event.key === Qt.Key_Tab || event.key === Qt.Key_Backtab) {
                        const outdent = event.key === Qt.Key_Backtab || Boolean(event.modifiers & Qt.ShiftModifier);
                        const edit = TeFormat.indentListLine(editor.text, editor.cursorPosition, outdent);
                        if (edit) {
                            event.accepted = true;
                            root.applyEdit(edit);
                            return;
                        }
                    }

                    // Auto-pair delimiters when enabled
                    if (root.store.settings.autoPair && event.text.length === 1 && !(event.modifiers & Qt.ControlModifier)) {
                        const edit = TeFormat.autoPairEdit(editor.text, editor.selectionStart, editor.selectionEnd, event.text);
                        if (edit) {
                            event.accepted = true;
                            root.applyEdit(edit);
                            return;
                        }
                    }
                }
            }
        }
    }

    // Idle 400 ms snapshot for word count, outline, lineStarts, dirty undo check (§5.5, §6.2.7)
    Timer {
        id: idleTimer
        interval: 400
        repeat: false
        onTriggered: {
            if (!root.doc || !root.doc.live)
                return;
            root.store.notifyIdleSnapshot(root.doc.docId, editor.text, editor.cursorPosition);
            root._rebuildVisibleGutter();
        }
    }

    Timer {
        id: gutterTimer
        interval: 40
        repeat: false
        onTriggered: root._rebuildVisibleGutter()
    }

    Timer {
        id: syncReleaseTimer
        interval: 120
        repeat: false
        onTriggered: root._syncingScroll = false
    }

    Process {
        id: pasteImageProc
        stdout: StdioCollector { id: pasteOut }
        onExited: code => {
            if (code === 0) {
                const relPath = String(pasteOut.text || "").trim();
                if (relPath.length > 0) {
                    const edit = TeFormat.insertImage(editor.text, editor.selectionStart, editor.selectionEnd, relPath, "");
                    if (edit)
                        root.applyEdit(edit);
                }
            }
        }
    }

    Component.onCompleted: {
        if (root.doc)
            loadInitialText(root.doc.textSnapshot, root.doc.cursor, root.doc.scrollY);
    }
}
