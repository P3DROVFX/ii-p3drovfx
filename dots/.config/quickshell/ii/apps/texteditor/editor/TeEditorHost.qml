pragma ComponentBehavior: Bound

import QtQuick
import qs.texteditor

/**
 * Manages at most 3 live TeSourceEditor instances (LRU, §5.3).
 * Only the active tab's editor is `visible: true`.
 */
Item {
    id: root

    required property TeStore store

    readonly property var activeEditor: _findEditor(store.activeDocId)
    readonly property bool canUndo: Boolean(activeEditor && activeEditor.canUndo)
    readonly property bool canRedo: Boolean(activeEditor && activeEditor.canRedo)
    readonly property bool typingActive: Boolean(activeEditor && activeEditor.typingActive)

    signal activeScrollLineChanged(int line0)

    function _findEditor(docId: int): var {
        for (let i = 0; i < editorRepeater.count; i++) {
            const ed = editorRepeater.itemAt(i);
            if (ed && ed.doc && ed.doc.docId === docId)
                return ed;
        }
        return null;
    }

    function captureEditorState(docId: int): var {
        const ed = _findEditor(docId);
        return ed ? ed.captureState() : null;
    }

    function getEditorText(docId: int): var {
        const ed = _findEditor(docId);
        return ed ? ed.getText() : null;
    }

    function undo(): void {
        if (activeEditor)
            activeEditor.undo();
    }

    function redo(): void {
        if (activeEditor)
            activeEditor.redo();
    }

    function scrollActiveToLine0(line0: int): void {
        if (activeEditor)
            activeEditor.scrollToLine0(line0);
    }

    Connections {
        target: root.store

        function onEditRequested(docId: int, editDescriptor): void {
            const ed = root._findEditor(docId);
            if (ed)
                ed.applyEdit(editDescriptor);
        }

        function onFormatActionRequested(docId: int, actionId: string): void {
            const ed = root._findEditor(docId);
            if (ed)
                ed.applyFormatAction(actionId);
        }

        function onGotoLineRequested(docId: int, lineNumber: int): void {
            const ed = root._findEditor(docId);
            if (ed)
                ed.gotoLine(lineNumber);
        }

        function onSelectRangeRequested(docId: int, startPos: int, endPos: int): void {
            const ed = root._findEditor(docId);
            if (ed)
                ed.selectRange(startPos, endPos);
        }

        function onFocusEditorRequested(docId: int): void {
            const ed = root._findEditor(docId);
            if (ed)
                ed.focusEditor();
        }

        function onDocumentReloaded(docId: int, newText: string, clampedCursor: int): void {
            const ed = root._findEditor(docId);
            if (ed)
                ed.loadInitialText(newText, clampedCursor, ed.captureState().scrollY);
        }
    }

    Repeater {
        id: editorRepeater
        model: root.store.liveEditors

        delegate: TeSourceEditor {
            required property int editorId
            anchors.fill: parent
            store: root.store
            doc: root.store.findDocById(editorId)
            activeEditor: Boolean(doc && doc.docId === root.store.activeDocId && !root.store.settingsTabActive)
            visible: activeEditor
            onScrollLineChanged: line0 => {
                if (activeEditor)
                    root.activeScrollLineChanged(line0);
            }
        }
    }

    Component.onCompleted: {
        root.store.editorHost = root;
    }
}
