pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Layouts
import qs.modules.common.widgets
import qs.monitor
import qs.services

DynCard {
    id: root
    readonly property bool failed: MonitorData.status === "failed"

    ColumnLayout {
        anchors.centerIn: parent
        width: Math.min(620, parent.width - 48)
        spacing: 16

        MaterialSymbol {
            Layout.alignment: Qt.AlignHCenter
            text: root.failed ? "warning" : MonitorData.status === "build" ? "build" : "monitoring"
            iconSize: 52
            color: root.failed ? MonitorStyle.er : MonitorStyle.p
        }

        MText {
            Layout.fillWidth: true
            horizontalAlignment: Text.AlignHCenter
            wrapMode: Text.WordWrap
            size: 30
            axes: MonitorStyle.axesStrong
            text: root.failed ? Translation.tr("System readings unavailable")
                : MonitorData.status === "fetch" ? Translation.tr("Downloading sysmon from GitHub…")
                : MonitorData.status === "build" ? Translation.tr("Compiling sysmon locally…")
                : Translation.tr("Starting System Monitor…")
        }

        MText {
            visible: root.failed
            Layout.fillWidth: true
            horizontalAlignment: Text.AlignHCenter
            wrapMode: Text.WordWrap
            size: 17
            color: MonitorStyle.sub
            text: Translation.tr("System Monitor needs sysmon to read your hardware. Download it for x86_64 or compile it with a C++20 compiler, pkg-config and the GLib development files.")
        }

        MText {
            visible: root.failed && text.length > 0
            Layout.fillWidth: true
            horizontalAlignment: Text.AlignHCenter
            wrapMode: Text.Wrap
            textFormat: Text.PlainText
            maximumLineCount: 4
            color: MonitorStyle.sub
            text: MonitorData.diagnostic.trim().split("\n").slice(-3).join("\n")
        }

        RowLayout {
            visible: root.failed
            Layout.alignment: Qt.AlignHCenter
            Layout.topMargin: 10
            spacing: 12

            component SetupButton: DynCard {
                id: button
                implicitWidth: caption.implicitWidth + 40
                implicitHeight: 48
                radii: 24
                clickable: true
                MText {
                    id: caption
                    anchors.centerIn: parent
                    text: button.label
                    axes: MonitorStyle.axesStrong
                    color: button.base === MonitorStyle.p ? MonitorStyle.onp : MonitorStyle.onpc
                }
            }
            SetupButton {
                label: Translation.tr("Download from GitHub")
                base: MonitorStyle.p
                onClicked: MonitorData.start("fetch")
            }
            SetupButton {
                label: Translation.tr("Compile locally")
                base: MonitorStyle.pc
                onClicked: MonitorData.start("build")
            }
        }
    }
}
