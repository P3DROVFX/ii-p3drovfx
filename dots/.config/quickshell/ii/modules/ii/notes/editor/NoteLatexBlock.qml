pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Layouts
import Quickshell

import qs.services
import qs.modules.common
import qs.modules.common.widgets
import qs.modules.ii.notes

/**
 * A display math block (`$$ ... $$`, stored as `embed` with `kind: "latex"`).
 *
 * Out of focus it renders as a crisp MicroTeX SVG centered on the page. Clicking it
 * opens the LaTeX source editor with a live debounced preview underneath; Escape or
 * Ctrl+Enter leaves edit mode, and Backspace on an empty block returns to a paragraph.
 */
Item {
    id: root

    property var editor: null
    property var block: null
    property int blockIndex: 0

    readonly property bool isLatex: !root.block || (root.block.kind ?? "latex") === "latex"
    readonly property bool editing: latexText.activeFocus || latexText.text.trim().length === 0 || !root.isLatex
    readonly property string foregroundColor: String(Appearance.colors.colOnLayer0)
    readonly property int mathFontSize: Math.round(Appearance.font.pixelSize.normal * 1.25)

    property string renderedHash: ""
    property string renderedPath: ""
    property string renderError: ""

    implicitHeight: Math.ceil((panel.height + 16) / NotesMetrics.paperLineHeight) * NotesMetrics.paperLineHeight

    function placeCaret(x, y): void {
        latexText.forceActiveFocus();
        latexText.cursorPosition = latexText.length;
    }

    function requestMathRender(): void {
        if (!root.isLatex) {
            root.renderedHash = "";
            root.renderedPath = "";
            root.renderError = "";
            return;
        }
        const expr = latexText.text.trim();
        if (expr.length === 0) {
            root.renderedHash = "";
            root.renderedPath = "";
            root.renderError = "";
            return;
        }
        const res = LatexRenderer.requestRender(expr, {
            textSize: root.mathFontSize,
            foreground: root.foregroundColor,
            padding: 6
        });
        root.renderedHash = res[0];
        if (res[0] && LatexRenderer.renderedImagePaths[res[0]]) {
            root.renderedPath = `file://${LatexRenderer.renderedImagePaths[res[0]]}`;
            root.renderError = "";
        } else if (res[0] && LatexRenderer.failedHashes[res[0]]) {
            root.renderedPath = "";
            root.renderError = LatexRenderer.failedHashes[res[0]];
        }
    }

    Connections {
        target: LatexRenderer
        function onRenderFinished(hash, imagePath) {
            if (hash === root.renderedHash) {
                root.renderedPath = `file://${imagePath}`;
                root.renderError = "";
            }
        }
        function onRenderFailed(hash, error) {
            if (hash === root.renderedHash) {
                root.renderedPath = "";
                root.renderError = error;
            }
        }
    }

    onForegroundColorChanged: renderDebounce.restart()
    onMathFontSizeChanged: renderDebounce.restart()
    Component.onCompleted: root.requestMathRender()

    Connections {
        target: root.editor
        function onFocusRequestChanged() {
            if (root.editor && root.block && root.editor.focusRequest === root.block.id) {
                root.editor.focusRequest = "";
                root.placeCaret(0, 0);
            }
        }
    }

    HoverHandler {
        id: panelHover
    }

    Rectangle {
        id: panel
        x: NotesMetrics.readingPadding
        y: Math.round((root.implicitHeight - height) / 2)
        width: Math.max(160, Math.min(NotesMetrics.readingWidth,
            root.width - NotesMetrics.readingPadding * 2))
        height: content.implicitHeight + 20
        radius: Appearance.rounding.normal
        color: root.editing
            ? Appearance.m3colors.m3surfaceContainerLowest
            : (panelHover.hovered ? Appearance.m3colors.m3surfaceContainerLow : "transparent")
        clip: true

        Behavior on color {
            ColorAnimation { duration: 120 }
        }

        ColumnLayout {
            id: content
            anchors.left: parent.left
            anchors.right: parent.right
            anchors.top: parent.top
            anchors.margins: 10
            spacing: 8

            // ── Header (shown while editing or hovered) ─────────────────────
            RowLayout {
                Layout.fillWidth: true
                spacing: 6
                visible: root.editing || panelHover.hovered

                MaterialSymbol {
                    text: "functions"
                    iconSize: 16
                    color: Appearance.colors.colPrimary
                }

                StyledText {
                    text: root.isLatex ? Translation.tr("LaTeX") : String(root.block?.kind ?? "Embed")
                    font.pixelSize: Appearance.font.pixelSize.smaller
                    font.weight: Font.Medium
                    color: Appearance.colors.colSubtext
                }

                Item {
                    Layout.fillWidth: true
                }

                NotesIconButton {
                    visible: !root.editing
                    symbol: "edit"
                    size: 30
                    iconSize: 16
                    tooltipText: Translation.tr("Edit equation")
                    onTriggered: root.placeCaret(0, 0)
                }

                NotesIconButton {
                    visible: root.editing && latexText.text.trim().length > 0
                    symbol: "check"
                    size: 30
                    iconSize: 16
                    tooltipText: Translation.tr("Done editing (Esc)")
                    onTriggered: {
                        root.commit();
                        latexText.focus = false;
                    }
                }

                NotesIconButton {
                    symbol: "content_copy"
                    size: 30
                    iconSize: 16
                    tooltipText: Translation.tr("Copy LaTeX")
                    onTriggered: Quickshell.execDetached(["wl-copy", "--", latexText.text])
                }

                NotesIconButton {
                    symbol: "delete"
                    size: 30
                    iconSize: 16
                    tooltipText: Translation.tr("Remove this block")
                    onTriggered: root.editor.removeBlock(root.block.id)
                }
            }

            // ── Rendered SVG preview (centered, fits gently or scrolls horizontally) ────
            Flickable {
                id: mathScroll
                visible: root.isLatex && root.renderedPath.length > 0
                readonly property real fitScale: (mathImage.implicitWidth > 0 && width > 16 && mathImage.implicitWidth > width - 16)
                    ? Math.max(0.72, (width - 16) / mathImage.implicitWidth)
                    : 1.0
                readonly property real displayWidth: Math.round(mathImage.implicitWidth * fitScale)
                readonly property real displayHeight: Math.round(mathImage.implicitHeight * fitScale)
                Layout.fillWidth: true
                Layout.preferredHeight: Math.max(32, displayHeight + 12)
                contentWidth: Math.max(width, displayWidth + 16)
                contentHeight: Math.max(32, displayHeight + 12)
                clip: true
                interactive: contentWidth > width
                flickableDirection: Flickable.HorizontalFlick
                boundsBehavior: Flickable.StopAtBounds

                TouchpadScrollHandler {
                    flickable: mathScroll
                    orientation: Qt.Horizontal
                }

                Image {
                    id: mathImage
                    x: Math.round((mathScroll.contentWidth - width) / 2)
                    y: Math.round((mathScroll.contentHeight - height) / 2)
                    width: mathScroll.displayWidth
                    height: mathScroll.displayHeight
                    source: root.renderedPath
                    asynchronous: true
                    cache: true
                    smooth: true
                    mipmap: true
                    fillMode: Image.PreserveAspectFit
                }

                TapHandler {
                    acceptedButtons: Qt.LeftButton
                    onTapped: if (!root.editing) root.placeCaret(0, 0)
                }
            }

            // ── Error hint (when MicroTeX rejects the expression) ───────────
            StyledText {
                visible: root.isLatex && root.renderError.length > 0 && latexText.text.trim().length > 0
                Layout.fillWidth: true
                text: Translation.tr("LaTeX error: ") + root.renderError
                wrapMode: Text.Wrap
                font.pixelSize: Appearance.font.pixelSize.smallest
                color: Appearance.m3colors.m3error
            }

            // ── Source editor (shown while editing or empty) ────────────────
            Flickable {
                id: editorScroll
                visible: root.editing
                Layout.fillWidth: true
                Layout.preferredHeight: Math.max(28, latexText.implicitHeight)
                contentWidth: Math.max(width, latexText.implicitWidth)
                contentHeight: Math.max(28, latexText.implicitHeight)
                clip: true
                interactive: contentWidth > width
                flickableDirection: Flickable.HorizontalFlick
                boundsBehavior: Flickable.StopAtBounds

                TouchpadScrollHandler {
                    flickable: editorScroll
                    orientation: Qt.Horizontal
                }

                TextEdit {
                    id: latexText
                    width: Math.max(editorScroll.width, implicitWidth)
                    text: root.block ? root.block.text : ""
                    wrapMode: TextEdit.NoWrap
                    selectByMouse: true
                    textFormat: TextEdit.PlainText
                    renderType: Text.NativeRendering
                    color: Appearance.colors.colOnLayer0
                    font {
                        family: Appearance.font.family.monospace
                        pixelSize: Appearance.font.pixelSize.small
                    }
                    selectedTextColor: Appearance.m3colors.m3onSecondaryContainer
                    selectionColor: Appearance.colors.colSecondaryContainer

                    StyledText {
                        visible: latexText.text.length === 0
                        text: Translation.tr("Write LaTeX, e.g. \\int_0^\\infty e^{-x^2}\\,dx = \\frac{\\sqrt{\\pi}}{2}")
                        font: latexText.font
                        color: Appearance.colors.colOnLayer1Inactive
                    }

                    onCursorRectangleChanged: {
                        const caret = latexText.cursorRectangle;
                        if (caret.x < editorScroll.contentX)
                            editorScroll.contentX = Math.max(0, caret.x - 12);
                        else if (caret.x + 24 > editorScroll.contentX + editorScroll.width)
                            editorScroll.contentX = caret.x + 24 - editorScroll.width;
                    }

                    onActiveFocusChanged: {
                        if (activeFocus) {
                            root.editor.activeBlockId = root.block.id;
                            root.editor.activeTextEdit = latexText;
                            root.editor.rememberSelection(latexText, root.block.id);
                        } else {
                            if (root.editor && root.editor.activeTextEdit === latexText)
                                root.editor.activeTextEdit = null;
                            root.commit();
                        }
                    }

                    onTextChanged: {
                        saveDebounce.restart();
                        renderDebounce.restart();
                    }

                    onSelectionStartChanged: {
                        if (root.editor && root.block)
                            root.editor.rememberSelection(latexText, root.block.id);
                    }
                    onSelectionEndChanged: {
                        if (root.editor && root.block)
                            root.editor.rememberSelection(latexText, root.block.id);
                    }

                    Keys.onPressed: event => {
                        if (event.key === Qt.Key_Escape || ((event.modifiers & Qt.ControlModifier) && (event.key === Qt.Key_Return || event.key === Qt.Key_Enter))) {
                            root.commit();
                            latexText.focus = false;
                            event.accepted = true;
                            return;
                        }
                        if (event.key === Qt.Key_Backspace && latexText.length === 0) {
                            root.editor.setType(root.block.id, "text", {});
                            event.accepted = true;
                        }
                    }
                }
            }
        }
    }

    function commit(): void {
        if (!root.block || !root.editor || latexText.text === root.block.text)
            return;
        root.editor.commitText(root.block.id, latexText.text);
    }

    Timer {
        id: saveDebounce
        interval: 400
        onTriggered: root.commit()
    }

    Timer {
        id: renderDebounce
        interval: 220
        onTriggered: root.requestMathRender()
    }
}
