pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Layouts
import qs.modules.common.widgets
import qs.services
import qs.music

// Top bar of the transition editor: Cancel, title, scope, harmony chip,
// undo/redo split, Auto, Help, Expand workspace, and Save.
RowLayout {
    id: root

    required property MixEditorController ed
    readonly property bool compact: width < 980
    readonly property bool ultraCompact: width < 760
    readonly property bool tiny: width < 560

    implicitHeight: MusicStyle.mixToolbarHeight
    spacing: root.tiny ? 4 : 8

    // Cancel pill
    RippleButton {
        id: cancelBtn
        Layout.preferredHeight: root.tiny ? 40 : MusicStyle.mixToolbarHeight
        implicitWidth: root.ultraCompact ? (root.tiny ? 40 : 48) : (cancelRow.implicitWidth + 36)
        buttonRadius: MusicStyle.pill(Layout.preferredHeight)
        colBackground: MusicStyle.colLayer2
        colBackgroundHover: MusicStyle.colSurfaceHighHover
        colRipple: MusicStyle.colSurfaceHighActive
        Accessible.name: Translation.tr("Cancel")
        onClicked: root.ed.requestClose()
        contentItem: Item {
            anchors.fill: parent
            Row {
                id: cancelRow
                anchors.centerIn: parent
                spacing: 8
                MusicIcon {
                    anchors.verticalCenter: parent.verticalCenter
                    symbol: "close"
                    size: 22
                    filled: MusicStyle.mixIconFilled
                    color: MusicStyle.colOnSurface
                }
                MusicText {
                    anchors.verticalCenter: parent.verticalCenter
                    visible: !root.ultraCompact
                    text: Translation.tr("Cancel")
                    font.pixelSize: 15
                    font.weight: 650
                    color: MusicStyle.colOnSurface
                }
            }
        }
        MusicToolTip { visible: cancelBtn.hovered && root.ultraCompact; text: Translation.tr("Cancel") }
        MusicFocusRing { target: cancelBtn }
    }

    // Title
    MusicText {
        Layout.leftMargin: root.ultraCompact ? 2 : 8
        text: Translation.tr("Transition")
        font.pixelSize: root.tiny ? 18 : (root.ultraCompact ? 22 : 28)
        lineHeightMode: Text.FixedHeight
        lineHeight: root.tiny ? 22 : (root.ultraCompact ? 26 : 34)
        axes: MusicStyle.axesMixEditorTitle
        font.letterSpacing: root.ultraCompact ? 0 : -0.5
        color: MusicStyle.colOnSurface
    }

    // Scope caption
    RowLayout {
        visible: !root.compact
        Layout.leftMargin: 8
        spacing: 6
        MusicIcon {
            symbol: "join_inner"
            size: 18
            filled: MusicStyle.mixIconFilled
            color: MusicStyle.colSubtext
        }
        MusicText {
            text: Translation.tr("This transition only")
            font.pixelSize: 13
            font.weight: 600
            color: MusicStyle.colSubtext
        }
    }

    // Harmony chip
    Rectangle {
        visible: !root.compact && root.ed.harmony.label.length > 0
        Layout.leftMargin: 10
        Layout.preferredHeight: 32
        implicitWidth: harmRow.implicitWidth + 24
        radius: 16
        color: MusicStyle.colLayer2

        Row {
            id: harmRow
            anchors.centerIn: parent
            spacing: 6
            MusicIcon {
                anchors.verticalCenter: parent.verticalCenter
                symbol: root.ed.harmony.icon || "check_circle"
                size: 18
                filled: MusicStyle.mixIconFilled
                color: MusicStyle.colOnSurface
            }
            MusicText {
                anchors.verticalCenter: parent.verticalCenter
                text: {
                    const kA = String(root.ed.analysisA?.camelot || root.ed.fromTrack?.camelot || "—");
                    const kB = String(root.ed.analysisB?.camelot || root.ed.toTrack?.camelot || "—");
                    return Translation.tr("%1 · %2 → %3")
                        .arg(Translation.tr(root.ed.harmony.label))
                        .arg(kA).arg(kB);
                }
                font.pixelSize: 13
                font.weight: 650
                color: MusicStyle.colOnSurface
            }
        }
    }

    Item { Layout.fillWidth: true }

    // Undo / Redo split
    Row {
        visible: !root.tiny
        spacing: MusicStyle.mixGroupGap

        RippleButton {
            id: undoBtn
            width: root.ultraCompact ? 42 : 52
            height: MusicStyle.mixToolbarHeight
            enabled: root.ed.canUndo
            opacity: enabled ? 1.0 : 0.38
            topLeftRadius: 24
            bottomLeftRadius: 24
            topRightRadius: MusicStyle.mixInnerRadiusWide
            bottomRightRadius: MusicStyle.mixInnerRadiusWide
            colBackground: MusicStyle.colSecondaryContainer
            colBackgroundHover: MusicStyle.colSecondaryContainerHover
            colRipple: MusicStyle.colSecondaryContainerActive
            Accessible.name: Translation.tr("Undo")
            onClicked: root.ed.undo()
            contentItem: Item {
                anchors.fill: parent
                MusicIcon {
                    anchors.centerIn: parent
                    symbol: "undo"
                    size: 22
                    filled: MusicStyle.mixIconFilled
                    color: MusicStyle.colOnSecondaryContainer
                }
            }
            MusicToolTip { visible: undoBtn.hovered; text: Translation.tr("Undo (Ctrl+Z)") }
            MusicFocusRing { target: undoBtn }
        }

        RippleButton {
            id: redoBtn
            width: root.ultraCompact ? 42 : 52
            height: MusicStyle.mixToolbarHeight
            enabled: root.ed.canRedo
            opacity: enabled ? 1.0 : 0.38
            topLeftRadius: MusicStyle.mixInnerRadiusWide
            bottomLeftRadius: MusicStyle.mixInnerRadiusWide
            topRightRadius: 24
            bottomRightRadius: 24
            colBackground: MusicStyle.colSecondaryContainer
            colBackgroundHover: MusicStyle.colSecondaryContainerHover
            colRipple: MusicStyle.colSecondaryContainerActive
            Accessible.name: Translation.tr("Redo")
            onClicked: root.ed.redo()
            contentItem: Item {
                anchors.fill: parent
                MusicIcon {
                    anchors.centerIn: parent
                    symbol: "redo"
                    size: 22
                    filled: MusicStyle.mixIconFilled
                    color: MusicStyle.colOnSecondaryContainer
                }
            }
            MusicToolTip { visible: redoBtn.hovered; text: Translation.tr("Redo (Ctrl+Y)") }
            MusicFocusRing { target: redoBtn }
        }
    }

    // Auto pill
    RippleButton {
        id: autoBtn
        Layout.preferredHeight: root.tiny ? 40 : MusicStyle.mixToolbarHeight
        implicitWidth: root.tiny ? 40 : (root.ultraCompact ? 48 : Math.max(100, autoRow.implicitWidth + 36))
        buttonRadius: root.tiny ? 20 : 24
        colBackground: MusicStyle.colSecondaryContainer
        colBackgroundHover: MusicStyle.colSecondaryContainerHover
        colRipple: MusicStyle.colSecondaryContainerActive
        Accessible.name: Translation.tr("Auto mix")
        onClicked: root.ed.resetToAuto()
        contentItem: Item {
            anchors.fill: parent
            Row {
                id: autoRow
                anchors.centerIn: parent
                spacing: 8
                MusicIcon {
                    anchors.verticalCenter: parent.verticalCenter
                    symbol: "auto_awesome"
                    size: 20
                    filled: MusicStyle.mixIconFilled
                    color: MusicStyle.colOnSecondaryContainer
                }
                MusicText {
                    anchors.verticalCenter: parent.verticalCenter
                    visible: !root.ultraCompact
                    text: Translation.tr("Auto mix")
                    font.pixelSize: 15
                    font.weight: 650
                    color: MusicStyle.colOnSecondaryContainer
                }
            }
        }
        MusicToolTip { visible: autoBtn.hovered; text: Translation.tr("Reset transition to Auto") }
        MusicFocusRing { target: autoBtn }
    }

    // Help toggle
    RippleButton {
        id: helpBtn
        Layout.preferredWidth: root.tiny ? 40 : MusicStyle.mixToolbarHeight
        Layout.preferredHeight: root.tiny ? 40 : MusicStyle.mixToolbarHeight
        buttonRadius: root.tiny ? 20 : 24
        colBackground: root.ed.helpOpen ? MusicStyle.colPrimary : MusicStyle.colSecondaryContainer
        colBackgroundHover: root.ed.helpOpen ? MusicStyle.colPrimaryHover : MusicStyle.colSecondaryContainerHover
        colRipple: root.ed.helpOpen ? MusicStyle.colPrimaryActive : MusicStyle.colSecondaryContainerActive
        Accessible.name: Translation.tr("Help")
        onClicked: root.ed.toggleHelp()
        contentItem: Item {
            anchors.fill: parent
            MusicIcon {
                anchors.centerIn: parent
                symbol: "help"
                size: 22
                filled: MusicStyle.mixIconFilled || root.ed.helpOpen
                color: root.ed.helpOpen ? MusicStyle.colOnPrimary : MusicStyle.colOnSecondaryContainer
            }
        }
        MusicToolTip { visible: helpBtn.hovered; text: Translation.tr("How to edit") }
        MusicFocusRing { target: helpBtn }
    }

    // Expand workspace toggle
    RippleButton {
        id: expandBtn
        Layout.preferredWidth: root.tiny ? 40 : MusicStyle.mixToolbarHeight
        Layout.preferredHeight: root.tiny ? 40 : MusicStyle.mixToolbarHeight
        buttonRadius: root.tiny ? 20 : 24
        colBackground: root.ed.expanded ? MusicStyle.colPrimary : MusicStyle.colSecondaryContainer
        colBackgroundHover: root.ed.expanded ? MusicStyle.colPrimaryHover : MusicStyle.colSecondaryContainerHover
        colRipple: root.ed.expanded ? MusicStyle.colPrimaryActive : MusicStyle.colSecondaryContainerActive
        Accessible.name: root.ed.expanded ? Translation.tr("Restore workspace") : Translation.tr("Expand workspace")
        onClicked: root.ed.toggleExpanded()
        contentItem: Item {
            anchors.fill: parent
            MusicIcon {
                anchors.centerIn: parent
                symbol: root.ed.expanded ? "close_fullscreen" : "open_in_full"
                size: 22
                filled: MusicStyle.mixIconFilled
                color: root.ed.expanded ? MusicStyle.colOnPrimary : MusicStyle.colOnSecondaryContainer
            }
        }
        MusicToolTip {
            visible: expandBtn.hovered
            text: root.ed.expanded ? Translation.tr("Restore workspace (F)") : Translation.tr("Expand workspace (F)")
        }
        MusicFocusRing { target: expandBtn }
    }

    // Save primary pill
    RippleButton {
        id: saveBtn
        Layout.preferredHeight: root.tiny ? 40 : MusicStyle.mixToolbarHeight
        implicitWidth: root.tiny ? 40 : Math.max(root.ultraCompact ? 48 : 123, saveRow.implicitWidth + 44)
        enabled: !root.ed.saving && !root.ed.loading && root.ed.draft !== null
        opacity: enabled ? 1.0 : 0.55
        buttonRadius: root.tiny ? 20 : 24
        colBackground: MusicStyle.colPrimary
        colBackgroundHover: MusicStyle.colPrimaryHover
        colRipple: MusicStyle.colPrimaryActive
        Accessible.name: Translation.tr("Save")
        onClicked: root.ed.save(null)
        contentItem: Item {
            anchors.fill: parent
            Row {
                id: saveRow
                anchors.centerIn: parent
                spacing: 8
                MusicIcon {
                    anchors.verticalCenter: parent.verticalCenter
                    symbol: "save"
                    size: 22
                    filled: MusicStyle.mixIconFilled
                    color: MusicStyle.colOnPrimary
                }
                MusicText {
                    anchors.verticalCenter: parent.verticalCenter
                    visible: !root.ultraCompact
                    text: Translation.tr("Save")
                    font.pixelSize: 16
                    font.weight: 650
                    color: MusicStyle.colOnPrimary
                }
            }
        }
        MusicToolTip { visible: saveBtn.hovered && root.ultraCompact; text: Translation.tr("Save") }
        MusicFocusRing { target: saveBtn }
    }
}
