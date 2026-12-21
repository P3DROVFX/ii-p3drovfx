pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Layouts
import qs.modules.common.widgets
import qs.services
import qs.texteditor
import "../logic/TeFind.js" as TeFind

/**
 * Find & Replace slab between TeToolbar and content area (§8.4 StateFind).
 */
Rectangle {
    id: root

    required property TeStore store
    readonly property TeDocument doc: store.activeDoc

    property string query: ""
    property string replacement: ""
    property bool caseSensitive: false
    property bool wholeWord: false
    property bool useRegex: false

    property var matches: []
    property bool truncated: false
    property string regexError: ""
    property int currentIndex: -1

    function focusFind(): void {
        findInput.forceActiveFocus();
        findInput.selectAll();
    }

    function _runSearch(selectCurrent: bool): void {
        if (!root.doc || root.query.length === 0) {
            root.matches = [];
            root.truncated = false;
            root.regexError = "";
            root.currentIndex = -1;
            return;
        }
        const text = root.store.getDocumentText(root.doc.docId);
        const res = TeFind.findMatches(text, root.query, {
            caseSensitive: root.caseSensitive,
            wholeWord: root.wholeWord,
            regex: root.useRegex
        });
        root.regexError = res.error;
        root.matches = res.matches;
        root.truncated = res.truncated;

        if (res.matches.length === 0) {
            root.currentIndex = -1;
            return;
        }

        if (root.currentIndex < 0 || root.currentIndex >= res.matches.length)
            root.currentIndex = 0;

        if (selectCurrent)
            _jumpTo(root.currentIndex);
    }

    function _jumpTo(idx: int): void {
        if (!root.doc || idx < 0 || idx >= root.matches.length)
            return;
        root.currentIndex = idx;
        const m = root.matches[idx];
        root.store.selectRangeRequested(root.doc.docId, m.start, m.end);
    }

    function findNext(): void {
        if (root.matches.length === 0) {
            _runSearch(true);
            return;
        }
        _jumpTo((root.currentIndex + 1) % root.matches.length);
    }

    function findPrev(): void {
        if (root.matches.length === 0) {
            _runSearch(true);
            return;
        }
        _jumpTo((root.currentIndex - 1 + root.matches.length) % root.matches.length);
    }

    function replaceOne(): void {
        if (!root.doc || root.doc.readOnly || root.matches.length === 0 || root.currentIndex < 0)
            return;
        const text = root.store.getDocumentText(root.doc.docId);
        const edit = TeFind.replaceMatchEdit(text, root.query, root.replacement, {
            caseSensitive: root.caseSensitive,
            wholeWord: root.wholeWord,
            regex: root.useRegex
        }, root.currentIndex);
        if (edit) {
            root.store.editRequested(root.doc.docId, edit);
            searchDebounce.restart();
        }
    }

    function replaceAll(): void {
        if (!root.doc || root.doc.readOnly || root.matches.length === 0)
            return;
        const text = root.store.getDocumentText(root.doc.docId);
        const edit = TeFind.replaceAllEdit(text, root.query, root.replacement, {
            caseSensitive: root.caseSensitive,
            wholeWord: root.wholeWord,
            regex: root.useRegex
        });
        if (edit) {
            root.store.editRequested(root.doc.docId, edit);
            root.store.showToast(Translation.tr("Replaced ") + edit.count + " " + Translation.tr(edit.count === 1 ? "match" : "matches"));
            searchDebounce.restart();
        }
    }

    readonly property string counterText: {
        if (root.regexError.length > 0)
            return Translation.tr("Invalid pattern");
        if (root.query.length === 0)
            return "";
        if (root.matches.length === 0)
            return Translation.tr("No matches");
        const total = root.truncated ? "10 000+" : String(root.matches.length);
        return (root.currentIndex + 1) + " " + Translation.tr("of") + " " + total;
    }

    Timer {
        id: searchDebounce
        interval: 120
        repeat: false
        onTriggered: root._runSearch(true)
    }

    onQueryChanged: searchDebounce.restart()
    onCaseSensitiveChanged: searchDebounce.restart()
    onWholeWordChanged: searchDebounce.restart()
    onUseRegexChanged: searchDebounce.restart()

    implicitHeight: barCol.implicitHeight + 20
    radius: TeStyle.radiusBanner
    color: TeStyle.colPane

    ColumnLayout {
        id: barCol
        anchors.left: parent.left
        anchors.right: parent.right
        anchors.verticalCenter: parent.verticalCenter
        anchors.leftMargin: 12
        anchors.rightMargin: 12
        spacing: 8

        // ── Row 1: Find field + Prev/Next + Option chips + Close ────────
        RowLayout {
            Layout.fillWidth: true
            spacing: 8

            Rectangle {
                Layout.fillWidth: true
                Layout.minimumWidth: 180
                implicitHeight: TeStyle.controlHeight
                radius: TeStyle.pill(height)
                color: TeStyle.colField

                RowLayout {
                    anchors.fill: parent
                    anchors.leftMargin: 14
                    anchors.rightMargin: 14
                    spacing: 8

                    MaterialSymbol {
                        width: 18
                        height: 18
                        iconSize: 18
                        text: "search"
                        color: TeStyle.colSubtext
                    }

                    TextInput {
                        id: findInput
                        Layout.fillWidth: true
                        text: root.query
                        onTextChanged: root.query = text
                        color: TeStyle.colOnSurface
                        selectionColor: TeStyle.colPrimaryContainer
                        selectedTextColor: TeStyle.colOnPrimaryContainer
                        font.family: TeStyle.fontMain
                        font.pixelSize: TeStyle.sizeButton
                        verticalAlignment: TextInput.AlignVCenter
                        clip: true

                        StyledText {
                            visible: findInput.text.length === 0
                            anchors.verticalCenter: parent.verticalCenter
                            text: Translation.tr("Find in file…")
                            font.family: TeStyle.fontMain
                            font.pixelSize: TeStyle.sizeButton
                            color: TeStyle.colSubtext
                        }

                        Keys.onReturnPressed: event => {
                            if (event.modifiers & Qt.ShiftModifier)
                                root.findPrev();
                            else
                                root.findNext();
                        }
                        Keys.onEscapePressed: root.store.closeFind()
                    }

                    StyledText {
                        visible: root.counterText.length > 0
                        text: root.counterText
                        font.family: TeStyle.fontMain
                        font.pixelSize: TeStyle.sizeCaptionBold
                        font.weight: Font.DemiBold
                        color: root.regexError.length > 0 ? TeStyle.colError : TeStyle.colSubtext
                    }
                }
            }

            TeButtonGroup {
                items: [
                    { icon: "keyboard_arrow_up", tooltip: Translation.tr("Previous match (Shift+F3)"), enabled: root.matches.length > 0, action: () => root.findPrev() },
                    { icon: "keyboard_arrow_down", tooltip: Translation.tr("Next match (F3)"), enabled: root.matches.length > 0, action: () => root.findNext() }
                ]
            }

            // Option chips: Aa, whole word, .*
            TeButton {
                label: "Aa"
                variant: root.caseSensitive ? "tonal" : "control"
                implicitWidth: 44
                implicitHeight: TeStyle.controlHeight
                sidePadding: 0
                buttonRadius: TeStyle.radiusNormal
                onClicked: root.caseSensitive = !root.caseSensitive
            }

            TeIconButton {
                symbol: "match_word"
                iconSize: 20
                variant: root.wholeWord ? "tonal" : "control"
                implicitWidth: 44
                implicitHeight: TeStyle.controlHeight
                buttonRadius: TeStyle.radiusNormal
                tooltip: Translation.tr("Match whole word")
                onClicked: root.wholeWord = !root.wholeWord
            }

            TeButton {
                label: ".*"
                variant: root.useRegex ? "tonal" : "control"
                implicitWidth: 44
                implicitHeight: TeStyle.controlHeight
                sidePadding: 0
                buttonRadius: TeStyle.radiusNormal
                onClicked: root.useRegex = !root.useRegex
            }

            TeIconButton {
                symbol: root.store.findReplaceOpen ? "expand_less" : "find_replace"
                iconSize: 20
                variant: root.store.findReplaceOpen ? "tonal" : "ghost"
                tooltip: Translation.tr("Toggle replace (Ctrl+H)")
                onClicked: root.store.findReplaceOpen = !root.store.findReplaceOpen
            }

            TeIconButton {
                symbol: "close"
                iconSize: 20
                variant: "ghost"
                tooltip: Translation.tr("Close find (Esc)")
                onClicked: root.store.closeFind()
            }
        }

        // ── Row 2: Replace field + Replace / Replace all ────────────────
        RowLayout {
            visible: root.store.findReplaceOpen
            Layout.fillWidth: true
            spacing: 8

            Rectangle {
                Layout.fillWidth: true
                Layout.minimumWidth: 180
                implicitHeight: TeStyle.controlHeight
                radius: TeStyle.pill(height)
                color: TeStyle.colField

                RowLayout {
                    anchors.fill: parent
                    anchors.leftMargin: 14
                    anchors.rightMargin: 14
                    spacing: 8

                    MaterialSymbol {
                        width: 18
                        height: 18
                        iconSize: 18
                        text: "find_replace"
                        color: TeStyle.colSubtext
                    }

                    TextInput {
                        id: replaceInput
                        Layout.fillWidth: true
                        text: root.replacement
                        onTextChanged: root.replacement = text
                        color: TeStyle.colOnSurface
                        selectionColor: TeStyle.colPrimaryContainer
                        selectedTextColor: TeStyle.colOnPrimaryContainer
                        font.family: TeStyle.fontMain
                        font.pixelSize: TeStyle.sizeButton
                        verticalAlignment: TextInput.AlignVCenter
                        clip: true

                        StyledText {
                            visible: replaceInput.text.length === 0
                            anchors.verticalCenter: parent.verticalCenter
                            text: Translation.tr("Replace with…")
                            font.family: TeStyle.fontMain
                            font.pixelSize: TeStyle.sizeButton
                            color: TeStyle.colSubtext
                        }

                        Keys.onReturnPressed: root.replaceOne()
                        Keys.onEscapePressed: root.store.closeFind()
                    }
                }
            }

            TeButton {
                label: Translation.tr("Replace")
                variant: "tonal"
                enabled: root.matches.length > 0 && Boolean(root.doc && !root.doc.readOnly)
                onClicked: root.replaceOne()
            }

            TeButton {
                label: Translation.tr("Replace all")
                variant: "tonal"
                enabled: root.matches.length > 0 && Boolean(root.doc && !root.doc.readOnly)
                onClicked: root.replaceAll()
            }
        }
    }

    Component.onCompleted: focusFind()
}
