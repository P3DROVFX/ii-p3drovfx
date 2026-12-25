pragma ComponentBehavior: Bound

import QtQuick
import qs.monitor

/// The special block at the side of a resource page. Picks the block by `part.kind`.
Item {
    id: root
    property var part: null
    readonly property string kind: root.part?.kind ?? ""

    implicitWidth: MonitorStyle.aside
    /// Fills the column instead of leaving room for the list of programs.
    readonly property bool tall: root.kind === "mem" || !!root.part?.accessory
    implicitHeight: root.tall ? 676 : (loader.item?.implicitHeight ?? 292)

    Loader {
        id: loader
        width: root.width
        height: root.tall ? (root.height > 0 ? root.height : 676) : (item?.implicitHeight ?? 292)
        source: {
            switch (root.kind) {
            case "cpu": return "AsideCores.qml";
            case "mem": return "AsideMosaic.qml";
            case "gpu":
            case "npu": return "AsideRings.qml";
            case "disk": return "AsideVolumes.qml";
            case "net": return "AsideWeek.qml";
            case "bat": return root.part.accessory ? "AsideAccessory.qml" : "AsideProfiles.qml";
            default: return "";
            }
        }
        onLoaded: {
            if (loader.item && "part" in loader.item)
                loader.item.part = Qt.binding(() => root.part);
        }
    }
}
