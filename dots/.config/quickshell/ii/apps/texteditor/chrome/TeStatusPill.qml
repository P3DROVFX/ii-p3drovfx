pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Layouts
import qs.modules.common.widgets
import qs.services
import qs.texteditor

/**
 * Floating status pill centered at the bottom of the editor/preview pane (§8.6).
 */
Rectangle {
    id: root

    required property TeStore store
    property bool typingActive: false

    readonly property TeDocument doc: store.activeDoc
    readonly property string visibilityMode: store.settings.statusBar
    readonly property bool shouldShow: {
        if (!doc || doc.isEmptyTab || store.focusMode)
            return false;
        if (visibilityMode === "hidden")
            return false;
        if (visibilityMode === "idle" && typingActive)
            return false;
        return true;
    }

    visible: opacity > 0.01
    opacity: shouldShow ? 1.0 : 0.0

    Behavior on opacity {
        enabled: !TeStyle.reducedMotion
        NumberAnimation { duration: 180; easing.type: Easing.OutCubic }
    }

    implicitHeight: 38
    implicitWidth: pillRow.implicitWidth + 16
    radius: TeStyle.pill(height)
    color: TeStyle.colPopupSurface

    RowLayout {
        id: pillRow
        anchors.centerIn: parent
        spacing: 10

        // Ln X, Col Y pill button (opens Go to in `:` mode)
        TeButton {
            label: root.doc ? (Translation.tr("Ln ") + root.doc.line + ", " + Translation.tr("Col ") + root.doc.column) : ""
            variant: "tonal"
            implicitHeight: 28
            sidePadding: 12
            labelSize: TeStyle.sizeCaptionBold
            onClicked: root.store.openGoTo(":")
        }

        StyledText {
            text: root.doc ? (root.doc.wordCount + " " + Translation.tr(root.doc.wordCount === 1 ? "word" : "words")) : ""
            font.family: TeStyle.fontMain
            font.pixelSize: TeStyle.sizeCaption
            color: TeStyle.colOnSurface
        }

        Rectangle {
            Layout.alignment: Qt.AlignVCenter
            width: 1
            height: 11
            radius: 0.5
            color: TeStyle.colSubtext
            opacity: 0.35
        }

        StyledText {
            text: root.doc ? root.doc.formatLabel : ""
            font.family: TeStyle.fontMain
            font.pixelSize: TeStyle.sizeCaption
            color: TeStyle.colSubtext
        }

        StyledText {
            visible: Boolean(root.doc && root.doc.largeFile)
            text: Translation.tr("Large file")
            font.family: TeStyle.fontMain
            font.pixelSize: TeStyle.sizeCaption
            font.weight: Font.DemiBold
            color: TeStyle.colTertiary
        }

        Rectangle {
            Layout.alignment: Qt.AlignVCenter
            width: 1
            height: 11
            radius: 0.5
            color: TeStyle.colSubtext
            opacity: 0.35
        }

        // UTF-8, LF / CRLF toggle button
        TeButton {
            label: root.doc ? root.doc.encodingLabel : "UTF-8, LF"
            variant: "ghost"
            implicitHeight: 28
            sidePadding: 8
            labelSize: TeStyle.sizeCaptionBold
            colContent: TeStyle.colSubtext
            onClicked: {
                if (root.doc)
                    root.store.toggleEol(root.doc.docId);
            }
        }
    }
}
