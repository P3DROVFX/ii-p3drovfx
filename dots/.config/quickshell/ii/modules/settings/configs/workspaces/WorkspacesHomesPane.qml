pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Layouts
import Quickshell
import Quickshell.Widgets
import qs.services
import qs.modules.common
import qs.modules.common.widgets

/**
 * Home workspaces: apps that always open on a workspace of their own (services/WorkspaceHomes.qml,
 * enforced by hyprland/homes.lua). One row per home in a grouped list; the number is drawn like
 * the arranger's workspace cells, a rounded square while the home is on and a circle while it is
 * off. A row opens its editor, which the page hosts (`editorRequested`).
 */
WorkspacesPane {
    id: root

    signal editorRequested

    readonly property real rowHeight: 64
    readonly property real cellSize: 40
    readonly property real iconSize: 24
    readonly property real iconFan: 10
    readonly property var homes: Array.from(WorkspaceHomes.homes)
    readonly property var enabledHomes: root.homes.filter(home => home.enabled !== false)

    function detail(home): string {
        const parts = [];
        if (home.screen) {
            const connected = (HyprlandData.monitors ?? []).some(m => m.name === home.screen);
            parts.push(connected ? Translation.tr("On %1").arg(home.screen)
                : Translation.tr("On %1, not connected").arg(home.screen));
        } else {
            parts.push(Translation.tr("Any screen"));
        }
        const modes = (home.modes ?? []).map(id => Modes.modeById(id)?.name ?? id);
        if (modes.length > 0 && (Config.options.modes?.enable ?? false))
            parts.push(Translation.tr("Only in %1").arg(modes.join(", ")));
        return parts.join(" · ");
    }

    symbol: "home_pin"
    title: Translation.tr("Home workspaces")
    engaged: root.enabledHomes.length > 0
    subtitle: root.homes.length === 0 ? Translation.tr("Apps that always open on a workspace of their own")
        : root.enabledHomes.length === 0 ? Translation.tr("Every home is off")
        : root.enabledHomes.map(home => Translation.tr("%1 on %2").arg(WorkspaceHomes.homeLabel(home))
            .arg(home.slot)).join(" · ")

    headerExtra: RippleButton {
        implicitHeight: 40
        implicitWidth: addRow.implicitWidth + 32
        buttonRadius: Appearance.rounding.full
        colBackground: Appearance.colors.colSecondaryContainer
        colBackgroundHover: Appearance.colors.colSecondaryContainerHover
        colRipple: Appearance.colors.colSecondaryContainerActive
        onClicked: {
            WorkspaceHomes.beginNew(null);
            root.editorRequested();
        }

        contentItem: Item {
            RowLayout {
                id: addRow
                anchors.centerIn: parent
                spacing: 6

                MaterialSymbol {
                    text: "add"
                    iconSize: Appearance.font.pixelSize.large
                    color: Appearance.colors.colOnSecondaryContainer
                }
                StyledText {
                    text: Translation.tr("New home")
                    font.pixelSize: Appearance.font.pixelSize.small
                    color: Appearance.colors.colOnSecondaryContainer
                }
            }
        }
    }

    ColumnLayout {
        Layout.fillWidth: true
        visible: root.homes.length > 0
        spacing: 3

        Repeater {
            model: root.homes

            delegate: RippleButton {
                id: homeRow

                required property var modelData
                required property int index
                readonly property bool on: homeRow.modelData.enabled !== false
                readonly property real outer: Appearance.rounding.large
                readonly property real join: Appearance.rounding.verysmall

                Layout.fillWidth: true
                implicitHeight: root.rowHeight
                topLeftRadius: homeRow.index === 0 ? homeRow.outer : homeRow.join
                topRightRadius: homeRow.topLeftRadius
                bottomLeftRadius: homeRow.index === root.homes.length - 1 ? homeRow.outer : homeRow.join
                bottomRightRadius: homeRow.bottomLeftRadius
                colBackground: Appearance.colors.colLayer2
                colBackgroundHover: Appearance.colors.colLayer2Hover
                colRipple: Appearance.colors.colLayer2Active
                onClicked: {
                    WorkspaceHomes.beginEdit(homeRow.index);
                    root.editorRequested();
                }

                contentItem: RowLayout {
                    anchors.fill: parent
                    anchors.leftMargin: 12
                    anchors.rightMargin: 16
                    spacing: 14

                    Rectangle {
                        implicitWidth: root.cellSize
                        implicitHeight: root.cellSize
                        radius: homeRow.on ? Appearance.rounding.small : root.cellSize / 2
                        color: homeRow.on ? Appearance.colors.colPrimaryContainer : Appearance.colors.colLayer1

                        Behavior on radius {
                            enabled: !Appearance.reducedMotion
                            animation: Appearance.animation.elementMoveFast.numberAnimation.createObject(this)
                        }
                        Behavior on color {
                            animation: Appearance.animation.elementMoveFast.colorAnimation.createObject(this)
                        }

                        StyledText {
                            anchors.centerIn: parent
                            text: String(homeRow.modelData.slot ?? 1)
                            font.family: Appearance.font.family.title
                            font.variableAxes: Appearance.font.variableAxes.titleRounded
                            font.pixelSize: Appearance.font.pixelSize.larger
                            color: homeRow.on ? Appearance.colors.colOnPrimaryContainer : Appearance.colors.colSubtext
                        }
                    }

                    // Fixed width, icons fanned over each other, so names line up whatever the count.
                    Item {
                        implicitWidth: root.iconSize + 2 * root.iconFan
                        implicitHeight: root.iconSize

                        Repeater {
                            model: (homeRow.modelData.apps ?? []).slice(0, 3)
                            delegate: IconImage {
                                required property var modelData
                                required property int index
                                x: index * root.iconFan
                                z: -index
                                implicitSize: root.iconSize
                                source: Quickshell.iconPath(modelData.icon || modelData.windowClass,
                                    "application-x-executable")
                            }
                        }
                    }

                    ColumnLayout {
                        Layout.fillWidth: true
                        spacing: 0

                        StyledText {
                            Layout.fillWidth: true
                            text: WorkspaceHomes.homeLabel(homeRow.modelData)
                            font.pixelSize: Appearance.font.pixelSize.normal
                            font.weight: Font.DemiBold
                            color: Appearance.colors.colOnLayer2
                            elide: Text.ElideRight
                        }
                        StyledText {
                            Layout.fillWidth: true
                            text: root.detail(homeRow.modelData)
                            font.pixelSize: Appearance.font.pixelSize.smaller
                            color: Appearance.colors.colSubtext
                            elide: Text.ElideRight
                        }
                    }

                    StyledSwitch {
                        checked: homeRow.on
                        onToggled: WorkspaceHomes.setEnabled(homeRow.index, checked)
                    }
                }
            }
        }
    }
}
