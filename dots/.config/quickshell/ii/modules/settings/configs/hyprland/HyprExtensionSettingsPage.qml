import QtQuick
import QtQuick.Layouts
import qs.services
import qs.modules.common
import qs.modules.common.widgets

/** Hosts an extension's own settings page and hands it its `extension` object. */
Item {
    id: root

    readonly property string extensionId: ExtensionManager.openId
    property bool showBackButton: false
    signal goBack()

    readonly property var handle: ExtensionManager.handles[root.extensionId] ?? null
    readonly property bool handleReady: root.handle?.ready ?? false
    readonly property bool failed: loader.status === Loader.Error || (root.handle?.error ?? "").length > 0

    anchors.fill: parent

    function sync(): void {
        if (!root.handleReady) {
            loader.source = "";
            return;
        }
        loader.setSource(root.handle.fileUrl(root.handle.manifest.settings), { extension: root.handle });
    }
    onHandleChanged: root.sync()
    onHandleReadyChanged: root.sync()

    Loader {
        id: loader
        anchors.fill: parent
        onLoaded: {
            if (item.showBackButton !== undefined)
                item.showBackButton = Qt.binding(() => root.showBackButton);
            if (item.goBack)
                item.goBack.connect(root.goBack);
        }
    }

    Loader {
        anchors.fill: parent
        active: root.failed
        sourceComponent: HyprSubPage {
            showBackButton: root.showBackButton
            onGoBack: root.goBack()
            title: root.handle?.manifest.name ?? root.extensionId

            NoticeBox {
                Layout.fillWidth: true
                materialIcon: "error"
                text: Translation.tr("This extension's settings page could not be loaded. Details are in the shell log.")
            }
        }
    }
}
