pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Layouts
import qs.modules.common.widgets
import qs.services
import qs.texteditor

/**
 * Right-side sheet slot that pushes the editor/preview panes (§8.7).
 * Uses an on-demand Loader so closed sheets occupy zero memory (§6.2.3).
 */
Item {
    id: root

    required property TeStore store
    property real hostWindowWidth: 1280

    readonly property bool isOpen: store.sheetKind.length > 0
    readonly property real targetWidth: {
        if (!isOpen)
            return 0;
        if (hostWindowWidth < 700)
            return Math.max(280, hostWindowWidth - TeStyle.windowPadding * 2);
        return Math.round(Math.max(300, Math.min(400, hostWindowWidth * 0.32)));
    }

    implicitWidth: targetWidth
    width: targetWidth
    visible: width > 1
    clip: true

    Behavior on width {
        enabled: !TeStyle.reducedMotion
        animation: TeStyle.motionDefault.numberAnimation.createObject(this)
    }

    Rectangle {
        id: sheetSurface
        anchors.fill: parent
        radius: TeStyle.radiusSheet
        color: TeStyle.colPopupSurface
        clip: true

        Loader {
            id: sheetLoader
            anchors.fill: parent
            active: root.isOpen
            asynchronous: true
            sourceComponent: {
                if (root.store.sheetKind === "saveAs")
                    return saveAsComp;
                if (root.store.sheetKind === "unsaved")
                    return unsavedComp;
                if (root.store.sheetKind === "resetSettings")
                    return resetSettingsComp;
                return null;
            }
        }
    }

    Component {
        id: saveAsComp
        TeSaveAsSheet {
            store: root.store
            payload: root.store.sheetPayload
        }
    }

    Component {
        id: unsavedComp
        TeUnsavedSheet {
            store: root.store
            payload: root.store.sheetPayload
        }
    }

    Component {
        id: resetSettingsComp
        Item {
            anchors.fill: parent
            ColumnLayout {
                anchors.fill: parent
                anchors.margins: 20
                spacing: 16

                StyledText {
                    text: Translation.tr("Reset settings?")
                    font.family: TeStyle.fontTitle
                    font.pixelSize: TeStyle.sizeSheetTitle
                    font.weight: Font.DemiBold
                    color: TeStyle.colOnSurface
                }

                StyledText {
                    Layout.fillWidth: true
                    text: Translation.tr("All editor, appearance, Markdown, and file preferences will return to their defaults. System integration is not affected.")
                    wrapMode: Text.WordWrap
                    font.family: TeStyle.fontMain
                    font.pixelSize: TeStyle.sizeBody
                    color: TeStyle.colSubtext
                }

                Item { Layout.fillHeight: true }

                RowLayout {
                    Layout.fillWidth: true
                    spacing: 10

                    TeButton {
                        Layout.fillWidth: true
                        implicitHeight: TeStyle.sheetButtonHeight
                        variant: "dashed"
                        label: Translation.tr("Cancel")
                        onClicked: root.store.closeSheet()
                    }

                    TeButton {
                        Layout.fillWidth: true
                        implicitHeight: TeStyle.sheetButtonHeight
                        variant: "filled"
                        label: Translation.tr("Reset")
                        onClicked: {
                            root.store.settings.resetToDefaults();
                            root.store.closeSheet();
                            root.store.showToast(Translation.tr("Settings reset to defaults"));
                        }
                    }
                }
            }
        }
    }
}
