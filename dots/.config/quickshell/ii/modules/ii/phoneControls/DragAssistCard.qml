pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Layouts
import qs.services
import qs.modules.common
import qs.modules.common.functions
import qs.modules.common.widgets

/**
 * Where a file held by the finger can go: the phone or the shelf to let go on, and under them
 * the places that open when the drag holds there.
 *
 * It is seen and touched on a phone that shows the whole monitor, so everything is measured in
 * fingertips (`finger`) and there are only two rows. Windows are reached through their
 * workspace or the dock, which opens them the same way.
 */
NeuralCard {
    id: card

    /** [{ id, name, active }] */
    property var workspaces: []
    /** A comfortable fingertip on the phone, in this screen's pixels. */
    property real finger: 120
    signal status(string message)

    readonly property int gap: Math.round(card.finger * 0.14)
    readonly property int inset: Math.round(card.finger * 0.2)

    implicitHeight: content.implicitHeight + 2 * card.inset
    // Concentric with the targets.
    radius: card.finger * 0.36 + card.inset

    function localPaths(drop): var {
        const out = [];
        for (const url of (drop?.urls ?? [])) {
            // A link dragged from a browser is a URL too, and no file.
            const raw = String(url ?? "");
            if (!raw.startsWith("file://"))
                continue;
            const path = FileUtils.trimFileProtocol(decodeURIComponent(raw));
            if (path !== "")
                out.push(path);
        }
        return out;
    }

    function sendToPhone(drop): void {
        const dev = PhoneScreenService.dev;
        if (dev === "")
            return;
        const phone = PhoneScreenService.deviceDisplayName;
        const paths = card.localPaths(drop);
        if (paths.length > 0) {
            const sent = paths.filter(path => IiLinkService.sendFileToPhone(dev, path)).length;
            if (sent === 0)
                return;
            drop.accept(Qt.CopyAction);
            card.status(sent === 1 ? Translation.tr("Sending file to %1").arg(phone)
                : Translation.tr("Sending %1 files to %2").arg(sent).arg(phone));
        } else {
            const text = String(drop.text || (drop.urls?.[0] ?? "")).trim();
            if (text === "")
                return;
            IiLinkService.sendTo(dev, { t: "clip", text: text });
            drop.accept(Qt.CopyAction);
            card.status(Translation.tr("Sent text to %1 clipboard").arg(phone));
        }
        PhoneScreenService.dragAssistOpen = false;
    }

    ColumnLayout {
        id: content
        x: card.inset
        y: card.inset
        width: card.width - 2 * card.inset
        spacing: card.gap

        RowLayout {
            Layout.fillWidth: true
            spacing: card.gap

            DragTarget {
                Layout.fillWidth: true
                Layout.preferredWidth: 3
                implicitHeight: card.finger * 1.5
                finger: card.finger
                hero: true
                symbol: "send_to_mobile"
                name: PhoneScreenService.deviceDisplayName
                detail: Translation.tr("Send files or text")
                promise: Translation.tr("Let go to send")
                onDropped: drop => card.sendToPhone(drop)
            }
            DragTarget {
                Layout.fillWidth: true
                Layout.preferredWidth: 2
                implicitHeight: card.finger * 1.5
                finger: card.finger
                keys: ["text/uri-list"]
                symbol: "inventory_2"
                name: Translation.tr("Shelf")
                detail: FileShelf.count > 0 ? Translation.tr("%1 waiting").arg(FileShelf.count) : Translation.tr("Keep it for later")
                promise: Translation.tr("Let go to keep")
                onDropped: drop => {
                    const paths = card.localPaths(drop);
                    if (paths.length === 0)
                        return;
                    FileShelf.add(paths);
                    drop.accept(Qt.CopyAction);
                    card.status(Translation.tr("On the shelf"));
                }
            }
        }

        RowLayout {
            Layout.fillWidth: true
            spacing: card.gap

            Repeater {
                // The ones around the workspace on screen, when they do not all fit.
                model: {
                    const at = Math.max(0, card.workspaces.findIndex(w => w.active));
                    const from = Math.max(0, Math.min(at - 2, card.workspaces.length - 5));
                    return card.workspaces.slice(from, from + 5);
                }
                delegate: DragTarget {
                    required property var modelData
                    required property int index
                    Layout.fillWidth: true
                    Layout.preferredWidth: 1
                    finger: card.finger
                    lightIndex: index
                    springs: true
                    current: modelData.active
                    name: modelData.name
                    Accessible.name: Translation.tr("Workspace %1").arg(modelData.name)
                    onOpened: PhoneScreenService._switchWorkspace(modelData.id)
                }
            }
            DragTarget {
                Layout.fillWidth: true
                Layout.preferredWidth: 3
                finger: card.finger
                lightIndex: 3
                springs: true
                symbol: "layers"
                name: Translation.tr("Scratchpad")
                onOpened: PhoneScreenService.runWindowAction("toggleScratchpad")
            }
            NeuralButton {
                implicitWidth: card.finger
                implicitHeight: card.finger
                horizontalPadding: 0
                buttonRadius: height / 2
                iconSize: Math.round(card.finger * 0.34)
                materialIcon: "close"
                Accessible.name: Translation.tr("Close")
                onClicked: PhoneScreenService.dragAssistOpen = false
            }
        }
    }
}
