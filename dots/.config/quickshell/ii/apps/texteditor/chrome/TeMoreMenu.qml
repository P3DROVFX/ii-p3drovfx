pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Layouts
import qs.modules.common.widgets
import qs.services
import qs.texteditor

/**
 * In-window dropdown menu for More formatting and Save split-button (§6.2.11, §8.2).
 * Loaded on demand via Loader so it consumes zero memory when closed.
 */
Item {
    id: root

    required property TeStore store
    property string menuKind: "more"   // "more" | "save"
    property var tierInfo: null

    signal dismissed()

    anchors.fill: parent

    // Click-outside dismiss catcher (no scrim)
    MouseArea {
        anchors.fill: parent
        onClicked: root.dismissed()
    }

    readonly property var formatMeta: ({
        heading:       { icon: "title", label: Translation.tr("Heading"), shortcut: "Ctrl+Shift+H" },
        bold:          { icon: "format_bold", label: Translation.tr("Bold"), shortcut: "Ctrl+B" },
        italic:        { icon: "format_italic", label: Translation.tr("Italic"), shortcut: "Ctrl+I" },
        link:          { icon: "link", label: Translation.tr("Link"), shortcut: "Ctrl+K" },
        code:          { icon: "code", label: Translation.tr("Code"), shortcut: "Ctrl+E" },
        bullet:        { icon: "format_list_bulleted", label: Translation.tr("Bullet list"), shortcut: "" },
        checklist:     { icon: "checklist", label: Translation.tr("Checklist"), shortcut: "Ctrl+Enter" },
        strikethrough: { icon: "strikethrough_s", label: Translation.tr("Strikethrough"), shortcut: "" },
        quote:         { icon: "format_quote", label: Translation.tr("Quote"), shortcut: "" },
        table:         { icon: "table", label: Translation.tr("Table"), shortcut: "" },
        image:         { icon: "image", label: Translation.tr("Image"), shortcut: "" },
        divider:       { icon: "horizontal_rule", label: Translation.tr("Divider"), shortcut: "" },
        math:          { icon: "functions", label: Translation.tr("Math block"), shortcut: "" }
    })

    readonly property var menuEntries: {
        const doc = root.store.activeDoc;
        if (root.menuKind === "save") {
            return [
                {
                    icon: "save_as",
                    label: Translation.tr("Save as…"),
                    shortcut: "Ctrl+Shift+S",
                    enabled: Boolean(doc && !doc.isEmptyTab),
                    action: () => { if (doc) root.store.openSheet("saveAs", { docId: doc.docId, format: "markdown" }); }
                },
                {
                    icon: "html",
                    label: Translation.tr("Export HTML"),
                    shortcut: "",
                    enabled: Boolean(doc && !doc.isEmptyTab),
                    action: () => { if (doc) root.store.openSheet("saveAs", { docId: doc.docId, format: "html" }); }
                },
                {
                    icon: "picture_as_pdf",
                    label: Translation.tr("Export PDF"),
                    shortcut: root.store.pandocAvailable ? "" : Translation.tr("Install pandoc"),
                    enabled: Boolean(doc && !doc.isEmptyTab && root.store.pandocAvailable),
                    action: () => { if (doc) root.store.openSheet("saveAs", { docId: doc.docId, format: "pdf" }); }
                },
                {
                    icon: "history",
                    label: Translation.tr("Revert to saved"),
                    shortcut: "",
                    enabled: Boolean(doc && doc.path.length > 0 && doc.dirty),
                    action: () => { if (doc) root.store.revertToSaved(doc.docId); }
                },
                {
                    icon: "folder_open",
                    label: Translation.tr("Show in Files"),
                    shortcut: "",
                    enabled: Boolean(doc && doc.path.length > 0),
                    action: () => { if (doc) root.store.showInFiles(doc.docId); }
                }
            ];
        }

        const out = [];
        const ids = (root.tierInfo && root.tierInfo.moreIds) ? root.tierInfo.moreIds : ["strikethrough", "quote", "table", "image", "divider", "math"];
        const canFmt = Boolean(doc && !doc.isEmptyTab && !doc.readOnly && doc.mode !== "read");
        for (let i = 0; i < ids.length; i++) {
            const id = ids[i];
            const meta = root.formatMeta[id];
            if (!meta)
                continue;
            out.push({
                icon: meta.icon,
                label: meta.label,
                shortcut: meta.shortcut,
                enabled: canFmt,
                action: (actionId => () => { if (doc) root.store.formatActionRequested(doc.docId, actionId); })(id)
            });
        }
        if (root.tierInfo && root.tierInfo.showSettingsInMore) {
            out.push({
                icon: "settings",
                label: Translation.tr("Settings"),
                shortcut: "Ctrl+,",
                enabled: true,
                action: () => root.store.openSettingsTab()
            });
        }
        return out;
    }

    Rectangle {
        id: card
        anchors.top: parent.top
        anchors.topMargin: TeStyle.windowPadding + TeStyle.tabBarHeight + TeStyle.toolbarHeight + 6
        anchors.right: parent.right
        anchors.rightMargin: root.menuKind === "save" ? 24 : 280
        width: 268
        height: Math.min(parent.height - 160, menuCol.implicitHeight + 16)
        radius: TeStyle.radiusLarge
        color: TeStyle.colPopupSurface
        clip: true

        Flickable {
            anchors.fill: parent
            anchors.margins: 8
            contentHeight: menuCol.implicitHeight
            clip: true

            ColumnLayout {
                id: menuCol
                width: parent.width
                spacing: 4

                Repeater {
                    model: root.menuEntries

                    delegate: RippleButton {
                        id: rowBtn
                        required property var modelData
                        required property int index

                        readonly property bool isFirst: index === 0
                        readonly property bool isLast: index === root.menuEntries.length - 1

                        Layout.fillWidth: true
                        implicitHeight: 42
                        padding: 0
                        enabled: Boolean(modelData.enabled)
                        opacity: enabled ? 1.0 : 0.42
                        colBackground: TeStyle.colPopupControl
                        colBackgroundHover: TeStyle.colPopupControlHover

                        topLeftRadius: isFirst ? TeStyle.radiusNormal : TeStyle.radiusVerySmall
                        topRightRadius: isFirst ? TeStyle.radiusNormal : TeStyle.radiusVerySmall
                        bottomLeftRadius: isLast ? TeStyle.radiusNormal : TeStyle.radiusVerySmall
                        bottomRightRadius: isLast ? TeStyle.radiusNormal : TeStyle.radiusVerySmall

                        onClicked: {
                            root.dismissed();
                            if (typeof modelData.action === "function")
                                modelData.action();
                        }

                        contentItem: Item {
                            RowLayout {
                                anchors.fill: parent
                                anchors.leftMargin: 12
                                anchors.rightMargin: 12
                                spacing: 10

                                MaterialSymbol {
                                    width: 18
                                    height: 18
                                    iconSize: 18
                                    text: String(rowBtn.modelData.icon ?? "")
                                    horizontalAlignment: Text.AlignHCenter
                                    verticalAlignment: Text.AlignVCenter
                                    color: TeStyle.colOnControl
                                }

                                StyledText {
                                    Layout.fillWidth: true
                                    text: String(rowBtn.modelData.label ?? "")
                                    font.family: TeStyle.fontMain
                                    font.pixelSize: TeStyle.sizeButton
                                    font.weight: Font.Medium
                                    color: TeStyle.colOnControl
                                    elide: Text.ElideRight
                                }

                                StyledText {
                                    visible: String(rowBtn.modelData.shortcut ?? "").length > 0
                                    text: String(rowBtn.modelData.shortcut ?? "")
                                    font.family: TeStyle.fontMono
                                    font.pixelSize: TeStyle.sizeCaptionBold
                                    color: TeStyle.colSubtext
                                }
                            }
                        }
                    }
                }
            }
        }
    }
}
