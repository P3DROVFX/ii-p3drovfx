pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Layouts
import qs.services
import qs.modules.common
import qs.modules.common.widgets

/**
 * A page for choosing one thing out of many: header, search, and the list.
 *
 * `rows` is flat, `{ header }` starting each group and the rest being whatever `HyprPickRow`
 * shows: `title`, `detail`, `symbol`, `appIcon`, `trailing`, `current`. A wide window puts two
 * side by side. Children go between the header and the search box.
 */
Item {
    id: root
    anchors.fill: parent

    signal goBack
    /// The row that was clicked, as it was in `rows`.
    signal picked(var row)
    property bool showBackButton: false

    property string title: ""
    property string subtitle: ""
    property string appIcon: ""
    property string placeholderText: ""
    property var rows: []
    /// Said in place of the list when there is nothing in it.
    property string emptyText: Translation.tr("Nothing matches \"%1\".").arg(root.typed)
    readonly property string typed: searchField.text.trim()
    readonly property string query: root.typed.toLowerCase()
    default property alias content: extras.data

    readonly property int columns: root.width >= 720 ? 2 : 1

    function matches(text: string): bool {
        return root.query === "" || String(text ?? "").toLowerCase().indexOf(root.query) >= 0;
    }

    /// The rows as lines of the list view, so that it only builds the ones on screen.
    readonly property var lines: {
        const out = [];
        let line = null;
        for (const row of root.rows) {
            if (row.header !== undefined) {
                if (out.length > 0) out[out.length - 1].last = true;
                out.push({ "header": row.header });
                line = null;
                continue;
            }
            if (line === null || line.cells.length === root.columns) {
                line = { "cells": [], "first": out.length === 0 || out[out.length - 1].header !== undefined };
                out.push(line);
            }
            line.cells.push(row);
        }
        if (out.length > 0) out[out.length - 1].last = true;
        return out;
    }

    ColumnLayout {
        anchors.fill: parent
        spacing: 12

        HyprHeader {
            visible: root.showBackButton
            title: root.title
            subtitle: root.subtitle
            appIcon: root.appIcon
            onBack: root.goBack()
        }

        ColumnLayout {
            id: extras
            Layout.fillWidth: true
            visible: visibleChildren.length > 0
            spacing: 12
        }

        HyprSearchField {
            id: searchField
            placeholderText: root.placeholderText
        }

        StyledText {
            Layout.fillWidth: true
            Layout.margins: 12
            visible: root.rows.length === 0 && root.emptyText !== ""
            horizontalAlignment: Text.AlignHCenter
            text: root.emptyText
            font.pixelSize: Appearance.font.pixelSize.small
            color: Appearance.colors.colSubtext
            wrapMode: Text.WordWrap
        }

        StyledListView {
            id: list
            Layout.fillWidth: true
            Layout.fillHeight: true
            spacing: 2
            clip: true
            // Filtered per keystroke; replaying the entry animation on every letter reads as
            // a stutter, not an animation.
            animateAppearance: false
            model: root.lines

            delegate: Item {
                id: line

                required property var modelData
                readonly property real cellWidth: (list.width - (root.columns - 1) * 12) / root.columns

                width: list.width
                implicitHeight: line.modelData.header !== undefined ? 40 : 56

                StyledText {
                    anchors {
                        left: parent.left
                        leftMargin: 12
                        bottom: parent.bottom
                        bottomMargin: 8
                    }
                    visible: line.modelData.header !== undefined
                    text: line.modelData.header ?? ""
                    font.pixelSize: Appearance.font.pixelSize.normal
                    color: Appearance.colors.colPrimary
                }

                Repeater {
                    model: line.modelData.cells ?? []

                    delegate: HyprPickRow {
                        required property var modelData
                        required property int index

                        x: index * (line.cellWidth + 12)
                        width: line.cellWidth
                        height: 56
                        title: modelData.title ?? ""
                        detail: modelData.detail ?? ""
                        symbol: modelData.symbol ?? ""
                        appIcon: modelData.appIcon ?? ""
                        trailing: modelData.trailing ?? ""
                        current: modelData.current === true
                        topLeftRadius: line.modelData.first === true ? Appearance.rounding.large : Appearance.rounding.verysmall
                        topRightRadius: topLeftRadius
                        bottomLeftRadius: line.modelData.last === true ? Appearance.rounding.large : Appearance.rounding.verysmall
                        bottomRightRadius: bottomLeftRadius
                        onClicked: root.picked(modelData)
                    }
                }
            }
        }
    }
}
