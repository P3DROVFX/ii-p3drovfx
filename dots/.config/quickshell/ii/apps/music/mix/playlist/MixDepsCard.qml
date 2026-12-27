// Missing packages of the mixer: what is missing, the install command of the detected
// distribution (or of the one picked from the list), Copy and Check again.
import QtQuick
import QtQuick.Layouts
import Quickshell
import qs.modules.common
import qs.modules.common.widgets
import qs.services
import qs.music

Rectangle {
    id: root

    signal ready()

    readonly property var missing: Array.from(MusicMix.backend.missingDependencies || []).map(String)
    readonly property var plan: MusicMix.backend.installPlan || ({})
    readonly property var options: Array.from(root.plan.options || []).filter(o => String(o?.command || "").length > 0)
    readonly property string detected: String(root.plan.distro || "")

    property string pickedId: ""
    property bool listOpen: false
    readonly property bool listShown: root.listOpen || root.detected.length === 0
    readonly property string distroId: root.pickedId || root.detected
    readonly property var option: root.options.find(o => o.id === root.distroId) || null
    readonly property color ink: MusicStyle.colOnTertiaryContainer

    readonly property string missingText: {
        if (root.missing.length === 0) return MusicMix.backend.unavailableText();
        if (root.missing.length === 1)
            return Translation.tr("Missing %1. The rest of the app works normally.").arg(root.missing[0]);
        return Translation.tr("Missing %1 and %2. The rest of the app works normally.")
            .arg(root.missing.slice(0, -1).join(", ")).arg(root.missing[root.missing.length - 1]);
    }
    readonly property string hint: {
        if (!root.option) return "";
        const parts = [root.option.kind === "restart" ? Translation.tr("Restart the computer after installing.")
            : root.option.kind === "config" ? Translation.tr("Add this to configuration.nix and rebuild the system.")
            : Translation.tr("Run it in a terminal, then check again.")];
        if (Array.from(root.option.extras || []).indexOf("rubberband") >= 0)
            parts.push(Translation.tr("It includes Rubber Band, which keeps the pitch when the tempo changes."));
        return parts.join(" ");
    }

    function inkAlpha(a: real): color { return Qt.rgba(root.ink.r, root.ink.g, root.ink.b, a); }

    function check(): void {
        MusicMix.backend.recheck(ok => {
            if (ok) {
                MusicStore.toast(Translation.tr("Mix is ready"), "check_circle", "info", "", null);
                root.ready();
            } else {
                MusicStore.toast(root.missing.length > 0
                    ? Translation.tr("Still missing: %1").arg(root.missing.join(", "))
                    : MusicMix.backend.unavailableText(), "extension_off", "info", "", null);
            }
        });
    }

    implicitHeight: col.implicitHeight + 44
    radius: MusicStyle.radiusHuge
    color: MusicStyle.colTertiaryContainer
    clip: true

    Behavior on implicitHeight {
        enabled: MusicStyle.animate && root.visible
        NumberAnimation {
            duration: MusicStyle.motionEnter.duration
            easing.type: MusicStyle.motionEnter.type
            easing.bezierCurve: MusicStyle.motionEnter.bezierCurve
        }
    }

    ColumnLayout {
        id: col
        anchors.left: parent.left
        anchors.right: parent.right
        anchors.top: parent.top
        anchors.leftMargin: 24
        anchors.rightMargin: 24
        anchors.topMargin: 22
        spacing: 8

        MusicIcon {
            symbol: "extension_off"
            filled: MusicStyle.mixIconFilled
            size: 32
            color: root.ink
        }

        MusicText {
            Layout.fillWidth: true
            text: root.missing.length === 1 ? Translation.tr("Mix needs one more piece")
                : root.missing.length === 2 ? Translation.tr("Mix needs two more pieces")
                : Translation.tr("Mix needs a few more pieces")
            font.pixelSize: 26
            font.letterSpacing: -0.4
            axes: MusicStyle.axesMixTitle
            lineHeightMode: Text.FixedHeight
            lineHeight: 30
            color: root.ink
            wrapMode: Text.WordWrap
        }

        MusicText {
            Layout.fillWidth: true
            text: root.missingText
            font.pixelSize: 15
            font.weight: 450
            color: root.ink
            wrapMode: Text.WordWrap
        }

        MusicText {
            Layout.fillWidth: true
            Layout.topMargin: 8
            visible: root.options.length > 0
            text: root.distroId.length === 0 ? Translation.tr("Unknown system. Pick the closest one.")
                : root.distroId === root.detected
                    ? Translation.tr("%1 detected").arg(String(root.plan.distroName || root.option?.label || ""))
                    : Translation.tr("Command for %1").arg(String(root.option?.label || ""))
            font.pixelSize: 13
            font.weight: 650
            color: root.ink
            elide: Text.ElideRight
        }

        Flow {
            Layout.fillWidth: true
            visible: root.listShown && root.options.length > 0
            spacing: 4

            Repeater {
                model: root.options.length
                delegate: RippleButton {
                    id: chip
                    required property int index
                    readonly property var entry: root.options[chip.index] || ({})
                    toggled: chip.entry.id === root.distroId
                    implicitHeight: 36
                    implicitWidth: chipLbl.implicitWidth + 28
                    buttonRadius: chip.toggled ? 18 : 10
                    colBackground: root.inkAlpha(0.10)
                    colBackgroundHover: root.inkAlpha(0.16)
                    colBackgroundToggled: root.ink
                    colBackgroundToggledHover: root.ink
                    colRipple: root.inkAlpha(0.22)
                    Accessible.name: String(chip.entry.label || "")
                    onClicked: root.pickedId = String(chip.entry.id || "")
                    contentItem: Item {
                        MusicText {
                            id: chipLbl
                            anchors.centerIn: parent
                            text: String(chip.entry.label || "")
                            font.pixelSize: 13
                            font.weight: 650
                            color: chip.toggled ? MusicStyle.colTertiaryContainer : root.ink
                        }
                    }
                }
            }
        }

        Rectangle {
            Layout.fillWidth: true
            Layout.maximumWidth: cmdMetrics.advanceWidth + 32
            visible: !!root.option
            implicitHeight: cmdLbl.implicitHeight + 16
            radius: 12
            color: root.inkAlpha(0.14)

            TextMetrics {
                id: cmdMetrics
                font: cmdLbl.font
                text: cmdLbl.text
            }

            MusicText {
                id: cmdLbl
                anchors.left: parent.left
                anchors.right: parent.right
                anchors.verticalCenter: parent.verticalCenter
                anchors.leftMargin: 14
                anchors.rightMargin: 14
                text: String(root.option?.command || "")
                font.family: Appearance.font.family.monospace
                font.pixelSize: 14
                font.weight: 600
                color: root.ink
                wrapMode: Text.Wrap
            }
        }

        MusicText {
            Layout.fillWidth: true
            visible: text.length > 0
            text: root.hint
            font.pixelSize: 13
            font.weight: 450
            color: root.ink
            wrapMode: Text.WordWrap
        }

        Flow {
            Layout.fillWidth: true
            Layout.topMargin: 8
            spacing: 6

            RippleButton {
                visible: !!root.option
                implicitHeight: 48
                implicitWidth: copyRow.implicitWidth + 40
                buttonRadius: 24
                colBackground: root.ink
                colBackgroundHover: Qt.darker(root.ink, 1.1)
                colRipple: Qt.darker(root.ink, 1.2)
                Accessible.name: Translation.tr("Copy command")
                onClicked: {
                    Quickshell.clipboardText = String(root.option?.command || "");
                    MusicStore.toast(Translation.tr("Command copied"), "content_copy", "info", "", null);
                }
                contentItem: Item {
                    RowLayout {
                        id: copyRow
                        anchors.centerIn: parent
                        spacing: 8
                        MusicIcon {
                            symbol: "content_copy"
                            filled: MusicStyle.mixIconFilled
                            size: 20
                            color: MusicStyle.colTertiaryContainer
                        }
                        MusicText {
                            text: Translation.tr("Copy command")
                            font.pixelSize: 15
                            font.weight: 650
                            color: MusicStyle.colTertiaryContainer
                        }
                    }
                }
            }

            PlainButton {
                label: MusicMix.backend.rechecking ? Translation.tr("Checking…") : Translation.tr("Check again")
                enabled: !MusicMix.backend.rechecking
                onClicked: root.check()
            }

            PlainButton {
                visible: root.detected.length > 0 && root.options.length > 1
                label: root.listOpen ? Translation.tr("Hide the list") : Translation.tr("Other distro")
                onClicked: {
                    root.listOpen = !root.listOpen;
                    if (!root.listOpen) root.pickedId = "";
                }
            }
        }
    }

    component PlainButton: RippleButton {
        id: plain
        property string label: ""
        implicitHeight: 48
        implicitWidth: plainLbl.implicitWidth + 32
        buttonRadius: 24
        colBackground: "transparent"
        colBackgroundHover: root.inkAlpha(0.10)
        colRipple: root.inkAlpha(0.16)
        Accessible.name: plain.label
        contentItem: Item {
            MusicText {
                id: plainLbl
                anchors.centerIn: parent
                text: plain.label
                font.pixelSize: 15
                font.weight: 650
                color: root.ink
            }
        }
    }
}
